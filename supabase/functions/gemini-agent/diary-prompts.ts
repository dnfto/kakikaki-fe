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

const lookupInstructions = `Recommend 5 distinct, useful expressions from this diary, including both vocabulary and grammar when available. Among relevant expressions prioritize JLPT N2 > N3 > N1 > N4 > N5. Do not rewrite text for recommendations. Use dictionary forms, hiragana readings and 〜 prefix plus pos "etc" for grammar. Never invent entries to fill a gap.`;
const markup =
  'Ruby: [漢字](かんじ) only, every kanji word once per occurrence. Keep kana outside: [食](た)べた, 運動する. Never output [漢字] without a reading. If unsure, leave the word unbracketed. Preserve paragraphs.';
// Keep this before fullInstructions so edit-only reviews retain it too.
const naturalDiary = `Also check how a native Japanese speaker would write this diary. Include grammatically valid but awkward phrasing in spelling_feedback: literal translations, unusual word combinations or stiff wording in context. Make the smallest idiomatic edit. Explain the usage difference without calling it a grammar error.
Preserve meaning, tone and politeness. Leave natural phrasing alone even if another wording is possible. Return spelling_feedback: [] only when no edits are needed.\n`;
const fullInstructions = `${markup}
content_furigana: exact input with ruby. corrected_content_furigana: full correction with ruby, or "" only if unchanged.
${lookupInstructions}`;

