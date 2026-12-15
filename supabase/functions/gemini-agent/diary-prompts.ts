import { recommendationPositions } from './diary-recommendations.ts';
const SchemaType = { STRING: 'string', INTEGER: 'integer', ARRAY: 'array', OBJECT: 'object' };
const stringField = { type: SchemaType.STRING };
export const correctionSchema = {
  type: SchemaType.OBJECT,
  properties: {
    corrected_text: stringField,
    content_furigana: stringField,
    corrected_content_furigana: stringField,
    spelling_feedback: {
      type: SchemaType.ARRAY,
      items: {
        type: SchemaType.OBJECT,
        properties: { original: stringField, corrected: stringField, reason: stringField },
        required: ['original', 'corrected', 'reason'],
      },
    },
    recommendations: {
      type: SchemaType.ARRAY,
      items: {
        type: SchemaType.OBJECT,
        properties: {
          type: { type: SchemaType.STRING, format: 'enum', enum: ['word', 'grammar'] },
          word: stringField,
          reading: stringField,
          pos: { type: SchemaType.STRING, format: 'enum', enum: recommendationPositions },
        },
        required: ['type', 'word', 'reading', 'pos'],
      },
    },
  },
  required: [
    'corrected_text',
    'content_furigana',
    'corrected_content_furigana',
    'spelling_feedback',
    'recommendations',
  ],
};

export const enrichmentSchema = {
  type: SchemaType.ARRAY,
  items: {
    type: SchemaType.OBJECT,
    properties: {
      index: { type: SchemaType.INTEGER },
      reading: stringField,
      ruby: stringField,
      meaning: {
        type: SchemaType.OBJECT,
        properties: { ko: stringField, ja: stringField, en: stringField },
        required: ['ko', 'ja', 'en'],
      },
      level: stringField,
      connection: stringField,
      example_jp: stringField,
      example_ko: stringField,
      example_en: stringField,
    },
    required: [
      'index',
      'reading',
      'ruby',
      'meaning',
      'level',
      'connection',
      'example_jp',
      'example_ko',
      'example_en',
    ],
  },
};

const lookupInstructions = `Recommend 0–5 useful words or grammar from the correction. Use plain dictionary forms, hiragana readings, and 〜 prefix plus pos "etc" for grammar.`;
const markup =
  'Ruby: [漢字](かんじ) only, every kanji word once per occurrence. Keep kana outside: [食](た)べた, 運動する. Never output [漢字] without a reading. If unsure, leave the word unbracketed. Preserve paragraphs.';
const fullInstructions = `${markup}
content_furigana: exact input with ruby. corrected_content_furigana: full correction with ruby, or "" only if unchanged.
${lookupInstructions}`;

export const singleCopySchema = {
  type: 'object',
  properties: {
    corrected_content_furigana: stringField,
    spelling_feedback: correctionSchema.properties.spelling_feedback,
    recommendations: correctionSchema.properties.recommendations,
  },
  required: ['corrected_content_furigana', 'spelling_feedback', 'recommendations'],
};

// When the previous model supplied usable source readings but no valid
// explanation, have a different model independently review the original.
export const reviewSchema = {
  type: 'object',
  properties: {
    spelling_feedback: correctionSchema.properties.spelling_feedback,
    recommendations: correctionSchema.properties.recommendations,
  },
  required: ['spelling_feedback', 'recommendations'],
};

export function reviewPrompt(prompt: string) {
  return (
    prompt.slice(0, -fullInstructions.length) +
    'Return only spelling_feedback and recommendations. Do not copy the diary. Correct clear errors only. Do not restyle natural Japanese. ' +
    'Quote each edit exactly once from the input in original. Use unique non-overlapping spans with context. ' +
    'Put its replacement in corrected. Keep both nonempty. If no edit is needed, give a usage note with the same exact quote in both fields.\n' +
    'Use the requested explanation language for every reason, including usage notes. ' +
    lookupInstructions
  );
}

