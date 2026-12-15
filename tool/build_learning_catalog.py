"""Build v4 dictionary, public-source grammar catalog, and downloadable exam bank.

Inputs are local snapshots from OpenJLPT, KRDict, JMdict and Tatoeba.
No generative service is needed. Keep source licenses separate in each record.
"""
import argparse
import bz2
from collections import Counter, defaultdict
import hashlib
import gzip
import html
import json
from pathlib import Path
import random
import re
import subprocess
import zipfile

from assemble_dictionary import JAPANESE, hiragana, read_jmdict
from build_dictionary_jlpt import BASE_SEED, DELIMITER, OVERLAY, PACK_METADATA, SOURCE_REVISION, apply_overlay, source_rows
from build_dictionary_pack import ROOT, build_sqlite, read_seed_sql
from build_dictionary_examples import sentences

BASE = f'https://github.com/evanclan/OpenJLPT/blob/{SOURCE_REVISION}'
NOTICE = BASE + '/NOTICE.md'
KR_SOURCE = 'https://krdict.korean.go.kr/'
POS = {'명사': 'noun', '동사': 'verb', '형용사': 'adj', '부사': 'adv',
       '대명사': 'pron', '감탄사': 'intj', '수사': 'num', '조사': 'particle'}
KANA = re.compile(r'[ぁ-ゖァ-ヺー]+')
EXPLICIT = re.compile(r'([ぁ-ゖァ-ヺー]+)【([一-龯々〆ぁ-ゖァ-ヺー]+)】')


def feats(obj):
    f = obj.get('feat', [])
    return {x['att']: html.unescape(str(x['val'])) for x in (f if isinstance(f, list) else [f])}

def as_list(value):
    return value if isinstance(value, list) else [value] if isinstance(value, dict) else []


def krdict_candidates(path):
    candidates = defaultdict(list)
    with zipfile.ZipFile(path) as z:
        for name in sorted(z.namelist()):
            for row in json.load(z.open(name))['LexicalResource']['Lexicon']['LexicalEntry']:
                pos = POS.get(feats(row).get('partOfSpeech'))
                lemmas = as_list(row.get('Lemma'))
                if len(lemmas) != 1: continue
                head = feats(lemmas[0]).get('writtenForm', '')
                if not pos or not re.fullmatch(r'[가-힣]+', head):
                    continue
                for sense in as_list(row.get('Sense')):
                    for equiv in as_list(sense.get('Equivalent')):
                        f = feats(equiv)
                        if f.get('language') != '일본어':
                            continue
                        for variant in re.split(r'[。；;、,，]', f.get('lemma', '')):
                            variant = variant.strip()
                            m = EXPLICIT.fullmatch(variant)
                            if m:
                                reading, word = m.groups()
                            elif KANA.fullmatch(variant):
                                word = reading = variant
                            else:
                                continue
                            key = (word, hiragana(reading), pos)
                            record = {'id': row['val'], 'sense': sense['val'], 'ko': head,
                                      'definition': feats(sense).get('definition', ''),
                                      'ja_definition': f.get('definition', '')}
                            if record not in candidates[key]:
                                candidates[key].append(record)
    return candidates


def key(row):
    j = row['jmdict']
    return j['word'], j['reading'], j['pos']


def gloss(row):
    return row.get('wiktionary', {}).get('gloss') or ' / '.join(dict.fromkeys(s['ko'] for s in row.get('krdict', [])))


def open_pos(codes):
    out = set()
    for p in codes:
        if p == 'n': out.add('noun')
        elif p.startswith(('v1', 'v5', 'vs', 'vk', 'vz', 'v4', 'v2')): out.add('verb')
        elif p.startswith('adj'): out.add('adj')
        elif p.startswith('adv'): out.add('adv')
        elif p in {'pn', 'int', 'conj', 'exp', 'num', 'ctr', 'prt', 'pref', 'suf'}:
            out.add({'pn':'pron','int':'intj','conj':'conj','exp':'phrase','num':'num','ctr':'counter','prt':'particle','pref':'prefix','suf':'suffix'}[p])
    return out


def read_tatoeba(args):
    with bz2.open(args.links, 'rt') as stream:
        links = {tuple(map(int, line.split())) for line in stream}
    ja = sentences(args.jpn, {a for a, _ in links})
    ko = sentences(args.kor, {b for _, b in links})
    pairs = defaultdict(list)
    for a, b in sorted(links):
        if a in ja and b in ko:
            pairs[a].append({'ja': ja[a], 'ko': ko[b]})
    return pairs