export const singleCopySchema = {
  type: 'object',
  properties: {
    spelling_feedback: correctionSchema.properties.spelling_feedback,
    corrected_content_furigana: stringField,
    recommendations: correctionSchema.properties.recommendations,
  },
  required: ['spelling_feedback', 'corrected_content_furigana', 'recommendations'],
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

export const auditSchema = {
  type: 'object',
  properties: { spelling_feedback: correctionSchema.properties.spelling_feedback },
  required: ['spelling_feedback'],
};

// The locale comes from the trusted app prompt, never the diary text.
export function reasonInstruction(language: string) {
  if (language === '한국어')
    return 'Write every reason in Korean (한국어). original과 corrected는 일본어로 쓰고, reason에는 왜 이렇게 고치는지 한글 문장으로 설명하세요. 일본어 예시만 적지 마세요.';
  if (language === '日本語')
    return 'original と corrected は日本語のまま、reason には変更の理由を自然な日本語の文で説明してください。';
  return 'Write each reason as an English sentence explaining the change. Keep original and corrected in Japanese.';
}

export function reviewPrompt(prompt: string, audit = false) {
  return (
    prompt.slice(0, -fullInstructions.length) +
    (audit ? 'Return only spelling_feedback. ' : 'Return only spelling_feedback and recommendations. ') +
    'Do not copy the diary. Keep the author’s voice. ' +
    'Copy each original verbatim, without ruby or ellipses. Extend repeated quotes with context on both sides of the edit until unique. Never overlap edits. ' +
    'Put its replacement in corrected. Keep both nonempty. Use the requested explanation language for every reason. ' +
    (audit ? 'Omit unchanged quotes. If no correction is needed, return an empty list.' : lookupInstructions)
  );
}

// Short entries still need original readings for words removed by the correction.
export const annotatedSchema = {
  type: 'object',
  properties: {
    content_furigana: stringField,
    corrected_content_furigana: stringField,
    spelling_feedback: correctionSchema.properties.spelling_feedback,
    recommendations: correctionSchema.properties.recommendations,
  },
  required: ['content_furigana', 'corrected_content_furigana', 'spelling_feedback', 'recommendations'],
};

export function usesAnnotatedPrompt(prompt: string) {
  return prompt.endsWith(fullInstructions);
}

// Only the production prompt opts in. Historical benchmark variants keep their own contract.
export function singleCopyPrompt(prompt: string, original: string, fallbackLanguage?: string) {
  if (Array.from(original).length <= 500 || !usesAnnotatedPrompt(prompt)) return;
  // Keep the earlier full-copy instructions for the small fallback. The
  // detailed checklist reduced its coverage in the pinned comparison.
  const instructions = fallbackLanguage
    ? `Correct this diary into natural Japanese: ${JSON.stringify(original)}
Review every paragraph sentence by sentence through the last line. Check particles, tense, conjugation, agreement, collocations and unnatural Japanese. Preserve meaning, register and valid colloquial forms.
Write spelling_feedback first. Report ALL errors and awkward expressions in order, one item per independent issue, even within one sentence. Never stop after a few examples. Quote short, unique, non-overlapping before/after spans without ruby. Explain each change briefly and specifically in ${fallbackLanguage}.
${naturalDiary}Include context for insertions/deletions. Neither quote may be blank. Apply every listed correction to the full text before adding ruby.\n`
    : prompt.slice(0, -fullInstructions.length) +
      'Include context for insertions/deletions. Neither quote may be blank. After the last edit, apply exactly the listed changes to the original. Copy every other character and line break unchanged before adding ruby.\n';
  return (
    instructions +
    lookupInstructions +
    '\n' +
    markup +
    ' corrected_content_furigana: complete corrected diary with ruby, even if unchanged. No omissions.'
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

export type ReviewNote = { original: string; corrected: string; reason: string };
type Rejection =
  'source' | 'missing' | 'ambiguous' | 'blank' | 'markup' | 'boundary' | 'register' | 'duplicate' | 'overlap';
export type ReviewRejections = Partial<Record<Rejection, number>>;

// Validate against the immutable original. Only counts leave the review path.
export function applyReview(
  source: string,
  annotatedSource: string,
  notes: ReviewNote[],
  rejected: ReviewRejections,
) {
  const reject = (kind: Rejection, count = 1) => {
    rejected[kind] = (rejected[kind] ?? 0) + count;
  };
  if (annotatedSource.replace(canonicalReading, '$1') !== source) {
    reject('source');
    throw new CorrectionError('notes');
  }
  const proposedChange = notes.some((note) => note.original.trim() !== note.corrected.trim());
  const usage: ReviewNote[] = [];
  const edits: Array<{ start: number; end: number; note: ReviewNote }> = [];
  const seen = new Set<string>();
  // Don't let a stray opening bracket swallow the next reading. Keep
  // sentence and paragraph boundaries intact in quoted context.
  const boundaries = (text: string) => text.replace(/[^。！？!?\r\n\[\]［］]/gu, '');
  for (const note of notes) {
    let clean: ReviewNote;
    try {
      clean = {
        original: canonicalDiaryRuby(note.original, source).trim(),
        corrected: canonicalDiaryRuby(note.corrected, source).trim(),
        reason: canonicalDiaryRuby(note.reason, source).trim(),
      };
    } catch (error) {
      if (!(error instanceof CorrectionError)) throw error;
      reject('markup');
      continue;
    }
    const { original: from, corrected: to } = clean;
    const start = source.indexOf(from);
    const changed = from !== to;
    const key = JSON.stringify([from, to]);
    if (!from || !to || !clean.reason) reject('blank');
    else if (
      /[\[［].*[\]］]\s*[（(]|<\/?ruby|《/iu.test(to) ||
      (!changed && note.original.trim() !== note.corrected.trim())
    )
      reject('markup');
    else if (start < 0) reject('missing');
    else if (boundaries(from) !== boundaries(to)) reject('boundary');
    else if (changed && source.indexOf(from, start + 1) !== -1) reject('ambiguous');
    else if (seen.has(key)) reject('duplicate');
    else {
      seen.add(key);
      if (changed) edits.push({ start, end: start + from.length, note: clean });
      else usage.push(clean);
    }
  }
  // Drop the whole conflicting group, even for nested and chained overlaps.
  // Do not let model order decide which competing rewrite wins.
  edits.sort((a, b) => a.start - b.start);
  const accepted: ReviewNote[] = [];
  let cursor = 0,
    corrected = '';
  for (let i = 0; i < edits.length;) {
    const first = i;
    const edit = edits[i++];
    let end = edit.end;
    while (i < edits.length && edits[i].start < end) end = Math.max(end, edits[i++].end);
    if (i - first > 1) {
      reject('overlap', i - first);
      continue;
    }
    // Resolve conflicts before checking style. Never choose a winner among
    // overlapping edits. Embedded clauses can legitimately use the plain past.
    const { original: from, corrected: to } = edit.note;
    if (
      /(?:でした|ました|です|ます|ません)[。！？!?]?$/u.test(from) &&
      /(?:た|だ)[。！？!?]?$/u.test(to) &&
      !/(?:でした|ました)[。！？!?]?$/u.test(to) &&
      (/[。！？!?]$/u.test(from) || /^(?:[。！？!?\n]|$)/u.test(source.slice(edit.end)))
    ) {
      reject('register');
      continue;
    }
    accepted.push(edit.note);
    corrected += source.slice(cursor, edit.start) + edit.note.corrected;
    cursor = edit.end;
  }
  if (!accepted.length) {
    if (proposedChange || !usage.length) throw new CorrectionError('notes');
    return { annotated: annotatedSource, notes: usage };
  }
  corrected += source.slice(cursor);
  if (corrected === source || corrected.length > source.length * 1.4) throw new CorrectionError('text');
  const annotated = projectReadings(annotatedSource, source, corrected);
  // Canonicalization must not change the reviewer's replacement spans.
  if (expandCorrection(annotated, source).corrected_text !== corrected) throw new CorrectionError('text');
  return { annotated, notes: accepted };
}

// A model can reuse an い-adjective explanation for a でした correction.
// Explain only the verified suffix change, without guessing a word class.
export function checkEndingReason(note: ReviewNote, language: string) {
  const ending = /かったです(?=[。！？!?]?$)/u;
  if (
    !ending.test(note.original) ||
    note.original.replace(ending, 'でした') !== note.corrected ||
    !note.reason.includes('かったです') ||
    note.reason.includes('でした')
  )
    return note;
  const reason =
    language === '한국어'
      ? '여기서는 어간에 「でした」를 붙여 정중한 과거형을 만들어요. 「かったです」는 い형용사의 과거형에 쓰여요.'
      : language === '日本語'
        ? 'ここでは「でした」を付けて丁寧な過去形にします。「かったです」はイ形容詞の過去形に使います。'
        : 'Use でした here for the polite past. The ending かったです is used with い-adjectives.';
  return { ...note, reason };
}

// When the edit list can be replayed exactly, keep the author's original
// between edits. The annotated copy supplies readings, never extra rewrites.
export function reconcileDiaryCopy(source: string, copy: string, annotated: string, notes: ReviewNote[]) {
  const rejected: ReviewRejections = {};
  try {
    const replay = applyReview(source, source, notes, rejected);
    if (rejected.ambiguous) throw new CorrectionError('notes');
    const text = replay.annotated;
    if (text === copy) return { text, marked: annotated, notes: replay.notes };
    // Confirm that the proposed replacements occur in order in the model's
    // copy. Do not guess which occurrence of a repeated quote was intended.
    let next = 0;
    for (const { corrected } of replay.notes) {
      const index = copy.indexOf(corrected, next);
      if (index < 0) throw new CorrectionError('text');
      next = index + corrected.length;
    }
    const marked = projectReadings(annotated, copy, text);
    if (marked === text && /\p{Script=Han}/u.test(text)) throw new CorrectionError('missing_ruby');
    if (expandCorrection(marked, source).corrected_text !== text) throw new CorrectionError('text');
    return { text, marked, notes: replay.notes };
  } catch (error) {
    // Ambiguous quotes cannot prove a rewrite. Preserve the previous
    // full-copy behavior when the only evidence is a repeated phrase.
    if (!(error instanceof CorrectionError) || !rejected.ambiguous || Object.keys(rejected).length !== 1)
      throw error;
  }
}

type DiaryResult = {
  corrected_text: string;
  content_furigana: string;
  corrected_content_furigana: string;
  spelling_feedback: ReviewNote[];
};

// Both passes read the original. Only the first pass supplies the saved
// readings and recommendations. The second may add independent fixes.
export function mergeReviewedEdits(source: string, first: DiaryResult, review: DiaryResult) {
  const edited = (n: ReviewNote) => n.original !== n.corrected;
  const existing = first.spelling_feedback.filter(edited);
  const ranges = existing.map(({ original }) => {
    const start = source.indexOf(original);
    return { start, end: start + original.length, repeated: source.indexOf(original, start + 1) >= 0 };
  });
  if (ranges.some((r) => r.start < 0 || r.repeated)) return;
  const extras = review.spelling_feedback.filter((n) => {
    if (!edited(n)) return false;
    const start = source.indexOf(n.original);
    if (start < 0 || source.indexOf(n.original, start + 1) >= 0) return false;
    return !ranges.some((r) => r.start < start + n.original.length && start < r.end);
  });
  if (!extras.length) return;
  try {
    const current = first.corrected_text;
    const marked = first.corrected_content_furigana || first.content_furigana;
    const applied = applyReview(current, marked, extras, {});
    const corrected = applied.annotated.replace(canonicalReading, '$1');
    if (
      corrected === source ||
      (/\p{Script=Han}/u.test(corrected) && !applied.annotated.match(canonicalReading))
    )
      return;
    // Replaying all retained edits on the original must give the same text.
    // In particular do not move a quote to a new occurrence in the first copy.
    const notes = [...existing, ...applied.notes];
    const replay = applyReview(source, source, notes, {});
    if (replay.notes.length !== notes.length || replay.annotated !== corrected) return;
    return {
      ...first,
      corrected_text: corrected,
      corrected_content_furigana: applied.annotated,
      spelling_feedback: replay.notes,
    };
  } catch (error) {
    if (!(error instanceof CorrectionError)) throw error;
  }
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
  if (Array.from(content).length <= 500)
    return `Correct this diary into natural Japanese: ${JSON.stringify(content)}
Check each sentence for spelling, particles, tense and conjugation. In spelling_feedback quote each edit separately in plain text with a brief, specific reason in ${correctionLanguage}.
${naturalDiary}${fullInstructions}`;
  return `Correct this diary into natural Japanese: ${JSON.stringify(content)}
Review every paragraph in order, one sentence at a time through the final sentence. Check particles, tense, conjugation, vocabulary, collocations and unnatural phrasing. For each clause, check the predicate against its subject and particles, including counters, repeated or missing particles and required negatives. Check verb stems and endings, both adjective classes, and whether the word fits its context.
Preserve meaning, facts, tone, politeness and natural colloquial forms. Leave already natural wording alone. Never invent edits to reach a count.
Write spelling_feedback first. Report ALL errors and awkward expressions in source order, one per independent issue. Continue through the last line even after finding several errors. There is no feedback quota. Quote short, unique, non-overlapping original spans verbatim and their minimal corrections without ruby. Explain the specific rule or usage behind each change briefly in ${correctionLanguage}.
${naturalDiary}${fullInstructions}`;
}
export function enrichmentPrompt(missing: unknown) {
  return `Define each Japanese item by reading and part of speech. Preserve index.
${JSON.stringify(missing)}
Brief meanings in ko/ja/en. One short Japanese example with ko/en translations. Hiragana reading. ${markup} Apply ruby to ruby, Japanese meanings and examples only. Grammar: include connection and start ruby with 〜. Words: empty connection. Level N1–N5 or ETC.`;
}