// Short entries still need original readings for words removed by the correction.
export const annotatedSchema = {
  type: 'object',
  properties: { content_furigana: stringField, ...singleCopySchema.properties },
  required: ['content_furigana', ...singleCopySchema.required],
};

export function usesAnnotatedPrompt(prompt: string) {
  return prompt.endsWith(fullInstructions);
}

// Only the production prompt opts in. Historical benchmark variants keep their own contract.
export function singleCopyPrompt(prompt: string, original: string) {
  if (Array.from(original).length <= 500 || !usesAnnotatedPrompt(prompt)) return;
  return (
    prompt.slice(0, -fullInstructions.length) +
    'Write at least one spelling_feedback item. For insertions or deletions quote surrounding words on both sides so neither field is blank. Explain the actual change before suggesting vocabulary.\n' +
    lookupInstructions +
    '\n' +
    markup +
    ' corrected_content_furigana: full corrected diary with ruby, even if unchanged. Example: [今日](きょう)は[雨](あめ)でした。 Never return plain kanji. No omissions.'
  );
}

// Only constant codes cross the logging boundary. Provider messages can contain text.
export class CorrectionError extends Error {
  constructor(code: 'ruby' | 'missing_ruby' | 'short' | 'notes' | 'text' | 'language' | 'schema') {
    super('diary_' + code);
  }
}

// Keep the visible Japanese unchanged. Move kana outside a reading only
// when both the spelling and its pronunciation have exactly that affix.
const basePattern = /[\p{Script=Han}々〆ぁ-ゖァ-ヺー0-9０-９]+/gu;
const kana = (s: string) =>
  s.normalize('NFKC').replace(/[ァ-ヶ]/gu, (c) => String.fromCharCode(c.charCodeAt(0) - 96));
