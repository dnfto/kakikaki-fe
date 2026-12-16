export const diaryEnrichmentBudgetMs = 6500;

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
  krdict?: { id: string; sense: string; ko: string; definition: string }[];
  english?: string[];
  jmdict?: { id?: number };
  tatoeba?: {
    ja: { text: string; id: number; author?: string };
    ko?: { text: string; id: number; author?: string };
    en?: { text: string };
  };
  tatoeba_examples?: NonNullable<DictionaryEntry['tatoeba']>[];
  generated_examples?: { jp: string; ko?: string; en?: string; source?: { name?: string } }[];
  jlpt?: string;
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

type LibrarySnapshot = {
  vocabulary: RecommendationRow[];
  grammar: RecommendationRow[];
  curated: DictionaryRow[];
};

interface RecommendationDatabase {
  rpc?(
    name: 'diary_library_lookup',
    params: { p_words: string[]; p_titles: string[] },
  ): PromiseLike<{ data: LibrarySnapshot | null; error: unknown }>;
  from(table: Library | 'dictionary_lookup_entries'): {
    select(columns: string): { in(column: string, values: string[] | number[]): QueryResult };
    upsert(
      rows: NewRow[],
      options: { onConflict: string; ignoreDuplicates: boolean },
    ): {
      select(columns: string): QueryResult;
    };
  };
}

export const recommendationPositions = [
  'noun',
  'verb',
  'adj',
  'adv',
  'pron',
  'particle',
  'intj',
  'conj',
  'phrase',
  'name',
  'prefix',
  'suffix',
  'counter',
  'num',
  'etc',
];

const vocabularyPositions: Record<string, string> = {
  noun: 'noun',
  verb: 'verb',
  adj: 'adjective',
  adv: 'adverb',
  pron: 'pronoun',
  particle: 'particle',
  phrase: 'expression',
  name: 'noun',
  num: 'noun',
};

const positionAliases: Record<string, string> = {
  adjective: 'adj',
  adverb: 'adv',
  pronoun: 'pron',
  interjection: 'intj',
  conjunction: 'conj',
  expression: 'phrase',
  'proper noun': 'name',
  numeral: 'num',
  number: 'num',
};

function cleanText(value: unknown): string {
  return typeof value === 'string' ? value.trim() : '';
}

function normalizedPos(value: unknown): string {
  const position = cleanText(value).toLowerCase();
  return positionAliases[position] ?? position;
}

function hiragana(value: string): string {
  return value
    .normalize('NFKC')
    .replace(/[ァ-ヶ]/g, (char) => String.fromCharCode(char.charCodeAt(0) - 0x60));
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
    if (
      bareWord.length > 80 ||
      !/[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]/u.test(bareWord) ||
      !/^[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}々〆ー・〜…/()。、]+$/u.test(bareWord)
    )
      continue;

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

async function librarySnapshot(
  db: RecommendationDatabase,
  words: string[],
  titles: string[],
): Promise<LibrarySnapshot> {
  if (!words.length && !titles.length) return { vocabulary: [], grammar: [], curated: [] };
  if (db.rpc) {
    const { data, error } = await db.rpc('diary_library_lookup', { p_words: words, p_titles: titles });
    if (error || !data) throw error ?? new Error('Library lookup failed');
    return data;
  }
  // In-memory adapters have no SQL RPC.
  const [vocabulary, grammar] = await Promise.all([
    fetchRows<RecommendationRow>(db, 'vocabulary', 'id, word', 'word', words),
    fetchRows<RecommendationRow>(db, 'grammar', 'id, title', 'title', titles),
  ]);
  const stored = new Set(vocabulary.map((row) => row.word));
  const curated = await fetchRows<DictionaryRow>(
    db,
    'dictionary_lookup_entries',
    'word, reading, pos, entry',
    'word',
    words.filter((word) => !stored.has(word)),
  );
  return { vocabulary, grammar, curated };
}