def dictionary(args, vocab, pairs):
    entries = read_seed_sql(BASE_SEED)
    apply_overlay(entries, json.loads(OVERLAY.read_text().split(DELIMITER, 2)[1]))
    rows = {key(r): r for r in entries}
    candidates = krdict_candidates(args.krdict)
    index = read_jmdict({word for word, _, _ in candidates}, args.jmdict)
    for k, records in sorted(candidates.items()):
        word, reading, pos = k
        ids = {i for i, r in index[word, pos] if r == reading}
        if len(ids) != 1:
            continue
        ident = next(iter(ids))
        if k in rows and rows[k]['jmdict']['id'] != ident:
            continue
        rows.setdefault(k, {'jmdict': dict(id=ident, word=word, reading=reading, pos=pos)})['krdict'] = records[:12]
    # Match OpenJLPT by JMdict ID, spelling, reading, and compatible POS.
    matches = defaultdict(list)
    for item in vocab:
        for spelling in [item['word'], *(item.get('other_forms') or [])]:
            for pos in open_pos(item.get('pos', [])):
                k = (spelling, hiragana(item['reading']), pos)
                if k in rows and rows[k]['jmdict']['id'] == item.get('jmdict_id'):
                    matches[k].append(item)
    for k, items in matches.items():
        if len({i['level'] for i in items}) != 1:
            continue
        row = rows[k]
        row['jlpt'] = items[0]['level']
        row['english'] = list(dict.fromkeys(m for i in items for m in i['meanings'] if m))
        examples = {}
        for item in items:
            for ex in item.get('examples', []):
                if not ex.get('tatoeba_id') or not ex.get('ja') or not ex.get('en'):
                    continue
                ident = ex['tatoeba_id']
                # The upstream word index supplies inflected forms. Keep the
                # English translation and its provenance; attach Korean only
                # when the exact Japanese sentence is directly linked.
                direct = next((p for p in pairs.get(ident, []) if p['ja']['text'] == ex['ja']), None)
                examples[ident] = direct or {'ja': {'id': ident, 'text': ex['ja']}}
                examples[ident] = {**examples[ident], 'en': {'text': ex['en']}, 'source': 'OpenJLPT / Tatoeba'}
        if examples:
            row['tatoeba_examples'] = list(examples.values())[:4]
    # Direct JA-KO pairs: exact noun token + reading, and a Korean gloss
    # actually present as a word (with a common particle). No substring-only joins.
    pair_ids = list(pairs)
    text = '\n'.join(pairs[i][0]['ja']['text'].replace('\n', ' ') for i in pair_ids) + '\n'
    parsed = subprocess.run(['mecab'], input=text, text=True, capture_output=True, check=True).stdout.split('EOS\n')
    assert len(parsed) == len(pair_ids) + 1
    for ident, tokens in zip(pair_ids, parsed):
        for line in tokens.splitlines():
            if '\t' not in line: continue
            surface, fields = line.split('\t', 1)
            f = fields.split(',')
            if len(f) < 8 or f[0] != '名詞' or len(surface) < 2: continue
            k = (surface, hiragana(f[7]), 'noun')
            row = rows.get(k)
            if not row or len([x for x in index.get((surface, 'noun'), []) if x[1] == k[1]]) > 1:
                continue
            ko_terms = {s['ko'] for s in row.get('krdict', [])}
            ko_terms.update(t for t in re.split(r'[ /,.;]+', gloss(row)) if re.fullmatch(r'[가-힣]{2,}', t))
            if not ko_terms: continue
            for pair in pairs[ident]:
                if len(pair['ja']['text']) > 100: continue
                if not any(re.search(r'(?<![가-힣])' + re.escape(t) + r'(?:은|는|이|가|을|를|의|에|에서|도|와|과|로|으로|이나|만)?(?![가-힣])', pair['ko']['text']) for t in ko_terms):
                    continue
                examples = row.setdefault('tatoeba_examples', [])
                if not any(e['ja']['id'] == ident and e.get('ko') for e in examples) and sum(bool(e.get('ko')) for e in examples) < 4:
                    examples.insert(0, {**pair, 'source': 'Tatoeba', 'match': 'token_and_gloss'})
                break
    # Keep hand-reviewed pairs first and retain all original legacy examples.
    overlay = json.loads((ROOT / 'assets/data/dictionary_examples.json').read_text())
    for k, row in rows.items():
        all_pairs = [*overlay.get('\t'.join(k), []), *([row['tatoeba']] if 'tatoeba' in row else []), *row.get('tatoeba_examples', [])]
        unique = {}
        for p in all_pairs:
            ident = p['ja']['id']
            if ident not in unique: unique[ident] = p
            else: unique[ident] = {**p, **unique[ident]}
        if unique:
            row['tatoeba_examples'] = sorted(unique.values(), key=lambda p: not bool(p.get('ko')))[:8]
            direct = next((p for p in row['tatoeba_examples'] if p.get('ko')), None)
            if direct: row['tatoeba'] = direct
    return list(rows.values())