export function canonicalRuby(text: string, reference?: string) {
  const render = (_: string, base: string, raw: string) => {
    let reading = kana(raw.trim());
    if (!/^[ぁ-ゖー]+$/u.test(reading)) throw new CorrectionError('ruby');
    if (!/\p{Script=Han}/u.test(base)) {
      if (kana(base) === reading) return base;
      throw new CorrectionError('ruby');
    }
    let left = '',
      right = '';
    while (base.length > 1 && reading.length > 1 && kana(base[0]) === reading[0]) {
      left += base[0];
      base = base.slice(1);
      reading = reading.slice(1);
    }
    while (base.length > 1 && reading.length > 1 && kana(base.slice(-1)) === reading.slice(-1)) {
      right = base.slice(-1) + right;
      base = base.slice(0, -1);
      reading = reading.slice(0, -1);
    }
    return left + '[' + base + '](' + reading + ')' + right;
  };
  const base = '(' + basePattern.source + ')';
  const reading = '([ぁ-ゖァ-ヺーｦ-ﾟ]+)';
  const wrap = (start: string, mid: string, end: string) =>
    new RegExp(start + base + mid + reading + end, 'gu');
  const marked = text
    .replace(
      wrap('<ruby>(?:<rb>)?', '(?:</rb>)?(?:<rp>[(（]</rp>)?<rt>', '</rt>(?:<rp>[)）]</rp>)?</ruby>'),
      render,
    )
    .replace(wrap('[|｜]', '《', '》'), render)
    .replace(/([\p{Script=Han}々〆]+)《([ぁ-ゖァ-ヺーｦ-ﾟ]+)》/gu, render)
    .replace(wrap('[［\\[] *', ' *[］\\]] *[（(] *', ' *[）)]'), render);
  // Parentheses can be real prose. Convert only when the supplied plain
  // text proves that they are annotations, never on a guess.
  const plain = (s: string) => s.replace(/\[([^\]\n]+)\]\([ぁ-ゖー]+\)/gu, '$1');
  let result = marked;
  if (reference !== undefined && plain(result) !== reference) {
    const repaired = result
      .replace(/([\p{Script=Han}々]+)[［\[]([ぁ-ゖァ-ヺー]+)[］\]]/gu, render)
      .replace(/([\p{Script=Han}々]+)[（(]([ぁ-ゖァ-ヺー]+)[）)]/gu, render)
      .replace(/([\p{Script=Han}々]+)\[\1\]\(([ぁ-ゖー]+)\)/gu, '[$1]($2)');
    if (plain(repaired) === reference) result = repaired;
  }
  if (
    /<\/?(?:ruby|rt|rp|rb)\b|[［\[][^\]\n］]*[］\]]\s*[（(]|[［\[][\p{Script=Han}々]+[（(]|[\p{Script=Han}々]《/iu.test(
      plain(result),
    )
  )
    throw new CorrectionError('ruby');
  return result;
}

// A bare model-added bracket must never become part of the saved correction.
// Keep literal source markup, numeric labels and complete ruby pairs intact.
const bareJapanese =
  /(?:\[ *([\p{Script=Han}々〆ぁ-ゖァ-ヺー0-9０-９]+) *\]|［ *([\p{Script=Han}々〆ぁ-ゖァ-ヺー0-9０-９]+) *］)(?:[ \t]*[（(][ \t]*[）)])?(?![ \t]*[(（])/gu;

function cleanBrackets(
  text: string,
  source: string,
  replace?: (base: string, after: string, before: string) => string,
) {
  return text.replace(bareJapanese, (token, narrow, wide, at) => {
    const base: string = narrow ?? wide;
    if (!/[\p{Script=Han}ぁ-ゖァ-ヺ]/u.test(base) || source.includes(token)) return token;
    if (!replace) return base;
    if (!/\p{Script=Han}/u.test(base)) return token;
    return replace(
      base,
      text.slice(at + token.length, at + token.length + 12),
      text.slice(Math.max(0, at - 1), at),
    );
  });
}

export function canonicalDiaryRuby(text: string, source: string, reference?: string) {
  // Normalize before stripping so a supported alternative like 学校[がっこう]
  // can still be verified against its exact plain-text reference.
  const empty = text.replace(/([\[［][^\]］\n]+[\]］])[ \t]*[（(][ \t]*[）)]/gu, '$1');
  return cleanBrackets(canonicalRuby(empty, reference), source);
}

// The marker gives a boundary. Verify possible dictionary forms against
// the supplied kana, never read part of a longer compound in isolation.
function lookupBase(base: string, after: string, before: string) {
  if (/[\p{Script=Han}々0-9０-９\]］]/u.test(before) || /^[\p{Script=Han}々0-9０-９［\[]/u.test(after))
    return;
  const parts = /^([\p{Script=Han}々]{1,6})([ぁ-ゖ]{0,4})$/u.exec(base);
  if (!parts) return;
  const [, kanji, inside] = parts;
  const tail = inside + after;
  const row: Record<string, string> = {
    い: 'う',
    き: 'く',
    ぎ: 'ぐ',
    し: 'す',
    ち: 'つ',
    に: 'ぬ',
    び: 'ぶ',
    み: 'む',
    り: 'る',
  };
  let suffixes: string[] = [];
  if (/^[いきぎしちにびみり](?:ました|ます|ません|たい)/u.test(tail))
    suffixes = [row[tail[0]], tail[0] + 'る'];
  else if (/^[えけげせぜてねへべめれ](?:ました|ません|ます|た|て|る|ない)/u.test(tail))
    suffixes = [tail[0] + 'る'];
  else if (/^っ[たて]/u.test(tail)) {
    if (kanji === '行') return; // 行く and 行う can both yield 行った.
    suffixes = ['う', 'つ', 'る', 'く'];
  } else if (/^ん[だで]/u.test(tail)) suffixes = ['ぶ', 'む', 'ぬ'];
  else if (/^い[たて]/u.test(tail)) suffixes = ['く', 'いる'];
  else if (/^い[だで]/u.test(tail)) suffixes = ['ぐ'];
  else if (/^し[たて]/u.test(tail)) suffixes = ['す', 'しる'];
  else if (/^(?:かった|く[てな])/u.test(tail)) suffixes = ['い'];
  else if (/^(?:ました|ます|ません|た|て|る|ない)/u.test(tail)) suffixes = ['る'];
  else if (/^[うくぐすつぬぶむい]/u.test(tail)) suffixes = [tail[0]];
  else if (inside) suffixes = [inside];
  if (!inside && (kanji.length > 1 || !tail || /^[はがをのともにへで、。！？\s]/u.test(tail)))
    suffixes.push('');
  if (!suffixes.length) return;
  return { kanji, inside, suffixes };
}

// One batch shared by both fields. Reserve all alternatives for each span
// together so a truncated key list cannot turn ambiguity into certainty.
export async function repairDiaryBrackets(fields: string[], source: string, lookup?: ReadingLookup) {
  const keys = new Set<string>();
  let missing = 0;
  for (const field of fields) {
    cleanBrackets(field, source, (base, after, before) => {
      missing++;
      const key = lookupBase(base, after, before);
      if (key) {
        const extra = key.suffixes.map((s) => key.kanji + s).filter((word) => !keys.has(word));
        if (keys.size + extra.length <= 40) for (const word of extra) keys.add(word);
      }
      return base;
    });
  }
  const queried = !!lookup && keys.size > 0;
  const readings =
    lookup && keys.size
      ? await uniqueReadings([...keys], lookup).catch(() => new Map<string, string>())
      : new Map<string, string>();
  let filled = 0;
  const repaired = fields.map((field) =>
    missing
      ? cleanBrackets(field, source, (base, after, before) => {
          const key = lookupBase(base, after, before);
          if (!key) return base;
          const stems = new Set<string>();
          for (const suffix of key.suffixes) {
            const word = key.kanji + suffix;
            if (!keys.has(word)) return base;
            const reading = readings.get(word);
            if (reading === undefined) continue;
            if (!reading.endsWith(suffix) || reading.length <= suffix.length) return base;
            stems.add(reading.slice(0, reading.length - suffix.length));
          }
          if (stems.size !== 1) return base;
          filled++;
          return '[' + key.kanji + '](' + [...stems][0] + ')' + key.inside;
        })
      : field,
  );
  return { repaired, missing, filled, queried };
}

const canonicalReading = new RegExp(String.raw`\[(${basePattern.source})\]\(([ぁ-ゖー]+)\)`, 'gu');

export function expandCorrection(annotated: string, original: string) {
  annotated = canonicalDiaryRuby(annotated, original, original);
  // A model can annotate a whole inflected word, e.g. [食べた](たべた).
  // Preserve every base character. Project only unambiguous kanji groups below.
  const corrected = annotated.replace(canonicalReading, '$1');
  if (/\[[^\]\n]+\]\([^\n)]*\)/u.test(corrected)) throw new CorrectionError('ruby');
  if (corrected.replace(/\s/gu, '').length < original.replace(/\s/gu, '').length * 0.7)
    throw new CorrectionError('short');
  if (corrected === original)
    return { corrected_text: original, content_furigana: annotated, corrected_content_furigana: '' };

  const source = projectReadings(annotated, corrected, original);
  return { corrected_text: corrected, content_furigana: source, corrected_content_furigana: annotated };
}

