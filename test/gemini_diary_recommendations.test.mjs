import assert from 'node:assert/strict';
import test from 'node:test';
import {
  extractRecommendationKeys,
  resolveRecommendations,
} from '../supabase/functions/gemini-agent/diary-recommendations.ts';

function fakeDatabase(tables, concurrentlyInserted = {}) {
  const calls = [];
  let nextId = 500;
  return {
    calls,
    from(table) {
      const rows = tables[table] ?? [];
      return {
        select() {
          return {
            in(column, values) {
              calls.push(['lookup', table, column, values]);
              return { data: rows.filter(row => values.includes(row[column])) };
            },
          };
        },
        upsert(values, options) {
          assert.equal(options.ignoreDuplicates, true);
          calls.push(['insert', table, values]);
          const key = options.onConflict;
          rows.push(...(concurrentlyInserted[table] ?? []));
          const saved = values.filter(value => !rows.some(row => row[key] === value[key]))
            .map(value => ({ ...value, id: nextId++ }));
          rows.push(...saved);
          return { select: () => ({ data: saved }) };
        },
      };
    },
  };
}

const word = (word, reading, pos) => ({ type: 'word', word, reading, pos });
const grammar = word => ({ type: 'grammar', word, reading: '', pos: 'etc' });

test('public Korean dictionary and multiple examples bypass generation', async () => {
  const db = fakeDatabase({vocabulary: [], grammar: [], dictionary_lookup_entries: [{word:'経営者',reading:'けいえいしゃ',pos:'noun',entry:{
    krdict:[{id:'1',sense:'1',ko:'경영자',definition:'기업을 운영하는 사람'}],jlpt:'N2',english:['manager'],
    tatoeba_examples:[{ja:{id:1,text:'経営者です。'},en:{text:'I am a manager.'}},{ja:{id:2,text:'経営者に会った。'},ko:{id:3,text:'경영자를 만났다.'}}]
  }}]});
  await resolveRecommendations(db,[word('経営者','けいえいしゃ','noun')],()=>assert.fail('dictionary hit'));
  const row = db.calls.find(c=>c[0]==='insert')[2][0];
  assert.equal(row.meanings.ko,'경영자'); assert.deepEqual(row.level,['N2']); assert.equal(row.examples.length,2);
});

test('a unique spelling and part of speech can supply a missing reading without AI', async () => {
  const db = fakeDatabase({vocabulary:[],grammar:[],dictionary_lookup_entries:[{word:'経営者',reading:'けいえいしゃ',pos:'noun',entry:{krdict:[{ko:'경영자'}]}}]});
  await resolveRecommendations(db,[word('経営者','','noun')],()=>assert.fail('unambiguous dictionary hit'));
  assert.equal(db.calls.find(c=>c[0]==='insert')[2][0].reading,'けいえいしゃ');
});

test('matches saved words and canonical grammar titles without enrichment or writes', async () => {
  const db = fakeDatabase({
    vocabulary: [{ id: 12, word: '会う', meanings: { ko: '만나다' } }],
    grammar: [{ id: 41, title: '〜から〜まで' }],
  });
  const keys = extractRecommendationKeys([
    word('会う', 'あう', 'verb'),
    grammar('～から~まで'),
    word('会う', 'あう', 'verb'),
  ]);
  const result = await resolveRecommendations(db, keys, async () => {
    assert.fail('A saved recommendation does not need an AI definition');
  });
  assert.deepEqual(result, { wordIds: [12], grammarIds: [41] });
  assert.deepEqual(db.calls, [
    ['lookup', 'vocabulary', 'word', ['会う']],
    ['lookup', 'grammar', 'title', ['〜から〜まで']],
  ]);
});