async function insertRows(
  db: RecommendationDatabase,
  table: Library,
  key: LibraryKey,
  rows: NewRow[],
): Promise<number[]> {
  if (!rows.length) return [];
  const columns = 'id, ' + key;
  const { data, error } = await db
    .from(table)
    .upsert(rows, { onConflict: key, ignoreDuplicates: true })
    .select(columns);
  if (error) throw error;

  const inserted = (data ?? []) as RecommendationRow[];
  const insertedKeys = new Set(inserted.map((row) => row[key]));
  const existing = rows.map((row) => row[key] as string).filter((name) => !insertedKeys.has(name));
  // An in-flight diary may register the same word after the initial lookup.
  const concurrent = db.rpc
    ? (await librarySnapshot(db, key === 'word' ? existing : [], key === 'title' ? existing : []))[table]
    : await fetchRows<RecommendationRow>(db, table, columns, key, existing);
  return [...inserted, ...concurrent].map((row) => row.id);
}

function dictionaryGloss(entry: DictionaryEntry): string {
  const wiki = cleanText(entry.wiktionary?.gloss);
  return [
    wiki,
    ...new Set((entry.krdict ?? []).map((s) => cleanText(s.ko)).filter((s) => s && !wiki.includes(s))),
  ]
    .filter(Boolean)
    .join(' / ');
}

function dictionaryExamples(entry: DictionaryEntry) {
  const pairs = [entry.tatoeba, ...(entry.tatoeba_examples ?? [])];
  const examples = [
    ...new Map(
      pairs
        .filter((pair) => cleanText(pair?.ja?.text))
        .map((pair) => [pair!.ja.id ?? pair!.ja.text, pair!]),
    ).values(),
  ];
  if (!examples.length) {
    return (entry.generated_examples ?? []).filter((row) => cleanText(row.jp));
  }
  return examples.map((pair) => ({
    jp: pair.ja.text,
    ko: pair.ko?.text ?? '',
    en: pair.en?.text ?? '',
    source: { name: 'Tatoeba', ...pair },
  }));
}

function curatedRow(key: RecommendationKey, entry: DictionaryEntry): NewRow {
  const gloss = dictionaryGloss(entry);
  // Retain the source records when registering a word for future recommendations.
  const sources = {
    jmdict: { id: entry.jmdict?.id, url: 'https://www.edrdg.org/edrdg/licence.html' },
    ...(entry.wiktionary
      ? {
          wiktionary: {
            url: 'https://ko.wiktionary.org/wiki/' + encodeURIComponent(entry.wiktionary.page ?? key.word),
          },
        }
      : {}),
    ...(entry.krdict
      ? { krdict: { url: 'https://krdict.korean.go.kr/', records: entry.krdict, license: 'CC BY-SA 2.0 KR' } }
      : {}),
  };

  return {
    word: key.word,
    reading: key.reading,
    ruby: /\p{Script=Han}/u.test(key.word) ? '[' + key.word + '](' + key.reading + ')' : key.word,
    pos: [vocabularyPositions[key.pos] ?? 'etc'],
    level: [/^N[1-5]$/.test(entry.jlpt ?? '') ? entry.jlpt : 'ETC'],
    meanings: { ko: gloss, en: entry.english?.join(' / ') ?? '', _sources: sources },
    examples: dictionaryExamples(entry),
  };
}

function decodeNewRow(key: MissingRecommendation, details: Record<string, unknown>): NewRow | null {
  const rawMeanings = details.meaning as Record<string, unknown> | undefined;
  const meaning = Object.fromEntries(
    ['ko', 'ja', 'en']
      .map((language) => [language, cleanText(rawMeanings?.[language])])
      .filter(([, value]) => value),
  );
  if (!Object.keys(meaning).length) return null;

  const reading = hiragana(cleanText(details.reading));
  const ruby = (cleanText(details.ruby) || key.word).replace(/^[~～]/, '〜');
  const level = cleanText(details.level);
  const jlpt = /^N[1-5]$/.test(level) ? level : 'ETC';
  const example = {
    jp: cleanText(details.example_jp),
    ko: cleanText(details.example_ko),
    en: cleanText(details.example_en),
    ...(key.type === 'word' ? { source: { name: 'AI', pos: key.pos } } : {}),
  };
  const common = {
    reading: key.reading || (isKana(reading) ? reading : null),
    ruby: key.type === 'grammar' && !ruby.startsWith('〜') ? '〜' + ruby : ruby,
    examples: example.jp ? [example] : [],
  };

  return key.type === 'word'
    ? {
        ...common,
        word: key.word,
        pos: [vocabularyPositions[key.pos] ?? 'etc'],
        level: [jlpt],
        meanings: meaning,
      }
    : { ...common, title: key.word, level: jlpt, meaning, connection: cleanText(details.connection) };
}