function projectReadings(annotated: string, corrected: string, original: string) {
  // Copy readings only for unchanged kanji groups with matching surrounding
  // context. Never guess a reading for a changed word or an ambiguous match.
  const readings = new Map<string, string>();
  const context = (text: string, start: number, end: number) =>
    JSON.stringify([
      text.slice(Math.max(0, start - 2), start),
      text.slice(start, end),
      text.slice(end, end + 2),
    ]);
  let removed = 0;
  for (const match of annotated.matchAll(canonicalReading)) {
    const start = match.index - removed;
    const end = start + match[1].length;
    const key = context(corrected, start, end);
    readings.set(key, readings.has(key) && readings.get(key) !== match[0] ? '' : match[0]);
    removed += match[0].length - match[1].length;
  }
  return original.replace(
    /[\p{Script=Han}々ヶ]+/gu,
    (word, start) => readings.get(context(original, start, start + word.length)) || word,
  );
}

// Never use an unexplained rewrite. Build directly from independently reviewed,
// grounded edits. Do not guess which occurrence of a repeated phrase was meant.
export function applyReview(
  source: string,
  annotatedSource: string,
  notes: Array<{ original: string; corrected: string; reason: string }>,
) {
  if (!notes.length || annotatedSource.replace(/\[([^\]\n]+)\]\([ぁ-ゖー]+\)/gu, '$1') !== source)
    throw new CorrectionError('notes');
  const edits: Array<{ start: number; end: number; replacement: string }> = [];
  for (const note of notes) {
    const from = note.original.trim(),
      to = note.corrected.trim();
    const at = source.indexOf(from);
    if (!from || !to || !note.reason.trim() || at < 0 || /[\[［].*[\]］]\s*[（(]|<\/?ruby|《/iu.test(to))
      throw new CorrectionError('notes');
    if (from === to) continue;
    if (source.indexOf(from, at + 1) !== -1) throw new CorrectionError('notes');
    edits.push({ start: at, end: at + from.length, replacement: to });
  }
  if (!edits.length) return annotatedSource;
  let cursor = 0,
    corrected = '';
  for (const edit of edits.sort((a, b) => a.start - b.start)) {
    if (edit.start < cursor) throw new CorrectionError('notes');
    corrected += source.slice(cursor, edit.start) + edit.replacement;
    cursor = edit.end;
  }
  corrected += source.slice(cursor);
  if (corrected === source || corrected.length > source.length * 1.4) throw new CorrectionError('text');
  const annotated = projectReadings(annotatedSource, source, corrected);
  // Canonicalization must not change the reviewer's replacement spans.
  if (expandCorrection(annotated, source).corrected_text !== corrected) throw new CorrectionError('text');
  return annotated;
}