test('uses an exact curated match and generates one batch for the remaining keys', async () => {
  const db = fakeDatabase({
    vocabulary: [{ id: 23, word: '会う' }],
    grammar: [],
    dictionary_lookup_entries: [
      { word: '映画', reading: 'えいが', pos: 'noun', entry: {
        wiktionary: { page: '映画', gloss: '영화' }, jmdict: { id: 173 },
      } },
      { word: '開く', reading: 'ひらく', pos: 'verb', entry: {
        wiktionary: { gloss: '펼치다' },
      } },
      { word: '明るい', reading: 'あかるい', pos: 'adj', entry: {
        wiktionary: { gloss: '밝다' },
      } },
    ],
  });
  const keys = extractRecommendationKeys([
    word('会う', 'あう', 'verb'),
    word('映画', 'エイガ', 'noun'),
    word('開く', 'あく', 'verb'),
    grammar('ながら'),
    word('明るい', 'あかるい', 'adjective'),
  ]);
  const result = await resolveRecommendations(db, keys, async missing => {
    assert.deepEqual(missing.map(({ word }) => word), ['開く', '〜ながら']);
    return [
      { index: 0, meaning: { ko: '열리다' }, level: 'unknown' },
      { index: 1, meaning: { ko: '하면서' }, level: 'N4', connection: '動詞ます形' },
      { index: 89, meaning: { ko: '임의 추천' } },
    ];
  });
  assert.deepEqual(result.wordIds, [23, 500, 501, 502]);
  assert.deepEqual(result.grammarIds, [503]);
  const [, , newWords] = db.calls.find(([action, table]) => action === 'insert' && table === 'vocabulary');
  assert.equal(newWords[0].meanings.ko, '영화');
  assert.equal(newWords[0].meanings._sources.jmdict.id, 173);
  assert.deepEqual(newWords[0].examples, []);
  assert.deepEqual(newWords[1].pos, ['adjective']);
  assert.equal(newWords[2].meanings.ko, '열리다');
  assert.deepEqual(newWords[2].level, ['ETC']);
});

test('does not overwrite a word moved into the shared library during generation', async () => {
  const db = fakeDatabase({ vocabulary: [] }, {
    vocabulary: [{ id: 425, word: '散歩', meanings: { ko: '기존 데이터' } }],
  });
  const keys = extractRecommendationKeys([word('散歩', 'さんぽ', 'noun')]);
  const result = await resolveRecommendations(db, keys,
    async () => [{ index: 0, meaning: { ko: '생성한 데이터' } }]);
  assert.deepEqual(result.wordIds, [425]);
  assert.deepEqual(db.calls.at(-1), ['lookup', 'vocabulary', 'word', ['散歩']]);
});

test('keeps known results when optional enrichment fails', async () => {
  const db = fakeDatabase({ vocabulary: [{ id: 2, word: '映画' }] });
  const keys = extractRecommendationKeys([
    word('映画', 'えいが', 'noun'), grammar('〜なのに'),
  ]);
  const result = await resolveRecommendations(db, keys, async () => {
    throw Object.assign(new Error('Unavailable'), { status: 503 });
  });
  assert.deepEqual(result, { wordIds: [2], grammarIds: [] });
  assert.ok(db.calls.every(([action]) => action === 'lookup'));
});

test('allows no recommendations without padding the list', async () => {
  const db = fakeDatabase({});
  const keys = extractRecommendationKeys([word('無効movie', '', 'etc'), null]);
  assert.deepEqual(await resolveRecommendations(db, keys, async () => {
    assert.fail('An empty diary result does not need filler');
  }), { wordIds: [], grammarIds: [] });
  assert.deepEqual(db.calls, []);
});

test('known library items use a single body-only RPC and skip generation', async () => {
  const calls = [];
  const db = {
    async rpc(name, params) {
      calls.push([name, params]);
      return { data: { vocabulary: [{id:1,word:'雨'}], grammar:[{id:2,title:'〜そう'}], curated:[] } };
    },
  };
  const result = await resolveRecommendations(db, [
    word('雨','あめ','noun'), {type:'grammar',word:'〜そう',reading:'そう',pos:'etc'},
  ], () => assert.fail('unneeded generation'));
  assert.deepEqual(result,{wordIds:[1],grammarIds:[2]});
  assert.deepEqual(calls,[['diary_library_lookup',{p_words:['雨'],p_titles:['〜そう']}]]);
});

import { localizedRecommendations } from '../supabase/functions/gemini-agent/diary-recommendations.ts';