export async function resolveRecommendations(
  db: RecommendationDatabase,
  keys: RecommendationKey[],
  enrich?: (missing: MissingRecommendation[]) => Promise<unknown>,
): Promise<{ wordIds: number[]; grammarIds: number[] }> {
  const words = keys.filter((key) => key.type === 'word').map((key) => key.word);
  const titles = keys.filter((key) => key.type === 'grammar').map((key) => key.word);
  const snapshot = await librarySnapshot(db, words, titles).catch(() => {
    console.warn('Diary recommendation lookup failed');
    return null;
  });
  if (!snapshot) return { wordIds: [], grammarIds: [] };
  const { vocabulary, grammar, curated } = snapshot;
  const storedWords = new Set(vocabulary.map((row) => row.word));
  const storedGrammar = new Set(grammar.map((row) => row.title));
  const missing = keys.filter((key) =>
    key.type === 'word' ? !storedWords.has(key.word) : !storedGrammar.has(key.word),
  );
  const newWords: NewRow[] = [];
  const newGrammar: NewRow[] = [];
  const unresolved: MissingRecommendation[] = [];
  for (const key of missing) {
    const candidates =
      key.type === 'word'
        ? curated.filter(
            (row) =>
              row.word === key.word &&
              (!key.reading || hiragana(row.reading) === key.reading) &&
              (key.pos === 'etc' || normalizedPos(row.pos) === key.pos),
          )
        : [];
    const known = candidates.length === 1 ? candidates[0] : undefined;
    if (known && dictionaryGloss(known.entry)) {
      newWords.push(
        curatedRow({ ...key, reading: hiragana(known.reading), pos: normalizedPos(known.pos) }, known.entry),
      );
    } else if (!candidates.some((row) => dictionaryExamples(row.entry).length > 0)) {
      // Never ask for another example just because the gloss is missing or
      // the reading is ambiguous. Leave those gaps to catalog suggestions.
      unresolved.push({ ...key, index: unresolved.length });
    }
  }

  if (enrich && unresolved.length) {
    // Only historical benchmark runs opt into an additional model request.
    // Diary completion fills gaps with localized catalog entries in Postgres.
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
    insertRows(db, 'vocabulary', 'word', newWords).catch(() => {
      console.warn('Diary recommended word registration failed');
      return [];
    }),
    insertRows(db, 'grammar', 'title', newGrammar).catch(() => {
      console.warn('Diary recommended grammar registration failed');
      return [];
    }),
  ]);

  return {
    wordIds: [...vocabulary.map((row) => row.id), ...wordIds],
    grammarIds: [...grammar.map((row) => row.id), ...grammarIds],
  };
}

export function providerErrorStatus(error: unknown): number | null {
  return typeof error === 'object' && error !== null && 'status' in error && typeof error.status === 'number'
    ? error.status
    : null;
}

// Check existing library rows as well as new inserts. Older clients substitute a
// different language when a translation is absent. Never modify shared entries.
export async function localizedRecommendations(
  db: RecommendationDatabase,
  ids: { wordIds: number[]; grammarIds: number[] },
  language: string,
) {
  const locale = language === 'ja' || language === 'en' ? language : 'ko';
  const eligible = async (table: Library, values: number[]) => {
    if (!values.length) return [];
    const field = table === 'vocabulary' ? 'meanings' : 'meaning';
    try {
      const { data, error } = await db
        .from(table)
        .select('id,' + field + ',examples')
        .in('id', values);
      if (error || !data) return [];
      const allowed = new Set<number>();
      for (const row of data as Record<string, any>[]) {
        if (!cleanText(row[field]?.[locale])) continue;
        const examples = Array.isArray(row.examples) ? row.examples : [];
        if (
          locale !== 'ja' &&
          examples.some((ex: any) => !cleanText(ex?.[locale]) && (cleanText(ex?.en) || cleanText(ex?.ko)))
        )
          continue;
        allowed.add(row.id);
      }
      return values.filter((id) => allowed.has(id));
    } catch {
      console.warn('Diary recommendation language lookup unavailable');
      return [];
    }
  };
  const [wordIds, grammarIds] = await Promise.all([
    eligible('vocabulary', ids.wordIds),
    eligible('grammar', ids.grammarIds),
  ]);
  return { wordIds, grammarIds };
}