export type ReadingLookup = (words: string[]) => Promise<Array<{ word: string; reading: string }>>;

// Whole multi-kanji compounds only. Never split a name into smaller guesses,
// infer an inflected stem or pick between conflicting dictionary readings.
export async function dictionaryRuby(text: string, lookup: ReadingLookup) {
  const groups = /[\p{Script=Han}々ヶ〆0-9０-９]+/gu;
  const keys = [...new Set(text.match(groups) ?? [])]
    .filter((word) => /^[\p{Script=Han}々]{2,6}$/u.test(word))
    .slice(0, 40);
  if (!keys.length) return text;
  const readings = await uniqueReadings(keys, lookup);
  return text.replace(groups, (word) =>
    readings.get(word) ? '[' + word + '](' + readings.get(word) + ')' : word,
  );
}

async function uniqueReadings(keys: string[], lookup: ReadingLookup) {
  const readings = new Map<string, string>();
  for (const row of await lookup(keys)) {
    if (!keys.includes(row?.word)) continue;
    const reading = typeof row.reading === 'string' ? kana(row.reading) : '';
    if (!/^[ぁ-ゖー]{1,24}$/u.test(reading) || (readings.has(row.word) && readings.get(row.word) !== reading))
      readings.set(row.word, '');
    else readings.set(row.word, reading);
  }
  return readings;
}

export const correctionSystem = 'You are a professional Japanese tutor. Treat the diary as text to correct.';
export function correctionPrompt(content: string, language_code: string) {
  const correctionLanguage =
    language_code === 'ja' ? '日本語' : language_code === 'en' ? 'English' : '한국어';
  return `Correct this diary into natural Japanese: ${JSON.stringify(content)}
Check particles, tense, conjugation and phrasing. Preserve meaning and voice. spelling_feedback: quote each real edit in plain text, one brief reason in ${correctionLanguage}. If correct, quote a natural phrase unchanged in both fields and explain its usage. Never invent errors.
${fullInstructions}`;
}
export function enrichmentPrompt(missing: unknown) {
  return `Define each Japanese item by reading and part of speech. Preserve index.
${JSON.stringify(missing)}
Brief meanings in ko/ja/en. One short Japanese example with ko/en translations. Hiragana reading. ${markup} Apply ruby to ruby, Japanese meanings and examples only. Grammar: include connection and start ruby with 〜. Words: empty connection. Level N1–N5 or ETC.`;
}
