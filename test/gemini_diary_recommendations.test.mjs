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
