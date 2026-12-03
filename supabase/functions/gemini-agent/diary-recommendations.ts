type RecommendationType = 'word' | 'grammar';

interface RecommendationKey {
  type: RecommendationType;
  word: string;
  reading: string;
  pos: string;
}

interface MissingRecommendation extends RecommendationKey {
  index: number;
}

interface RecommendationRow {
  id: number;
  word?: string;
  title?: string;
}

interface DictionaryEntry {
  wiktionary?: { page?: string; gloss?: string };
  jmdict?: { id?: number };
  tatoeba?: {
    ja: { text: string; id: number; author: string };
    ko: { text: string; id: number; author: string };
  };
}

interface DictionaryRow {
  word: string;
  reading: string;
  pos: string;
  entry: DictionaryEntry;
}

type Library = 'vocabulary' | 'grammar';
type LibraryKey = 'word' | 'title';
type NewRow = Record<string, unknown>;
type QueryResult = PromiseLike<{ data: unknown[] | null; error: unknown }>;

interface RecommendationDatabase {
  from(table: Library | 'dictionary_lookup_entries'): {
    select(columns: string): { in(column: string, values: string[]): QueryResult };
    upsert(rows: NewRow[], options: { onConflict: string; ignoreDuplicates: boolean }): {
      select(columns: string): QueryResult;
    };
  };
}

export const recommendationPositions = [
  'noun', 'verb', 'adj', 'adv', 'pron', 'particle', 'intj', 'conj', 'phrase',
  'name', 'prefix', 'suffix', 'counter', 'num', 'etc',
];

const vocabularyPositions: Record<string, string> = {
  noun: 'noun', verb: 'verb', adj: 'adjective', adv: 'adverb', pron: 'pronoun',
  particle: 'particle', phrase: 'expression', name: 'noun', num: 'noun',
};

const positionAliases: Record<string, string> = {
  adjective: 'adj', adverb: 'adv', pronoun: 'pron', interjection: 'intj',
  conjunction: 'conj', expression: 'phrase', 'proper noun': 'name',
  numeral: 'num', number: 'num',
};

function cleanText(value: unknown): string {
  return typeof value === 'string' ? value.trim() : '';
}

function normalizedPos(value: unknown): string {
  const position = cleanText(value).toLowerCase();
  return positionAliases[position] ?? position;
}

function hiragana(value: string): string {
  return value.normalize('NFKC').replace(/[ァ-ヶ]/g, char =>
    String.fromCharCode(char.charCodeAt(0) - 0x60)
  );
}

function isKana(value: string): boolean {
  return /^[\p{Script=Hiragana}ー]+$/u.test(value);
}

export function extractRecommendationKeys(items: unknown): RecommendationKey[] {
  if (!Array.isArray(items)) return [];

  const entries = new Map<string, RecommendationKey>();
  for (const item of items) {
    if (!item || (item.type !== 'word' && item.type !== 'grammar')) continue;
    const rawWord = cleanText(item.word).normalize('NFKC').replace(/[~～]/g, '〜');
    const bareWord = rawWord.replace(/^〜+/, '');
    if (bareWord.length > 80 ||
        !/[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]/u.test(bareWord) ||
        !/^[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}々〆ー・〜…/()。、]+$/u.test(bareWord)) continue;

    const word = item.type === 'grammar' ? '〜' + bareWord : bareWord;
    const key = item.type + ':' + word;
    if (entries.has(key)) continue;

    const reading = hiragana(cleanText(item.reading).replace(/^[〜～~]+/, ''));
    const kanaWord = hiragana(bareWord);
    const pos = normalizedPos(item.pos);
    entries.set(key, {
      type: item.type,
      word,
      reading: isKana(reading) ? reading : isKana(kanaWord) ? kanaWord : '',
      pos: recommendationPositions.includes(pos) ? pos : 'etc',
    });
    if (entries.size === 5) break;
  }
  return [...entries.values()];
}

async function fetchRows<Row>(
  db: RecommendationDatabase,
  table: Library | 'dictionary_lookup_entries',
  columns: string,
  key: LibraryKey,
  values: string[],
): Promise<Row[]> {
  if (!values.length) return [];
  const { data, error } = await db.from(table).select(columns).in(key, values);
  if (error) throw error;
  return (data ?? []) as Row[];
}

async function insertRows(
  db: RecommendationDatabase,
  table: Library,
  key: LibraryKey,
  rows: NewRow[],
): Promise<number[]> {
  if (!rows.length) return [];
  const columns = 'id, ' + key;
  const { data, error } = await db.from(table)
    .upsert(rows, { onConflict: key, ignoreDuplicates: true }).select(columns);
  if (error) throw error;

  const inserted = (data ?? []) as RecommendationRow[];
  const insertedKeys = new Set(inserted.map(row => row[key]));
  const existing = rows.map(row => row[key] as string)
    .filter(name => !insertedKeys.has(name));
  // An in-flight diary may register the same word after the initial lookup.
  const concurrent = await fetchRows<RecommendationRow>(db, table, columns, key, existing);
  return [...inserted, ...concurrent].map(row => row.id);
}

