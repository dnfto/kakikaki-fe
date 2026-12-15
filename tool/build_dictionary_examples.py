"""Build a reviewed Tatoeba overlay from local official TSV exports."""
import argparse
import bz2
import json
from pathlib import Path
from build_dictionary_pack import ROOT, read_seed_sql

# Reviewed direct translations, grouped by exact dictionary noun identity.
REVIEWED = {
    '公園': [(10901738, 13143784), (8553835, 9392943), (165361, 13250296)],
    '電車': [(13167180, 13167182), (479989, 9392889), (11003528, 13306347)],
    '写真': [(4900581, 4952740), (342146, 13253087), (9696360, 9696364)],
    '仕事': [(1147452, 2998124), (11323647, 13258725), (9751998, 10297013)],
    '学校': [(6828190, 8700737), (6828196, 8700738), (12324517, 13161192)],
    '映画': [(13164768, 13164771), (156780, 507533), (3239873, 961992)],
    '電話': [(3559212, 4710391), (154915, 13229402), (537009, 8022202)],
    '本': [(218297, 2812868), (1944380, 1870364), (1944414, 1587308)],
    '猫': [(11103075, 13142384), (13017484, 13017483), (202390, 13306352)],
    '犬': [(3326563, 3191813), (175293, 4705809), (81917, 4952570)],
    '友達': [(9573157, 8358579), (889757, 1587301), (13113719, 13113716)],
    '日本語': [(3456445, 13236062), (154718, 13250329), (10986194, 13155953)],
    '料理': [(8689713, 13250684), (86256, 7966268), (11583939, 13319292)],
    '旅行': [(2374945, 7966854)],
    '駅': [(109599, 13248342), (481097, 13182896), (188906, 13250714)],
}

def sentences(path, wanted):
    result = {}
    with bz2.open(path, 'rt', encoding='utf-8') as stream:
        for line in stream:
            fields = line.rstrip('\n').split('\t')
            if len(fields) >= 4 and int(fields[0]) in wanted and fields[3] not in ('', '\\N'):
                result[int(fields[0])] = dict(id=int(fields[0]), text=fields[2], author=fields[3])
    return result

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('links', 'jpn', 'kor'):
        parser.add_argument('--' + name, type=Path, required=True)
    args = parser.parse_args()
    with bz2.open(args.links, 'rt') as stream:
        links = {tuple(map(int, line.split())) for line in stream}
    wanted = {pair for pairs in REVIEWED.values() for pair in pairs}
    assert wanted <= links
    ja = sentences(args.jpn, {a for a, _ in wanted})
    ko = sentences(args.kor, {b for _, b in wanted})
    rows = read_seed_sql(ROOT / 'supabase/migrations/20261202075000_seed_dictionary_pack_v2.sql')
    overlay = {}
    for word, pairs in REVIEWED.items():
        matches = [r['jmdict'] for r in rows if r['jmdict']['word'] == word and r['jmdict']['pos'] == 'noun']
        assert len(matches) == 1, word
        item = matches[0]
        key = '\t'.join(str(item[k]) for k in ('word', 'reading', 'pos'))
        overlay[key] = [{'ja': ja[a], 'ko': ko[b]} for a, b in pairs]
    (ROOT / 'assets/data/dictionary_examples.json').write_text(json.dumps(overlay, ensure_ascii=False, indent=2) + '\n')
    data = json.dumps(overlay, ensure_ascii=False)
    (ROOT / 'supabase/migrations/20261210090000_dictionary_examples.sql').write_text(
        '-- Reviewed directly linked Tatoeba examples; CC BY 2.0 FR.\n'
        'update public.dictionary_lookup_entries as d\n'
        "set entry = jsonb_set(jsonb_set(d.entry, '{tatoeba_examples}', e.value),\n"
        "  '{tatoeba}', coalesce(d.entry->'tatoeba', e.value->0))\n"
        f'from jsonb_each($examples${data}$examples$::jsonb) e\n'
        "where concat_ws(chr(9), d.word, d.reading, d.pos) = e.key;\n")
    print(f'{len(overlay)} terms, {len(wanted)} sentence pairs')

if __name__ == '__main__':
    main()