def make_exams(vocab, grammar, rows):
    """Deterministic banks: readings, exact source pattern matching, and bilingual comprehension."""
    rng = random.Random(20261210)
    source = {'label': 'OpenJLPT · EDRDG · Jonathan Waller · CC BY-SA 4.0', 'url': NOTICE}
    by_level = defaultdict(list)
    rows_by_word = defaultdict(list)
    for row in rows:
        rows_by_word[row['jmdict']['word']].append(row)
    for item in vocab:
        by_level[item['level']].append(item)
    glosses = defaultdict(set)
    for row in rows:
        if row.get('jlpt'):
            glosses[(row['jmdict']['id'], row['jmdict']['word'], hiragana(row['jmdict']['reading']))].add(gloss(row))
    def question(skill, prompt, correct, wrong, ko, en, ja, source, passage=None):
        answers = [correct, *wrong[:3]]
        assert len(set(answers)) == 4
        rng.shuffle(answers)
        return dict(skill=skill, prompt=prompt, options=answers, correctOption=answers.index(correct),
                    explanation=dict(ko=ko, en=en, ja=ja), source=source, **({'passage': passage} if passage else {}))
    exams = []
    used = set()
    used_sentences = set()
    used_grammar = set()
    for level in ['N5','N4','N3','N2','N1']:
        words = by_level[level]
        readings = defaultdict(set)
        for item in vocab:
            for spelling in [item['word'], *(item.get('other_forms') or [])]:
                readings[spelling].add(hiragana(item['reading']))
        read_pool = sorted({hiragana(w['reading']) for w in words if w.get('reading')})
        vq, gq, rq = [], [], []
        for item in words:
            word, reading = item['word'], hiragana(item['reading'])
            if not item.get('jmdict_id') or len(readings[word]) != 1 or not re.search(r'[一-龯々]', word) or word in used or not KANA.fullmatch(reading): continue
            # Check alternate readings against the complete current catalog too.
            if len({hiragana(r['jmdict']['reading']) for r in rows_by_word.get(word, [])}) > 1: continue
            candidates = [r for r in read_pool if r not in readings[word] and abs(len(r)-len(reading)) <= 1]
            if len(candidates) < 3: continue
            used.add(word)
            meaning = ' / '.join(item['meanings'])
            ko = ' / '.join(sorted(glosses[(item['jmdict_id'],word,reading)]))
            vq.append(question('vocabulary', f'「{word}」の読み方はどれですか。', reading, rng.sample(candidates,3),
                f'「{word}」의 읽기는 「{reading}」입니다.' + (f' 뜻: {ko}' if ko else ''),
                f'{word} is read {reading}. {meaning}', f'「{word}」は「{reading}」と読みます。', source))
        # Test recognition of the exact written grammar pattern from its original
        # English meaning and formation; avoid contextual cloze ambiguity.
        patterns = [g for g in grammar if g['level'] == level and g.get('meaning') and g.get('pattern')]
        counts = Counter(g['pattern'] for g in patterns)
        patterns = [g for g in patterns if counts[g['pattern']] == 1]
        for g in patterns:
            if g['meaning'] in used_grammar: continue
            wrong = [x['pattern'] for x in patterns if x['pattern'] != g['pattern'] and x['meaning'] != g['meaning'] and not set(x.get('tags',[])) & set(g.get('tags',[]))]
            wrong = list(dict.fromkeys(wrong))
            if len(wrong) < 3: continue
            used_grammar.add(g['meaning'])
            gq.append(question('grammar', '説明に対応する文型を選んでください。', g['pattern'], rng.sample(wrong,3),
              f'정답: {g["pattern"]} · {g["formation"]} · {g["meaning"]}', f'{g["pattern"]}: {g["formation"]}; {g["meaning"]}', f'{g["pattern"]}：{g["formation"]}／{g["meaning"]}', source, g['meaning']))
        # Direct Korean translations first, then the indexed Japanese-English
        # examples. Each sentence is used only once per bank.
        pool = {}
        for row in rows:
            if row.get('jlpt') != level: continue
            for p in row.get('tatoeba_examples', []):
                if 12 <= len(p['ja']['text']) <= 90:
                    previous = pool.get(p['ja']['id'])
                    if previous is None or (p.get('ko') and not previous.get('ko')):
                        pool[p['ja']['id']] = p
        for p in pool.values():
            if p['ja']['text'] in used_sentences: continue
            lang = 'ko' if p.get('ko') else 'en'
            if not p.get(lang): continue
            correct = p[lang]['text']
            wrong = sorted({q[lang]['text'] for q in pool.values() if q.get(lang) and q['ja']['id'] != p['ja']['id'] and q['ja']['text'] != p['ja']['text'] and q[lang]['text'] != correct and not (q[lang]['text'] in correct or correct in q[lang]['text'])})
            if len(wrong) < 3: continue
            used_sentences.add(p['ja']['text'])
            rq.append(question('reading', f'この文の意味に最も近い{"韓国語" if lang=="ko" else "英語"}はどれですか。', correct, rng.sample(wrong,3),
              f'원문의 번역: {correct}', f'Source translation: {correct}', f'対応する訳：{correct}',
              {'label': 'Tatoeba / OpenJLPT · CC BY 2.0 FR', 'url': f'https://tatoeba.org/en/sentences/show/{p["ja"]["id"]}'}, p['ja']['text']))
        # Additional Korean-first reading practice: choose a Korean equivalent
        # from the actual Japanese definition of that KRDict sense. Exclude all
        # known equivalent Korean terms of the same Japanese headword.
        definition_pool = {}
        for row in rows:
            if row.get('jlpt') != level: continue
            for sense in row.get('krdict', []):
                definition = sense.get('ja_definition', '').strip()
                if 12 <= len(definition) <= 100 and sense['ko'] and not sense['ko'].isdigit():
                    definition_pool.setdefault(definition, []).append((row,sense))
        ko_choices = sorted({s['ko'] for candidates in definition_pool.values() for _,s in candidates})
        for definition, candidates in definition_pool.items():
            if definition in used_sentences: continue
            row, sense = candidates[0]
            accepted = {s['ko'] for r,s in candidates} | {s['ko'] for s in row.get('krdict',[])}
            if len({s['ko'] for _,s in candidates}) != 1: continue
            wrong = [w for w in ko_choices if w not in accepted and not any(w in t or t in w for t in accepted)]
            if len(wrong)<3: continue
            used_sentences.add(definition)
            rq.append(question('reading','次の説明に対応する韓国語の単語を選んでください。',sense['ko'],rng.sample(wrong,3),
                f'{sense["ko"]}: {sense["definition"]}',f'Korean equivalent: {sense["ko"]}',f'対応する韓国語：{sense["ko"]}',
                {'label':'국립국어원 한국어기초사전 · CC BY-SA 2.0 KR','url':f'https://krdict.korean.go.kr/kor/dicSearch/SearchView?ParaWordNo={sense["id"]}'},definition))
        # Balanced rounds, then use remaining verified questions as skill drills
        # within rounds. Every round has all three skills; no repeated question.
        rng.shuffle(vq); rng.shuffle(gq); rng.shuffle(rq)
        count = min(len(vq)//4, len(gq), len(rq), max(1, (len(vq)+len(gq)+len(rq))//25))
        first_round = 3 if level in ('N5','N4','N3') else 2
        for i in range(count):
            # Distribute the full usable vocabulary bank. Round sizes may vary.
            v_start = i*len(vq)//count
            v_end = (i+1)*len(vq)//count
            questions = vq[v_start:v_end] + gq[i*len(gq)//count:(i+1)*len(gq)//count] + rq[i*len(rq)//count:(i+1)*len(rq)//count]
            exams.append(dict(level=level, round=i+first_round, questions=questions))
        print(level, 'available', len(vq),len(gq),len(rq), 'rounds', count, 'questions',sum(len(e['questions']) for e in exams if e['level']==level))
    return {'version':1,'license':'CC BY-SA 4.0','notice':NOTICE,'source_licenses':{'OpenJLPT':'CC BY-SA 4.0','KRDict':'CC BY-SA 2.0 KR','Tatoeba':'CC BY 2.0 FR'},'exams':exams}


def write_catalog(rows, grammar, output):
    # Downloadable releases are immutable. Keep exact snapshot checksums.
    grammar_rows = [dict(title=g['pattern'], level=g['level'], meaning={'en':g['meaning']}, connection=g['formation'],
      examples=[dict(jp=e['ja'],en=e['en'],source={'name':'OpenJLPT','url':NOTICE}) for e in g.get('examples',[]) if e.get('ja') and e.get('en')],
      source=NOTICE) for g in grammar if g.get('pattern') and g.get('meaning')]
    (output/'grammar-catalog.json').write_text(json.dumps(grammar_rows, ensure_ascii=False,separators=(',',':'))+'\n')
    # Small SQL batches keep migration statements bounded. Never overwrite
    # existing catalog keys except to attach additional source fields.
    sql = ['-- Generated public-source catalog; see supabase/dictionary/README.md.']
    for start in range(0,len(rows),250):
        data=json.dumps(rows[start:start+250],ensure_ascii=False,separators=(',',':'))
        assert '$catalog$' not in data
        sql.append("insert into public.dictionary_lookup_entries(word,reading,pos,entry) select r #>> '{jmdict,word}',r #>> '{jmdict,reading}',r #>> '{jmdict,pos}',r from jsonb_array_elements($catalog$"+data+"$catalog$::jsonb) r on conflict(word,reading,pos) do update set entry=public.dictionary_lookup_entries.entry || excluded.entry;")
    (output/'dictionary-v4-seed.sql').write_text('\n'.join(sql)+'\n')
    counts=Counter(g['title'] for g in grammar_rows)
    data=json.dumps([g for g in grammar_rows if counts[g['title']]==1],ensure_ascii=False,separators=(',',':'))
    (output/'grammar-seed.sql').write_text("insert into public.grammar(title,reading,ruby,level,meaning,connection,examples) select g->>'title','',g->>'title',(g->>'level')::public.jlpt_level,g->'meaning',g->>'connection',g->'examples' from jsonb_array_elements($grammar$"+data+"$grammar$::jsonb) g on conflict(title) do nothing;\n")


def release_snapshot(output):
    release = ROOT/'supabase/learning'
    release.mkdir(exist_ok=True)
    # Separate the CC BY-SA Korean source from the app executable. Keep the
    # exact derivative snapshot, not the unfiltered upstream archive.
    for name in ('dictionary-v4.json','mock-exams-v1.json','grammar-catalog.json'):
        (release/(name+'.gz')).write_bytes(gzip.compress((output/name).read_bytes(),mtime=0))
    manifest_path = release/'manifest.json'
    manifest = json.loads(manifest_path.read_text()) if manifest_path.exists() else {}
    manifest.update({name: {'sha256':hashlib.sha256((output/name).read_bytes()).hexdigest(), 'bytes':(output/name).stat().st_size}
                     for name in ('dictionary-v4.json','mock-exams-v1.json','grammar-catalog.json','jp-ko-v4.sqlite')})
    manifest_path.write_text(json.dumps(manifest,indent=2)+'\n')
    # Publish catalog via regular Supabase migrations, independently from the storage upload.
    migration=ROOT/'supabase/migrations/20261210094000_learning_catalog_seed.sql'
    migration.write_text((output/'dictionary-v4-seed.sql').read_text()+(output/'grammar-seed.sql').read_text())


def write_compatibility_migration():
    """Keep existing access/quota checks byte-for-byte except source decoding."""
    folder=ROOT/'supabase/migrations'
    bookmark=(folder/'20261203009000_raise_free_diary_character_limit.sql').read_text().split('create or replace function public.set_dictionary_bookmark(',1)[1]
    bookmark='create or replace function public.set_dictionary_bookmark('+bookmark.split('$$;',1)[0]+'$$;\n'
    bookmark=bookmark.replace("catalog_entry #>> '{wiktionary,gloss}'",'public.dictionary_entry_gloss(catalog_entry)')
    start=bookmark.index('  dictionary_examples := case')
    end=bookmark.index('\n\n  if saved_word_id',start)
    bookmark=bookmark[:start]+"  dictionary_examples := public.dictionary_entry_examples(catalog_entry);\n  example_pair := catalog_entry->'tatoeba';"+bookmark[end:]
    bookmark=bookmark.replace("'wiktionary', catalog_entry->'wiktionary'", "'wiktionary', catalog_entry->'wiktionary', 'krdict', catalog_entry->'krdict'")
    bookmark=bookmark.replace("dictionary_examples, array['ETC'::public.jlpt_level]", "dictionary_examples, array[(case when catalog_entry->>'jlpt' in ('N1','N2','N3','N4','N5') then catalog_entry->>'jlpt' else 'ETC' end)::public.jlpt_level]")
    # The first study example can be English when no Korean parallel exists.
    bookmark=bookmark.replace("example_pair #>> '{ja,text}', example_pair #>> '{ko,text}'", "dictionary_examples #>> '{0,jp}', coalesce(nullif(dictionary_examples #>> '{0,ko}',''),dictionary_examples #>> '{0,en}')")
    fragments=[bookmark]
    for filename, function in [('20261203020000_structured_offline_diary_feedback.sql','resolve_offline_diary_recommendations'),('20261203022000_prioritize_offline_recommendation_levels.sql','resolve_offline_diary_words')]:
        raw=(folder/filename).read_text()
        match=re.search(r'create (?:or replace )?function public\.'+function+r'\([\s\S]*?\$\$;',raw)
        assert match
        sql=match.group().replace('create function','create or replace function',1).replace("nullif(btrim(d.entry #>> '{wiktionary,gloss}'), '')", "nullif(public.dictionary_entry_gloss(d.entry), '')")
        fragments.append(sql)
    (folder/'20261210093000_dictionary_consumers.sql').write_text('-- Generated by tool/build_learning_catalog.py: preserve existing access and quota behavior.\n'+'\n\n'.join(fragments)+'\n')


def rebuild_from_release(output):
    release=ROOT/'supabase/learning'
    output.mkdir(parents=True,exist_ok=True)
    manifest=json.loads((release/'manifest.json').read_text())
    for name in ('dictionary-v4.json','mock-exams-v1.json','grammar-catalog.json'):
        data=gzip.decompress((release/(name+'.gz')).read_bytes())
        assert hashlib.sha256(data).hexdigest()==manifest[name]['sha256'],name
        (output/name).write_bytes(data)
    rows=json.loads((output/'dictionary-v4.json').read_text())
    build_sqlite(rows,4,output/'jp-ko-v4.sqlite',metadata={**PACK_METADATA,'krdict_source':KR_SOURCE,'krdict_license':'CC BY-SA 2.0 KR','examples':'Tatoeba CC BY 2.0 FR; OpenJLPT NOTICE'})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ['openjlpt', 'krdict', 'jmdict', 'links', 'jpn', 'kor', 'output']:
        parser.add_argument('--'+name, type=Path, required=name=='output')
    parser.add_argument('--rebuild',action='store_true',help='Rebuild from committed release snapshots')
    parser.add_argument('--release',action='store_true',help='Write immutable snapshots and seed migration')
    a = parser.parse_args()
    if a.rebuild:
        rebuild_from_release(a.output)
        return
    if any(getattr(a,n) is None for n in ('openjlpt','krdict','jmdict','links','jpn','kor')):
        parser.error('source snapshots are required unless --rebuild is used')
    a.output.mkdir(parents=True, exist_ok=True)
    vocab = list(source_rows(a.openjlpt / 'vocab'))
    pairs = read_tatoeba(a)
    rows = dictionary(a, vocab, pairs)
    grammar=[g for f in sorted((a.openjlpt/'grammar').glob('*.json')) for g in json.loads(f.read_text())]
    exams=make_exams(vocab,grammar,rows)
    (a.output/'mock-exams-v1.json').write_text(json.dumps(exams, ensure_ascii=False,separators=(',',':'))+'\n')
    write_catalog(rows,grammar,a.output)
    # Store the exact release snapshot for deterministic rebuilds.
    snapshot = a.output / 'dictionary-v4.json'
    snapshot.write_text(json.dumps(rows, ensure_ascii=False, separators=(',', ':'))+'\n')
    build_sqlite(rows, 4, a.output / 'jp-ko-v4.sqlite', metadata={**PACK_METADATA, 'krdict_source': KR_SOURCE, 'krdict_license': 'CC BY-SA 2.0 KR', 'examples': 'Tatoeba CC BY 2.0 FR; OpenJLPT NOTICE'})
    if a.release:
        release_snapshot(a.output)
        write_compatibility_migration()
    print('dictionary', len(rows), 'with Korean public glossary', sum(bool(r.get('krdict')) for r in rows), 'with examples', sum(bool(r.get('tatoeba_examples')) for r in rows), 'with Korean pairs', sum(any(p.get('ko') for p in r.get('tatoeba_examples', [])) for r in rows))

if __name__ == '__main__':
    main()