function curatedRow(key: RecommendationKey, entry: DictionaryEntry): NewRow {
  const gloss = cleanText(entry.wiktionary?.gloss);
  const pair = entry.tatoeba;
  // Retain the source records when registering a word for future recommendations.
  const sources = {
    jmdict: { id: entry.jmdict?.id, url: 'https://www.edrdg.org/edrdg/licence.html' },
    wiktionary: { url: 'https://ko.wiktionary.org/wiki/' +
      encodeURIComponent(entry.wiktionary?.page ?? key.word) },
  };

  return {
    word: key.word,
    reading: key.reading,
    ruby: /\p{Script=Han}/u.test(key.word) ? '[' + key.word + '](' + key.reading + ')' : key.word,
    pos: [vocabularyPositions[key.pos] ?? 'etc'],
    level: ['ETC'],
    meanings: { ko: gloss, _sources: sources },
    examples: pair?.ja?.text && pair?.ko?.text
      ? [{ jp: pair.ja.text, ko: pair.ko.text, source: { name: 'Tatoeba', ...pair } }]
      : [],
  };
}

function decodeNewRow(key: MissingRecommendation, details: Record<string, unknown>): NewRow | null {
  const rawMeanings = details.meaning as Record<string, unknown> | undefined;
  const meaning = Object.fromEntries(['ko', 'ja', 'en']
    .map(language => [language, cleanText(rawMeanings?.[language])])
    .filter(([, value]) => value));
  if (!Object.keys(meaning).length) return null;

  const reading = hiragana(cleanText(details.reading));
  const ruby = (cleanText(details.ruby) || key.word).replace(/^[~～]/, '〜');
  const level = cleanText(details.level);
  const jlpt = /^N[1-5]$/.test(level) ? level : 'ETC';
  const example = {
    jp: cleanText(details.example_jp),
    ko: cleanText(details.example_ko),
    en: cleanText(details.example_en),
  };
  const common = {
    reading: key.reading || (isKana(reading) ? reading : null),
    ruby: key.type === 'grammar' && !ruby.startsWith('〜') ? '〜' + ruby : ruby,
    examples: example.jp ? [example] : [],
  };

  return key.type === 'word'
    ? { ...common, word: key.word, pos: [vocabularyPositions[key.pos] ?? 'etc'], level: [jlpt], meanings: meaning }
    : { ...common, title: key.word, level: jlpt, meaning, connection: cleanText(details.connection) };
}

export async function resolveRecommendations(
  db: RecommendationDatabase,
  keys: RecommendationKey[],
  enrich: (missing: MissingRecommendation[]) => Promise<unknown>,
): Promise<{ wordIds: number[]; grammarIds: number[] }> {
  const words = keys.filter(key => key.type === 'word').map(key => key.word);
  const titles = keys.filter(key => key.type === 'grammar').map(key => key.word);
  const [vocabulary, grammar] = await Promise.all([
    fetchRows<RecommendationRow>(db, 'vocabulary', 'id, word', 'word', words),
    fetchRows<RecommendationRow>(db, 'grammar', 'id, title', 'title', titles),
  ]);

  const storedWords = new Set(vocabulary.map(row => row.word));
  const storedGrammar = new Set(grammar.map(row => row.title));
  const missing = keys.filter(key =>
    key.type === 'word' ? !storedWords.has(key.word) : !storedGrammar.has(key.word)
  );
  const curated = await fetchRows<DictionaryRow>(
    db, 'dictionary_lookup_entries', 'word, reading, pos, entry', 'word',
    missing.filter(key => key.type === 'word' && key.reading).map(key => key.word),
  );

  const newWords: NewRow[] = [];
  const newGrammar: NewRow[] = [];
  const unresolved: MissingRecommendation[] = [];
  for (const key of missing) {
    const known = key.type === 'word' && curated.find(row =>
      row.word === key.word && hiragana(row.reading) === key.reading &&
      normalizedPos(row.pos) === key.pos && cleanText(row.entry.wiktionary?.gloss) !== ''
    );
    if (known) {
      newWords.push(curatedRow(key, known.entry));
    } else {
      unresolved.push({ ...key, index: unresolved.length });
    }
  }

  if (unresolved.length) {
    // Recommendations are optional. A failed provider call may leave some keys
    // unresolved while the correction and known entries remain usable.
    let generated: unknown;
    try {
      generated = await enrich(unresolved);
    } catch (error) {
      console.warn('Diary recommendation enrichment failed:', providerErrorStatus(error));
    }
    if (Array.isArray(generated)) {
      const seen = new Set<number>();
      for (const item of generated) {
        if (!item || !Number.isInteger(item.index) || seen.has(item.index)) continue;
        const key = unresolved[item.index];
        if (!key) continue;
        const row = decodeNewRow(key, item);
        if (!row) continue;
        seen.add(item.index);
        if (key.type === 'word') newWords.push(row);
        else newGrammar.push(row);
      }
    }
  }

  const [wordIds, grammarIds] = await Promise.all([
    insertRows(db, 'vocabulary', 'word', newWords),
    insertRows(db, 'grammar', 'title', newGrammar),
  ]);

  return {
    wordIds: [...vocabulary.map(row => row.id), ...wordIds],
    grammarIds: [...grammar.map(row => row.id), ...grammarIds],
  };
}

export function providerErrorStatus(error: unknown): number | null {
  return typeof error === 'object' && error !== null &&
      'status' in error && typeof error.status === 'number'
    ? error.status
    : null;
}