test('diary recommendations use the requested language for dictionary and grammar rows', async () => {
  const db = fakeDatabase({
    vocabulary: [{id:7,meanings:{ko:'가다',en:'go',_sources:{}},examples:[{jp:'行く。',ko:'간다.',en:'I go.'}]}],
    grammar:[
      {id:8,meaning:{en:'because'},examples:[{jp:'だから',en:'therefore'}]},
      {id:9,meaning:{ko:'하지만',ja:'しかし'},examples:[{jp:'でも',en:'but'}]},
      {id:10,meaning:{ko:'그리고'},examples:[]},
    ]
  });
  const ids={wordIds:[7],grammarIds:[8,9,10]};
  assert.deepEqual(await localizedRecommendations(db,ids,'ko'),{wordIds:[7],grammarIds:[10]});
  assert.deepEqual(await localizedRecommendations(db,ids,'en'),{wordIds:[7],grammarIds:[8]});
  assert.deepEqual(await localizedRecommendations(db,ids,'ja'),{wordIds:[],grammarIds:[9]});
  assert.ok(db.calls.every(call=>call[0]==='lookup'));
});

test('a library outage does not trigger generation or fail the correction', async () => {
  const db = {rpc: async () => ({data:null,error:new Error('Unavailable')})};
  assert.deepEqual(await resolveRecommendations(db,[word('雨','あめ','noun')],async()=>assert.fail('generation')),
    {wordIds:[],grammarIds:[]});
});

test('rejected generated grammar insert preserves existing localized recommendations', async () => {
  const db = fakeDatabase({vocabulary:[{id:28,word:'雨',meanings:{ko:'비'}}]});
  const from = db.from.bind(db);
  db.from = table => table === 'grammar'
    ? {...from(table), upsert(){throw Error('Insert failed');}}
    : from(table);
  const ids = await resolveRecommendations(db,[word('雨','あめ','noun'),grammar('〜なのに')],async()=>[
    {index:0,meaning:{ko:'인데도'},example_jp:'雨なのに。',example_ko:'비가 오는데도.'}
  ]);
  assert.deepEqual(await localizedRecommendations(db,ids,'ko'),{wordIds:[28],grammarIds:[]});
});

test('production resolver keeps known localized entries without any enrichment callback', async () => {
  const db = fakeDatabase({
    vocabulary: [{ id: 7, word: '公園', meanings: { ko: '공원' } }],
    grammar: [{ id: 8, title: '〜ながら', meaning: { ko: '~하면서' } }],
  });
  const ids = await resolveRecommendations(db, [
    word('公園', 'こうえん', 'noun'), word('未知語', 'みちご', 'noun'), grammar('〜ながら'), grammar('〜らしい'),
  ]);
  assert.deepEqual(await localizedRecommendations(db, ids, 'ko'), { wordIds: [7], grammarIds: [8] });
  assert.ok(db.calls.every(([action]) => action === 'lookup'));
});

test('a Japanese-only example is reused even when no translation is available', async () => {
  const db = fakeDatabase({ dictionary_lookup_entries: [
    {word:'猫', reading:'ねこ', pos:'noun', entry:{
      wiktionary:{gloss:'고양이'}, tatoeba:{ja:{id:1,text:'猫が寝ている。'}}
    }},
    {word:'犬', reading:'いぬ', pos:'noun', entry:{tatoeba:{ja:{id:2,text:'犬が走る。'}}}},
  ]});
  await resolveRecommendations(db,[word('猫','ねこ','noun'),word('犬','いぬ','noun')],
    () => assert.fail('existing examples must not trigger generation'));
  const [row] = db.calls.find(c => c[0] === 'insert')[2];
  assert.equal(row.examples[0].jp,'猫が寝ている。');
  assert.equal(row.examples[0].source.name,'Tatoeba');
});

test('generated fallback is marked for its exact dictionary variant and reused', async () => {
  const key = word('早い','はやい','adj');
  const db = fakeDatabase({});
  await resolveRecommendations(db,[key],async () => [
    { index:0, meaning:{ko:'이르다'}, example_jp:'まだ早い。', example_ko:'아직 이르다.' },
  ]);
  const [row] = db.calls.find(c => c[0] === 'insert')[2];
  assert.deepEqual(row.examples[0].source,{name:'AI',pos:'adj'});
  const cached = fakeDatabase({ dictionary_lookup_entries:[
    {word:key.word, reading:key.reading, pos:key.pos, entry:{
      wiktionary:{gloss:'이르다'}, generated_examples:row.examples
    }},
  ]});
  await resolveRecommendations(cached,[key],() => assert.fail('example already saved'));
  assert.deepEqual(cached.calls.find(c => c[0] === 'insert')[2][0].examples,row.examples);
});
