// Server-side only. The caller chooses a task, never a model or API URL.
import {
  CorrectionError,
  canonicalDiaryRuby,
  canonicalRuby,
  correctionSchema,
  annotatedSchema,
  usesAnnotatedPrompt,
  singleCopyPrompt,
  singleCopySchema,
  applyReview,
  reconcileDiaryCopy,
  checkEndingReason,
  type ReviewNote,
  mergeReviewedEdits,
  auditSchema,
  type ReviewRejections,
  reasonInstruction,
  reviewPrompt,
  correctionPrompt,
  dictionaryRuby,
  repairDiaryBrackets,
  type ReadingLookup,
  reviewSchema,
  expandCorrection,
} from './diary-prompts.ts';
import { extractRecommendationKeys } from './diary-recommendations.ts';
import {
  adapters,
  normalize,
  type AiTask,
  type Environment,
  type Model,
  type Provider,
} from './providers.ts';
export type { AiTask } from './providers.ts';
type Schema = {
  type: string;
  properties?: Record<string, Schema>;
  items?: Schema;
  required?: string[];
  enum?: string[];
};
export type RouteTrace = {
  requestId: string;
  serverStartedAt: number;
  captureTickets?: boolean;
  routeError?: 'health_unavailable' | 'reservation_error';
  discoveryMs: number;
  quotaMs: number;
  accountingMs: number;
  skipped: Array<{ task: AiTask; provider: Provider; reason: string }>;
  attempts: Array<{
    ticket?: string;
    httpStatus: number | null;
    accountingPending?: boolean;
    task: AiTask;
    provider: Provider;
    model: string;
    reportedModel: string | null;
    failureKind: string | null;
    validation?: ValidationStats;
    status: number;
    hardLimitMs: number;
    handoffMs: number | null;
    headersMs: number | null;
    bodyMs: number | null;
    providerMs: number;
    parseMs: number;
    promptMs: number | null;
    completionMs: number | null;
    input: number | null;
    output: number | null;
    cost: number | null;
  }>;
};
export function newTrace(requestId: string, serverStartedAt = Date.now()): RouteTrace {
  return {
    requestId,
    serverStartedAt,
    discoveryMs: 0,
    quotaMs: 0,
    accountingMs: 0,
    skipped: [],
    attempts: [],
  };
}
type Generate = (
  prompt: string,
  schema?: Schema,
  system?: string,
  scope?: string,
  original?: string,
  trace?: RouteTrace,
  budgetMs?: number,
) => Promise<string>;

export function strictSchema(schema: Schema): Record<string, unknown> {
  const result: Record<string, unknown> = { type: schema.type.toLowerCase() };
  if (schema.enum) result.enum = schema.enum;
  if (schema.items) result.items = strictSchema(schema.items);
  if (schema.properties) {
    result.properties = Object.fromEntries(
      Object.entries(schema.properties).map(([k, v]) => [k, strictSchema(v)]),
    );
    result.required = Object.keys(schema.properties);
    result.additionalProperties = false;
  }
  return result;
}

const api = 'https://openrouter.ai/api/v1';
type Health = { model: string; streak: number; last_status?: number; last_used: string; retry_at: string };
export type HealthStore = {
  load(): Promise<Health[]>;
  recent(): Promise<
    {
      provider: Provider;
      model: string;
      task: AiTask;
      attempts: number;
      success_rate: number;
      latency_ms: number;
    }[]
  >;
  reserve(
    provider: Provider,
    model: string,
    task: AiTask,
    tokens: number,
    reason: string | null,
  ): Promise<string | null>;
  release?(id: string): Promise<void>;
  groqWindow?(models: string[]): Promise<Array<{ model: string; wait_ms: number }>>;
  finish(id: string, result: Record<string, unknown>): Promise<void>;
};

function zero(pricing: Record<string, unknown> | undefined) {
  const free = (x: unknown) => x === 0 || (typeof x === 'string' && /^0(?:\.0+)?$/.test(x));
  return pricing && free(pricing.prompt) && free(pricing.completion) && Object.values(pricing).every(free);
}

async function discover(fetcher: typeof fetch): Promise<Model[]> {
  const [catalog, endpoints] = await Promise.all(
    ['models', 'endpoints/zdr'].map(async (path) => {
      const r = await fetcher(api + '/' + path, { signal: AbortSignal.timeout(5000), redirect: 'error' });
      if (!r.ok) throw new Error('Free catalog unavailable');
      const { data } = await r.json();
      if (!Array.isArray(data)) throw new Error('Invalid model catalog');
      return data;
    }),
  );
  const ids = new Set(
    catalog
      .filter(
        (m) =>
          /^[\w.-]+\/[\w.-]+:free$/.test(m?.id) &&
          zero(m.pricing) &&
          m.architecture?.input_modalities?.includes('text') &&
          m.architecture?.output_modalities?.includes('text'),
      )
      .map((m) => m.id),
  );
  const pool = new Map<string, Model>();
  for (const e of endpoints) {
    if (
      !ids.has(e?.model_id) ||
      // The public ZDR list also contains opt-in Safety Retention endpoints.
      // Base provider slugs can match every variant of the same backend.
      e.safety_retention !== false ||
      typeof e.tag !== 'string' ||
      !/^[a-z0-9_-]+(?:\/[a-z0-9_.-]+)*$/i.test(e.tag) ||
      endpoints.some(
        (other) =>
          other?.model_id === e.model_id &&
          (other.tag === e.tag || (!e.tag.includes('/') && other.tag?.startsWith?.(e.tag + '/'))) &&
          other.safety_retention !== false,
      ) ||
      !zero(e.pricing) ||
      !Array.isArray(e.supported_parameters) ||
      !e.supported_parameters.includes('max_tokens')
    )
      continue;
    const model = {
      id: e.model_id,
      endpointTag: e.tag,
      parameters: e.supported_parameters,
      limit: e.max_completion_tokens ?? e.context_length,
      context: e.context_length,
      degraded: e.status < 0 || e.uptime_last_5m === 0,
    };
    if (!pool.has(model.id) || pool.get(model.id)?.degraded) pool.set(model.id, model);
  }
  return [...pool.values()];
}

function valid(value: unknown, schema: Schema): boolean {
  switch (schema.type.toLowerCase()) {
    case 'string':
      return typeof value === 'string' && (!schema.enum || schema.enum.includes(value));
    case 'integer':
      return Number.isSafeInteger(value);
    case 'array':
      return Array.isArray(value) && !!schema.items && value.every((v) => valid(v, schema.items!));
    case 'object':
      return (
        !!value &&
        typeof value === 'object' &&
        !Array.isArray(value) &&
        Object.entries(schema.properties ?? {}).every(([key, field]) =>
          valid((value as Record<string, unknown>)[key], field),
        )
      );
    default:
      return false;
  }
}

function project(value: any, schema: Schema): unknown {
  if (schema.items) return value.map((item: unknown) => project(item, schema.items!));
  if (!schema.properties) return value;
  return Object.fromEntries(
    Object.entries(schema.properties).map(([key, field]) => [key, project(value[key], field)]),
  );
}

function stripReadings(text: string) {
  return text.replace(/\[([^\]\n]+)\]\([ぁ-ゖー]+\)/gu, '$1');
}

// Only aggregate counts and constant labels may cross the logging boundary.
type ValidationStats = {
  received?: number;
  structured?: number;
  contextualized?: number;
  retained?: number;
  usageNotes?: number;
  audit?: boolean;
  addedEdits?: number;
  restoredChars?: number;
  rebuiltCopy?: boolean;
  changed?: boolean;
  review?: boolean;
  reviewRejected?: ReviewRejections;
  thinReview?: boolean;
  reusedReadings?: boolean;
  localeRejected?: number;
  dictionaryMs?: number;
  dictionaryRuby?: boolean;
  bareKanji?: number;
  filledKanji?: number;
  noteFailure?: 'missing' | 'malformed' | 'empty' | 'blank' | 'no_edit';
};

// Insertion/deletion notes can have one empty side. Anchor the model's
// explanation only if this exact edit accounts for the entire difference.
function contextualize(from: string, to: string, source: string, corrected: string) {
  if (!!from === !!to || source === corrected) return;
  const longer = from ? source : corrected;
  const shorter = from ? corrected : source;
  const delta = from || to;
  if (longer.length - shorter.length !== delta.length) return;
  const at = longer.indexOf(delta);
  if (
    at < 0 ||
    longer.indexOf(delta, at + 1) >= 0 ||
    longer.slice(0, at) + longer.slice(at + delta.length) !== shorter
  )
    return;
  const left = Array.from(longer.slice(0, at)).slice(-6).join('');
  const right = Array.from(longer.slice(at + delta.length))
    .slice(0, 6)
    .join('');
  if (!(left + right).trim()) return;
  return { original: (left + from + right).trim(), corrected: (left + to + right).trim() };
}

// Scoped to one run. Never include this object in logs, attempts or health.
type Recovery = {
  annotatedSource?: string;
  language?: ReturnType<typeof reviewLanguage>;
  lookup?: ReadingLookup;
};

const hasReading = (value: string) => /\[[^\]\n]*\p{Script=Han}[^\]\n]*\]\([ぁ-ゖァ-ヺー]+\)/u.test(value);

// A rejected generation cannot contribute any text. Establish verified
// readings independently so the next model can concentrate on edits.
async function prepareReview(original: string, recovery: Recovery, stats: ValidationStats) {
  if (recovery.annotatedSource || !recovery.lookup || !recovery.language) return;
  const lookup = recovery.lookup;
  recovery.lookup = undefined;
  const start = performance.now();
  const source = await dictionaryRuby(original, lookup).catch(() => null);
  stats.dictionaryMs = performance.now() - start;
  stats.dictionaryRuby = !!source && hasReading(source) && stripReadings(source) === original;
  if (source && stats.dictionaryRuby) recovery.annotatedSource = source;
}

// Match the trusted production prompt, never text inside the diary.
function reviewLanguage(prompt: string, source: string) {
  if (prompt === correctionPrompt(source, 'ko')) return { name: '한국어', script: /[가-힣]/u };
  if (prompt === correctionPrompt(source, 'ja')) return { name: '日本語', script: /[ぁ-ゖァ-ヺ]/u };
  if (prompt === correctionPrompt(source, 'en')) return { name: 'English', script: /[a-z]{2,}/iu };
}

async function decode(
  content: unknown,
  schema?: Schema,
  original?: string,
  wireSchema = schema,
  stats: ValidationStats = {},
  recovery?: Recovery,
): Promise<string> {
  const raw =
    Array.isArray(content) && content.every((p) => p?.type === 'text')
      ? content.map((p) => p.text).join('')
      : content;
  if (!schema) {
    if (typeof raw !== 'string' || !raw.trim()) throw new Error('Empty chat');
    return raw.trim();
  }
  let data =
    typeof raw === 'string'
      ? JSON.parse(
          raw
            .trim()
            .replace(/^```(?:json)?\s*/i, '')
            .replace(/\s*```$/, ''),
        )
      : raw;
  if (schema.type.toLowerCase() === 'array' && !Array.isArray(data)) data = data?.items;
  let lostAllEdits = false;
  // Recommendation keys are optional. Recover valid keys before validating the
  // correction so a missing dictionary suggestion cannot invalidate the diary.
  if (schema === correctionSchema && data && typeof data === 'object' && !Array.isArray(data))
    data = { ...data, recommendations: extractRecommendationKeys(data.recommendations) };
  if (schema === correctionSchema && data && typeof data === 'object' && !Array.isArray(data)) {
    const rawNotes = data.spelling_feedback;
    if (!Array.isArray(rawNotes)) {
      stats.noteFailure = rawNotes == null ? 'missing' : 'malformed';
      throw new CorrectionError('notes');
    }
    stats.received = rawNotes.length;
    const items = rawNotes.filter((n: unknown) =>
      valid(n, correctionSchema.properties.spelling_feedback.items),
    );
    stats.structured = items.length;
    const usage = items.filter(
      (n: Record<string, string>) => n.original.trim() === n.corrected.trim(),
    ).length;
    if (usage) stats.usageNotes = usage;
    // Even an edit missing its explanation is evidence against an
    // unchanged review. Never save usage notes alone in its place.
    const changedPair = (n: Record<string, unknown> | null) =>
      typeof n?.original === 'string' && typeof n.corrected === 'string' && n.original !== n.corrected;
    lostAllEdits = items.length < rawNotes.length && rawNotes.some(changedPair) && !items.some(changedPair);
    if (rawNotes.length && !items.length) {
      stats.noteFailure = 'malformed';
      throw new CorrectionError('notes');
    }
    data.spelling_feedback = items;
  }
  const singleCopy = wireSchema === singleCopySchema;
  if (original && (singleCopy || wireSchema === annotatedSchema) && data) {
    const fields = (
      singleCopy ? ['corrected_content_furigana'] : ['content_furigana', 'corrected_content_furigana']
    ).filter((field) => typeof data[field] === 'string');
    const start = performance.now();
    const repair = await repairDiaryBrackets(
      fields.map((field) => data[field]),
      original,
      recovery?.lookup,
    );
    if (repair.missing) {
      stats.bareKanji = repair.missing;
      stats.filledKanji = repair.filled;
      if (recovery && repair.queried) {
        stats.dictionaryMs = performance.now() - start;
        recovery.lookup = undefined;
      }
      fields.forEach((field, i) => {
        data[field] = repair.repaired[i];
      });
    }
  }
  if (wireSchema === annotatedSchema) {
    if (!original || !valid(data, annotatedSchema)) throw new CorrectionError('schema');
    data.content_furigana = canonicalDiaryRuby(data.content_furigana, original, original);
    data.corrected_content_furigana = canonicalDiaryRuby(data.corrected_content_furigana, original, original);
    data.corrected_text = data.corrected_content_furigana
      ? stripReadings(data.corrected_content_furigana)
      : original;
  }
  if (singleCopy) {
    // An echoed original can still carry valid readings. Its actual edits
    // may be present only in the feedback, including on the first pass.
    let echoed: string | undefined;
    if (
      original &&
      recovery &&
      typeof data?.corrected_content_furigana === 'string' &&
      data.spelling_feedback?.some((note: Record<string, string>) => note.original !== note.corrected)
    ) {
      if (data.corrected_content_furigana === original) await prepareReview(original, recovery, stats);
      else if (
        !stats.review &&
        hasReading(data.corrected_content_furigana) &&
        stripReadings(data.corrected_content_furigana) === original &&
        data.spelling_feedback.some(
          (n: Record<string, string>) =>
            stripReadings(canonicalDiaryRuby(n.original, original)) !==
            stripReadings(canonicalDiaryRuby(n.corrected, original)),
        )
      ) {
        echoed = data.corrected_content_furigana;
      }
    }
    // A reviewer can also return the full schema. If it returned a plain
    // correction, require the exact edits to reproduce that correction.
    const readingSource = echoed ?? recovery?.annotatedSource;
    // An explicit empty list is valid for an edit-only request with verified readings.
    // Never let that erase the first answer or mark a model unhealthy.
    if (
      stats.review &&
      stats.received === 0 &&
      readingSource &&
      data.corrected_content_furigana === undefined
    )
      data.corrected_content_furigana = readingSource;
    const copy = data?.corrected_content_furigana;
    if (stats.review && copy !== undefined && typeof copy !== 'string') throw new CorrectionError('notes');
    if (
      original &&
      readingSource &&
      data?.spelling_feedback?.length &&
      (echoed ||
        stats.review ||
        copy === undefined ||
        copy === original ||
        (typeof copy === 'string' && !hasReading(copy)))
    ) {
      if (lostAllEdits) {
        stats.noteFailure = 'malformed';
        throw new CorrectionError('notes');
      }
      const language = recovery?.language;
      if (language) {
        const usable = data.spelling_feedback.filter((note: Record<string, string>) =>
          language.script.test(note.reason),
        );
        stats.localeRejected = data.spelling_feedback.length - usable.length;
        // Dropping an edit must never reclassify a correction as a clean diary.
        if (
          !usable.length ||
          (!usable.some((n: Record<string, string>) => n.original !== n.corrected) &&
            data.spelling_feedback.some((n: Record<string, string>) => n.original !== n.corrected))
        )
          throw new CorrectionError('language');
        data.spelling_feedback = usable;
      }
      stats.reviewRejected = {};
      const { annotated: rebuilt, notes } = applyReview(
        original,
        readingSource,
        data.spelling_feedback,
        stats.reviewRejected,
      );
      if (
        !echoed &&
        copy &&
        copy !== original &&
        stripReadings(rebuilt) !== stripReadings(canonicalDiaryRuby(copy, original))
      )
        throw new CorrectionError('text');
      data.corrected_content_furigana = rebuilt;
      data.spelling_feedback = notes;
      stats.reusedReadings = true;
    }
    if (!original || !data || typeof data.corrected_content_furigana !== 'string')
      throw new CorrectionError('text');
    if (!valid(data, singleCopySchema)) throw new CorrectionError('schema');
    data = { ...data, ...expandCorrection(data.corrected_content_furigana, original) };
    if (stats.reusedReadings) data.content_furigana = readingSource;
  }
  if (!valid(data, schema) || (schema.properties?.corrected_text && !data.corrected_text.trim())) {
    throw new Error('Invalid structured output');
  }
  if (original !== undefined && schema.properties?.corrected_text) {
    const plain = (text: string) =>
      text
        .replace(/\[([^\]\n]+)\]\([^)\n]+\)/gu, '$1')
        .normalize('NFC')
        .replace(/\s+/gu, '');
    if (schema === correctionSchema) {
      const bare = (text: string, reference?: string) =>
        stripReadings(canonicalDiaryRuby(text, original, reference));
      if (wireSchema === correctionSchema) {
        data.corrected_text = bare(data.corrected_text, original);
        data.content_furigana = canonicalDiaryRuby(data.content_furigana, original, original);
        data.corrected_content_furigana = canonicalDiaryRuby(
          data.corrected_content_furigana,
          original,
          data.corrected_text,
        );
      }
      data.spelling_feedback = data.spelling_feedback.flatMap((note: Record<string, string>) => {
        const from = bare(note.original).trim();
        const to = bare(note.corrected).trim();
        // Drop a reported edit when the only difference was model markup.
        if (from === to && note.original.trim() !== note.corrected.trim()) return [];
        const context = contextualize(from, to, original, data.corrected_text);
        if (context) stats.contextualized = (stats.contextualized ?? 0) + 1;
        return [
          {
            ...(context ?? { original: from, corrected: to }),
            reason: canonicalDiaryRuby(note.reason, original).trim(),
          },
        ];
      });
      // Empty is the unchanged sentinel. Reject conflicting edits or a substituted input.
      if (
        wireSchema === annotatedSchema &&
        !data.corrected_content_furigana &&
        (plain(data.content_furigana) !== plain(original) ||
          data.spelling_feedback.some(
            (n: Record<string, string>) => plain(n.original) !== plain(n.corrected),
          ))
      )
        throw new CorrectionError('text');
    }
    const japanese = /[\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Han}]/u;
    if (japanese.test(original) && !japanese.test(data.corrected_text)) {
      throw new CorrectionError('language');
    }
    // Never let annotations silently rewrite the original.
    const echoedSource = data.content_furigana === original;
    if (plain(data.content_furigana) !== plain(original)) data.content_furigana = original;
    if (
      data.corrected_content_furigana &&
      plain(data.corrected_content_furigana) !== plain(data.corrected_text)
    ) {
      data.corrected_content_furigana = data.corrected_text;
    }
    if (schema === correctionSchema) {
      const changed = plain(original) !== plain(data.corrected_text);
      stats.changed = changed;
      // For unchanged short entries accept readings in either field before storage.
      if (
        !changed &&
        !hasReading(data.content_furigana) &&
        hasReading(data.corrected_content_furigana) &&
        plain(data.corrected_content_furigana) === plain(original)
      )
        data.content_furigana = data.corrected_content_furigana;
      const needsReading =
        /\p{Script=Han}/u.test(data.corrected_text) &&
        !hasReading(changed ? data.corrected_content_furigana : data.content_furigana);
      if (original === data.corrected_text) data.corrected_content_furigana = '';
      const notes = data.spelling_feedback.filter(
        (note: Record<string, string>) =>
          note.original.trim() &&
          note.corrected.trim() &&
          note.reason.trim() &&
          (changed
            ? plain(note.original) !== plain(note.corrected) &&
              (!singleCopy ||
                (original.includes(note.original) && data.corrected_text.includes(note.corrected)))
            : plain(note.original) === plain(note.corrected) &&
              plain(original).includes(plain(note.original))),
      );
      stats.retained = notes.length;
      if (needsReading) {
        const grounded = notes.filter(
          (note: Record<string, string>) =>
            original.includes(note.original) &&
            data.corrected_text.includes(note.corrected) &&
            (!recovery?.language || recovery.language.script.test(note.reason)),
        );
        const cleanEcho =
          !changed &&
          stats.received === 0 &&
          data.corrected_text === original &&
          (singleCopy || echoedSource);
        if (!recovery?.lookup || (!grounded.length && !cleanEcho) || grounded.length !== notes.length)
          throw new CorrectionError('missing_ruby');
        // One bounded POST for the entire task, including fallback attempts.
        const lookup = recovery.lookup;
        recovery.lookup = undefined;
        const start = performance.now();
        const annotated = await dictionaryRuby(data.corrected_text, lookup).catch(() => null);
        stats.dictionaryMs = performance.now() - start;
        if (!annotated || !hasReading(annotated) || stripReadings(annotated) !== data.corrected_text)
          throw new CorrectionError('missing_ruby');
        const expanded = expandCorrection(annotated, original);
        if (expanded.corrected_text !== data.corrected_text) throw new CorrectionError('ruby');
        if (!hasReading(data.content_furigana)) data.content_furigana = expanded.content_furigana;
        data.corrected_content_furigana = expanded.corrected_content_furigana;
        stats.dictionaryRuby = true;
      }
      if (changed && !notes.length) {
        // Keep only readings proven to refer to the original. Discard the
        // proposed rewrite, explanations and recommendations.
        if (
          singleCopy &&
          recovery &&
          !recovery.annotatedSource &&
          hasReading(data.content_furigana) &&
          stripReadings(data.content_furigana) === original
        ) {
          recovery.annotatedSource = data.content_furigana;
        }
        stats.noteFailure = !stats.received
          ? 'empty'
          : data.spelling_feedback.some(
                (n: Record<string, string>) => !n.reason || !n.original || !n.corrected,
              )
            ? 'blank'
            : 'no_edit';
        throw new CorrectionError('notes');
      }
      data.spelling_feedback = [
        ...new Map(
          notes.map((note: Record<string, string>) => [
            JSON.stringify([note.original, note.corrected]),
            note,
          ]),
        ).values(),
      ];
      if (singleCopy && changed && !stats.reusedReadings && hasReading(data.corrected_content_furigana)) {
        const restored = reconcileDiaryCopy(
          original,
          data.corrected_text,
          data.corrected_content_furigana,
          data.spelling_feedback,
        );
        if (restored) {
          const delta = restored.text.length - data.corrected_text.length;
          if (delta > 0) stats.restoredChars = delta;
          if (restored.text !== data.corrected_text) stats.rebuiltCopy = true;
          data.corrected_text = restored.text;
          data.corrected_content_furigana = restored.marked;
          data.spelling_feedback = restored.notes;
        }
      }
      const language = recovery?.language?.name;
      if (singleCopy && changed && language)
        data.spelling_feedback = data.spelling_feedback.map((note: ReviewNote) =>
          checkEndingReason(note, language),
        );
      // Keep old usage notes as internal evidence for disagreement checks only.
      // Never include unchanged examples in the saved feedback.
      if (!changed) {
        if (stats.usageNotes) stats.usageNotes = data.spelling_feedback.length;
        data.spelling_feedback = [];
      }
      stats.retained = data.spelling_feedback.length;
    }
  }
  if (Array.isArray(data)) {
    // Some providers duplicate the base immediately before each ruby annotation.
    const dedupe = (s: string) => s.replace(/([\p{Script=Han}々]+)\[\1\]\(([ぁ-ゖー]+)\)/gu, '[$1]($2)');
    for (const item of data) {
      if (typeof item?.ruby === 'string') item.ruby = canonicalRuby(dedupe(item.ruby));
      if (typeof item?.example_jp === 'string') item.example_jp = canonicalRuby(dedupe(item.example_jp));
      if (typeof item?.meaning?.ja === 'string') item.meaning.ja = canonicalRuby(dedupe(item.meaning.ja));
    }
  }
  return JSON.stringify(schema === correctionSchema ? project(data, schema) : data);
}

function request(model: Model, task: AiTask, prompt: string, schema?: Schema, system?: string) {
  const wrapper = schema?.type.toLowerCase() === 'array';
  const output = wrapper ? { type: 'object', properties: { items: schema! } } : schema;
  const strict = output && model.parameters.includes('structured_outputs');
  const json = output && model.parameters.includes('response_format');
  const shape = output && strictSchema(output);
  const instructions = [
    system,
    wrapper && 'Return an object with the array under "items".',
    output && 'Return compact JSON only.',
    output && !strict && 'Match this JSON schema: ' + JSON.stringify(shape),
  ]
    .filter(Boolean)
    .join('\n');
  // Keep the previous conservative window for chat and detail tasks.
  // For Groq correction allow the existing 6000-token completion ceiling,
  // reserving up to the entire minute and settling on reported usage.
  const window = task === 'diary' ? model.context : Math.min(model.context, model.minuteTokens ?? Infinity);
  const remaining =
    window -
    new TextEncoder().encode(
      prompt + instructions + (strict || !model.minuteTokens ? JSON.stringify(shape ?? {}) : ''),
    ).length -
    128;
  // Some free endpoints require reasoning and reject attempts to turn it off.
  const reserve = model.parameters.includes('reasoning') ? 4096 : 0;
  const max_tokens = Math.min(
    remaining,
    model.limit,
    schema === auditSchema ? 6000 : Infinity,
    reserve + { diary: 8192, enrichment: 3072, grammar: 4096, chat: 1024 }[task],
  );
  if (!Number.isSafeInteger(max_tokens) || max_tokens < 512) return null;
  return {
    model: model.id,
    max_tokens,
    ...(model.parameters.includes('reasoning_effort') && task !== 'diary'
      ? { reasoning: { effort: 'low' } }
      : {}),
    provider: {
      ...(model.endpointTag ? { only: [model.endpointTag] } : {}),
      data_collection: 'deny',
      zdr: true,
      require_parameters: true,
      max_price: { prompt: 0, completion: 0, request: 0 },
      allow_fallbacks: false,
    },
    messages: [
      ...(instructions ? [{ role: 'system', content: instructions }] : []),
      { role: 'user', content: prompt },
    ],
    ...(strict
      ? { response_format: { type: 'json_schema', json_schema: { name: task, strict: true, schema: shape } } }
      : json
        ? { response_format: { type: 'json_object' } }
        : {}),
  };
}

function reservationTokens(model: Model, body: NonNullable<ReturnType<typeof request>>) {
  return Math.min(
    model.context,
    model.minuteTokens ?? Infinity,
    body.max_tokens +
      new TextEncoder().encode(
        JSON.stringify(body.messages) + JSON.stringify('response_format' in body ? body.response_format : {}),
      ).length +
      128,
  );
}

function waitSeconds(response: Response | undefined, status: number, streak: number) {
  const retry = response?.headers.get('retry-after');
  const delay = retry && (/^\d+$/.test(retry) ? Number(retry) : (Date.parse(retry) - Date.now()) / 1000);
  const base = status === 429 ? 60 : status === 404 ? 300 : 15;
  return Math.min(86400, Math.max(Math.ceil(Number(delay) || 0), Math.min(900, base * 2 ** streak)));
}

const unavailable = () => Object.assign(new Error('AI temporarily unavailable'), { status: 503 });
const accountKey = (provider: Provider) => (provider === 'openrouter' ? '@account' : '@' + provider);
const modelKey = (provider: Provider, id: string) => (provider === 'openrouter' ? id : provider + ':' + id);

// Only arm this timer once a validated result exists. It also bounds the
// caller's wait for catalog, quota and accounting I/O around the review.
type KeepAnswer = (answer: string, deadline: number) => void;
function withReviewDeadline(route: (keep: KeepAnswer) => Promise<string>) {
  return new Promise<string>((resolve, reject) => {
    let timer: ReturnType<typeof setTimeout> | undefined;
    let first: string | undefined;
    const work = route((answer, deadline) => {
      first = answer;
      timer = setTimeout(
        () => {
          resolve(answer);
          // Allow quota cleanup to settle while the handler saves the first answer.
          const runtime = (globalThis as { EdgeRuntime?: { waitUntil(work: Promise<unknown>): void } })
            .EdgeRuntime;
          runtime?.waitUntil(work.catch(() => {}));
        },
        Math.max(0, deadline - Date.now()),
      );
    });
    work
      .then(resolve, (error) => (first ? resolve(first) : reject(error)))
      .finally(() => clearTimeout(timer));
  });
}

export function createAiProvider(
  env: Environment,
  store: HealthStore,
  fetcher: typeof fetch = fetch,
  selection?: { provider: Provider; model?: string },
  legacyOrder = false, // Historical benchmark only. Never read from the client.
  readingLookup?: ReadingLookup,
) {
  const routes = adapters(env, fetcher, () => discover(fetcher)).filter(
    (a) => !selection || a.name === selection.provider,
  );
  const catalogs = new Map<Provider, { expires: number; models: Promise<Model[]> }>();
  const local = new Map<string, Health>();
  const busy = new Set<string>();
  const pending = new Map<string, Promise<string>>();

  // Only public model metadata can be fetched before a claim succeeds.
  const primary = legacyOrder ? [] : routes.filter((a) => a.name === 'groq');
  const backups = routes.filter((a) => !primary.includes(a));
  const discoverPools = (selected = routes) =>
    Promise.all(
      selected.map(async (adapter) => {
        const { name } = adapter;
        let catalog = catalogs.get(name);
        if (!catalog || Date.now() >= catalog.expires) {
          const models = adapter.discover().catch(() => {
            catalogs.delete(name);
            return [];
          });
          catalog = { expires: Date.now() + 120000, models };
          catalogs.set(name, catalog);
        }
        return {
          adapter,
          models: (await catalog.models).filter((m) => !selection?.model || selection.model === m.id),
        };
      }),
    );

  async function run(
    keep: KeepAnswer,
    task: AiTask,
    prompt: string,
    schema?: Schema,
    system?: string,
    original?: string,
    trace?: RouteTrace,
    budgetMs?: number,
  ) {
    const routeStart = performance.now();
    const defaultBudget = task === 'grammar' || task === 'enrichment' ? 26000 : 48000;
    const started = Date.now();
    const reviewDeadline = (trace?.serverStartedAt ?? started) + 8000;
    let deadline = started + Math.min(defaultBudget, budgetMs ?? defaultBudget);
    const compact =
      task === 'diary' && schema === correctionSchema && original
        ? singleCopyPrompt(prompt, original)
        : undefined;
    const wireSchema = compact
      ? singleCopySchema
      : task === 'diary' && schema === correctionSchema && original && usesAnnotatedPrompt(prompt)
        ? annotatedSchema
        : schema;
    const [pools, rows, stats] = await Promise.all([
      discoverPools(primary.length ? primary : backups),
      store.load().catch(() => {
        if (trace) trace.routeError = 'health_unavailable';
        console.warn(JSON.stringify({ event: 'ai_health_unavailable', requestId: trace?.requestId, task }));
        throw unavailable();
      }),
      store.recent().catch(() => []),
    ]);
    for (const row of rows) {
      const prior = local.get(row.model);
      if (!prior || Date.parse(row.last_used) >= Date.parse(prior.last_used)) local.set(row.model, row);
    }
    const ready = (id: string) => !local.has(id) || Date.parse(local.get(id)!.retry_at) <= Date.now();
    const complex = task === 'diary' || task === 'grammar';
    // The pinned comparison favored 120B for long diaries. Keep failure,
    // degradation and in-flight penalties, but discount its load history.
    const preferLargeDiary = compact && !selection && !legacyOrder;
    const reasons = new Set<string>();
    const skip = (provider: Provider, reason: string) => {
      reasons.add(provider + ':' + reason);
      trace?.skipped.push({ task, provider, reason });
    };
    const rank = (available: typeof pools) =>
      available.map(({ adapter, models }) => {
        const name = adapter.name;
        if (!models.length) skip(name, 'no_models');
        const score = (m: Model) => {
          const recent = stats.find((s) => s.provider === name && s.model === m.id && s.task === task);
          const loadPenalty =
            recent && !(preferLargeDiary && name === 'groq' && m.size === 'large')
              ? Math.min(5, recent.latency_ms / 3000) + Math.log1p(recent.attempts)
              : 0;
          return (
            (busy.has(modelKey(name, m.id)) ? 100 : 0) +
            (m.degraded ? 50 : 0) +
            (m.size && m.size !== (complex ? 'large' : 'small') ? 4 : 0) +
            (complex && !m.parameters.includes('structured_outputs') ? 2 : 0) +
            (recent ? (1 - recent.success_rate) * 20 : 0) +
            loadPenalty
          );
        };
        const used = (m: Model) => Date.parse(local.get(modelKey(name, m.id))?.last_used ?? '') || 0;
        return models
          .slice()
          .sort((a, b) => score(a) - score(b) || used(a) - used(b))
          .map((model) => ({ adapter, model }));
      });
    const interleave = (groups: ReturnType<typeof rank>) => {
      const free = groups.filter((g) => g[0]?.adapter.name !== 'gemini');
      const paid = groups.find((g) => g[0]?.adapter.name === 'gemini') ?? [];
      return [
        ...Array.from({ length: Math.max(0, ...free.map((g) => g.length)) }, (_, i) =>
          free.flatMap((group) => group.slice(i, i + 1)),
        ).flat(),
        ...paid,
      ];
    };
    const candidates = interleave(rank(pools));
    const deferred: typeof candidates = [];
    const quotaDenied = new Set<string>();
    const onlineDiary = task === 'diary' && schema === correctionSchema && !selection;
    const shortDiary = onlineDiary && wireSchema === annotatedSchema && !legacyOrder;
    let rechecked = false;
    let needBackups = primary.length > 0 && backups.length > 0;
    if (trace) trace.discoveryMs += performance.now() - routeStart;
    let attempts = 0;
    let groqJsonFallback = false;
    let unexplainedChange = false;
    let provisionalReview: string | undefined;
    const recoveryState: Recovery | undefined =
      (compact || wireSchema === annotatedSchema) && original
        ? { language: reviewLanguage(prompt, original), lookup: readingLookup }
        : undefined;
    const reviewing = () => !!recoveryState?.annotatedSource;
    // The two annotated copies near the 500-character boundary can exhaust
    // the strict decoder before either copy is returned. Preserve both fields.
    const mediumDiary = shortDiary && !!original && Array.from(original).length >= 350;
    const localizedSystem = !selection && !legacyOrder && recoveryState?.language
      ? [system, reasonInstruction(recoveryState.language.name)].filter(Boolean).join('\n')
      : system;
    // Pinned runs compare identical prompts. In production only Groq 120B
    // demonstrated a gain with the new full-copy prompt.
    const fallbackPrompt =
      compact && onlineDiary && original && recoveryState?.language
        ? singleCopyPrompt(prompt, original, recoveryState.language.name)
        : compact;

    // Reserve the next free Groq candidate before aborting a slow request.
    // Never race two inferences.
    const handoff = new Map<number, string>();
    const release = async (id: string) => {
      await store.release!(id).catch(() => console.warn('Unused Groq reservation pending'));
    };
    const eligible = (name: Provider, model: Model) => {
      const key = modelKey(name, model.id);
      return ready(key) && ready(accountKey(name)) && ready(task + '@' + key);
    };
    // Long ruby-heavy answers frequently fail Groq's constrained decoder
    // before we can validate any edits. Use JSON mode with the same schema
    // in the prompt from the first long request. Keep local validation.
    const groqRequest = (model: Model, jsonFallback = groqJsonFallback) => {
      const full = model.size === 'small' ? fallbackPrompt : compact;
      const body = request(
        compact || jsonFallback || (mediumDiary && model.size === 'large')
          ? { ...model, parameters: ['response_format'] }
          : model,
        task,
        reviewing() ? reviewPrompt(prompt, !!provisionalReview) : (full ?? prompt),
        provisionalReview ? auditSchema : reviewing() ? reviewSchema : wireSchema,
        localizedSystem,
      );
      // Reasoning shares the output limit with the entire annotated diary.
      // Reserve room for both copies on medium entries and for feedback on retries.
      const lowReasoning =
        (compact && (!reviewing() || provisionalReview)) ||
        (mediumDiary && model.size === 'large') ||
        (shortDiary && jsonFallback && model.size === 'small');
      return lowReasoning && body ? { ...body, reasoning_effort: 'low' as const } : body;
    };
    for (let index = 0; ; index++) {
      if (provisionalReview && deadline - Date.now() < 1000) return provisionalReview;
      // Both diary formats get the independently quota-checked Groq peer
      // before backups can consume the two remaining inference slots.
      if (needBackups && (index === candidates.length || (attempts > 0 && !compact && !shortDiary))) {
        needBackups = false;
        const begin = performance.now();
        const remaining = candidates.splice(index);
        const other = rank(await discoverPools(backups));
        const pool = interleave([...other, remaining]);
        // Only one attempt remains. Put recently, repeatedly rate-limited
        // endpoints behind other free candidates, never behind a paid route.
        if (onlineDiary && !legacyOrder && attempts === 2 && !provisionalReview) {
          const priority = (candidate: (typeof pool)[number]) => {
            const name = candidate.adapter.name;
            if (name === 'gemini') return 2;
            const recent = local.get(modelKey(name, candidate.model.id));
            return recent?.last_status === 429 && recent.streak >= 2 &&
              Date.now() - Date.parse(recent.last_used) < 3600000 ? 1 : 0;
          };
          pool.sort((a, b) => priority(a) - priority(b));
        }
        candidates.push(...pool);
        if (trace) trace.discoveryMs += performance.now() - begin;
      }
      // When no route remains, reconsider skipped free models once. A
      // denied reservation sent no content and consumed no inference slot.
      if (
        !provisionalReview &&
        index === candidates.length &&
        deferred.length &&
        !rechecked &&
        attempts < 3
      ) {
        rechecked = true;
        const windows = new Map<string, number>();
        if (quotaDenied.size && store.groqWindow) {
          const begin = performance.now();
          const rows = await store.groqWindow([...quotaDenied]).catch(() => []);
          if (trace) trace.quotaMs += performance.now() - begin;
          for (const { model, wait_ms } of rows) {
            if (Number.isInteger(wait_ms) && wait_ms >= 0 && wait_ms <= 60000)
              windows.set(model, Date.now() + wait_ms + 250);
          }
        }
        const now = Date.now();
        const wakeups = deferred.map(({ adapter, model }) => {
          const id = modelKey(adapter.name, model.id);
          const quota = adapter.name === 'groq' && quotaDenied.has(model.id);
          return Math.max(
            now,
            quota ? (windows.get(model.id) ?? Infinity) : 0,
            ...[accountKey(adapter.name), id, task + '@' + id].map(
              (key) => Date.parse(local.get(key)?.retry_at ?? '') || 0,
            ),
          );
        });
        const next = Math.min(...wakeups);
        const delay = next - now;
        // Extend only a production diary that would otherwise fail, never
        // an explicit caller budget. Keep the entire route under 90 seconds.
        const canWait = budgetMs === undefined && !!store.groqWindow && delay <= 61000;
        if (canWait) deadline = Math.max(deadline, Math.min(started + 90000, next + 24000));
        if ((canWait || delay <= 20000) && deadline - next >= 8000) {
          console.info(JSON.stringify({ event: 'diary_cooldown_wait', requestId: trace?.requestId, delay }));
          if (delay > 0) await new Promise((resolve) => setTimeout(resolve, delay));
          const fresh = await store.load().catch(() => {
            if (trace) trace.routeError = 'health_unavailable';
            throw unavailable();
          });
          for (const row of fresh) {
            const prior = local.get(row.model);
            if (!prior || Date.parse(row.last_used) >= Date.parse(prior.last_used)) local.set(row.model, row);
          }
          candidates.push(
            ...deferred.filter(
              ({ adapter, model }, i) => wakeups[i] <= Date.now() && eligible(adapter.name, model),
            ),
          );
        }
      }
      if (index >= candidates.length) break;
      const { adapter, model } = candidates[index];
      const name = adapter.name;
      const billable = name === 'gemini';
      // A valid review is already available. Never pay for a second opinion.
      if (provisionalReview && (billable || busy.has(modelKey(name, model.id)))) break;
      const id = modelKey(name, model.id);
      const account = accountKey(name);
      // A later reservation can only span Groq peers checked and unavailable
      // during this handoff. Consume the slot once, preserving the attempt cap.
      const held = handoff.get(index);
      if (handoff.size && !held) continue;
      if (held) handoff.delete(index);
      if (!eligible(name, model)) {
        const blockedKey = [account, id, task + '@' + id].find((key) => !ready(key));
        if (held) await release(held);
        const until = blockedKey ? local.get(blockedKey)?.retry_at : null;
        console.info(
          JSON.stringify({
            event: 'ai_cooldown',
            requestId: trace?.requestId,
            task,
            provider: name,
            model: model.id,
            scope: !blockedKey
              ? 'expired'
              : blockedKey === account
                ? 'account'
                : blockedKey === id
                  ? 'model'
                  : 'task',
            until,
          }),
        );
        if (!rechecked && !billable && onlineDiary) deferred.push({ adapter, model });
        skip(name, 'cooldown');
        continue;
      }
      if (attempts >= 3 || deadline - Date.now() < 1000) {
        if (held) await release(held);
        break;
      }
      const validation: ValidationStats | undefined = schema === correctionSchema ? {} : undefined;
      if (provisionalReview && validation) validation.audit = true;
      if (
        (compact || shortDiary) &&
        original &&
        recoveryState &&
        validation &&
        !selection &&
        !provisionalReview &&
        name === 'groq' &&
        (!held || shortDiary) &&
        (groqJsonFallback || attempts > 0)
      ) {
        // A short retry previously spent most of its output on two copies
        // and could return neither usable readings nor any feedback.
        await prepareReview(original, recoveryState, validation);
      }
      // Cloudflare's smaller output window need not reproduce the entire
      // diary twice when we already verified the original readings locally.
      const cloudReview = name === 'cloudflare' && reviewing() && !provisionalReview &&
        onlineDiary && attempts === 2 && !legacyOrder;
      const body =
        name === 'groq'
          ? groqRequest(model)
          : provisionalReview || cloudReview
            ? request(model, task, reviewPrompt(prompt, !!provisionalReview),
                provisionalReview ? auditSchema : reviewSchema, localizedSystem)
            : request(model, task, fallbackPrompt ?? prompt, wireSchema, localizedSystem);
      if (!body) {
        if (held) await release(held);
        skip(name, 'context');
        continue;
      }
      const responseFormat = 'response_format' in body ? body.response_format : null;
      const useJsonMode =
        name === 'groq' &&
        typeof responseFormat === 'object' &&
        responseFormat !== null &&
        'type' in responseFormat &&
        responseFormat.type === 'json_object';
      // A retry budget is not proof of free-pool exhaustion.
      if (deadline - Date.now() < 1000) {
        if (held) await release(held);
        break;
      }
      const reason = billable ? [...reasons].join(',') || 'no_eligible_free_provider' : null;
      const quotaStart = performance.now();
      const ticket =
        held ??
        (await store.reserve(name, model.id, task, reservationTokens(model, body), reason).catch(() => {
          if (provisionalReview) return null;
          if (trace) trace.routeError = 'reservation_error';
          skip(name, 'reservation_error');
          console.warn(
            JSON.stringify({
              event: 'ai_reservation_error',
              requestId: trace?.requestId,
              task,
              provider: name,
              model: model.id,
            }),
          );
          throw unavailable();
        }));
      if (trace) trace.quotaMs += performance.now() - quotaStart;
      if (!ticket) {
        if (provisionalReview) {
          skip(name, 'quota');
          break;
        }
        if (onlineDiary && !rechecked && name === 'groq' && store.groqWindow) {
          quotaDenied.add(model.id);
          deferred.push({ adapter, model });
        }
        console.info(
          JSON.stringify({
            event: 'ai_quota_denied',
            requestId: trace?.requestId,
            task,
            provider: name,
            model: model.id,
          }),
        );
        skip(name, 'quota');
        continue;
      }
      if (provisionalReview && (deadline - Date.now() < 1000 || busy.has(id) || !eligible(name, model))) {
        if (name === 'groq' && store.release) await release(ticket);
        else await store.finish(ticket, { status: 408, kind: 'unused', target: null, ms: 0, cost: 0 });
        return provisionalReview;
      }
      attempts++;
      busy.add(id);
      const start = Date.now();
      const beforeRequestMs = validation?.dictionaryMs ?? 0;
      const sent = performance.now();
      let hardLimitMs = 0;
      let handoffMs: number | null = null;
      let headersAt: number | undefined;
      let received: number | undefined;
      let parseStart: number | undefined;
      let reportedModel: string | null = null;
      let promptMs: number | null = null,
        completionMs: number | null = null;
      let response: Response | undefined;
      let report: ReturnType<typeof normalize> | undefined;
      if (validation && ((name === 'groq' && reviewing()) || provisionalReview || cloudReview))
        validation.review = true;
      let status = 503;
      let result: string | undefined;
      let kind: string | null = 'network';
      try {
        const remaining = deadline - start;
        // Do not reserve time for missing providers or models in cooldown.
        const alternatives = candidates
          .slice(index + 1)
          .filter((c) => eligible(c.adapter.name, c.model)).length;
        const slots = Math.min(
          4 - attempts,
          1 + alternatives + (needBackups ? backups.filter((a) => a.name !== 'gemini').length : 0),
        );
        hardLimitMs = Math.max(
          1,
          billable ? remaining : Math.min(24000, remaining, Math.max(12000, Math.floor(remaining / slots))),
        );
        const hard = AbortSignal.timeout(hardLimitMs);
        // Short strict-schema requests can spend 13s generating invalid JSON.
        // Only switch a stalled 120B to an idle, separately reserved 20B.
        const shortHandoff =
          shortDiary &&
          name === 'groq' &&
          model.size === 'large' &&
          candidates[index + 1]?.model.size === 'small';
        const early =
          (name === 'cloudflare' || shortHandoff) &&
          task !== 'chat' &&
          attempts < 3 &&
          store.release &&
          typeof AbortSignal.any === 'function' &&
          candidates[index + 1]?.adapter.name === 'groq';
        const abort = new AbortController();
        let done = false;
        let cancelWait: (() => void) | undefined;
        const stopped = () => done || hard.aborted || (response && (shortHandoff || !response.ok));
        // The base model row excludes voluntary handoffs (task@model).
        // Never extend a slow period on the strength of our own cancellations.
        const prior = local.get(id);
        const age = prior ? start - Date.parse(prior.last_used) : Infinity;
        const accelerated =
          early &&
          task === 'diary' &&
          prior?.last_status === 408 &&
          prior.streak >= 2 &&
          age >= 0 &&
          age < 2 * 60 * 60 * 1000;
        const handoffDelay = (peer: Model) => {
          if (shortHandoff) return mediumDiary ? 7500 : 6500;
          if (task !== 'diary') return 3000;
          if (accelerated) return peer.size === 'large' ? 1500 : 3000;
          return peer.size === 'large' ? 5000 : 8000;
        };
        const reserveNext = async () => {
          for (let i = index + 1; i < candidates.length; i++) {
            const next = candidates[i];
            if (next.adapter.name !== 'groq' || stopped()) return;
            if (i > index + 1 && task !== 'diary') return;
            const softMs = handoffDelay(next.model);
            if (hardLimitMs <= softMs + 2000) return;
            const wait = softMs - (performance.now() - sent);
            if (wait > 0) {
              await new Promise<void>((resolve) => {
                const timer = setTimeout(resolve, wait);
                cancelWait = () => {
                  clearTimeout(timer);
                  resolve();
                };
              });
              cancelWait = undefined;
            }
            if (stopped()) return;
            const readyPeer = () =>
              eligible('groq', next.model) && !busy.has(modelKey('groq', next.model.id));
            if (!readyPeer()) continue;
            const fallback = groqRequest(next.model, shortHandoff || groqJsonFallback);
            if (!fallback) continue;
            const begin = performance.now();
            const slot = await store.reserve(
              'groq',
              next.model.id,
              task,
              // The short retry can switch schemas after dictionary lookup.
              // Cover either request under the same free-model reservation.
              shortHandoff ? next.model.minuteTokens! : reservationTokens(next.model, fallback),
              null,
            );
            if (trace) trace.quotaMs += performance.now() - begin;
            if (!slot) continue;
            if (stopped() || !readyPeer() || deadline - Date.now() < 1000) return release(slot);
            if (shortHandoff) groqJsonFallback = true;
            handoff.set(i, slot);
            handoffMs = performance.now() - sent;
            abort.abort(new DOMException('Free fallback ready', 'TimeoutError'));
            return;
          }
        };
        const probe = early ? reserveNext().catch(() => console.warn('Groq handoff unavailable')) : undefined;
        let raw: string;
        try {
          response = await adapter.send(body, early ? AbortSignal.any([hard, abort.signal]) : hard);
          headersAt = performance.now();
          raw = await response.text();
          if (abort.signal.aborted) throw abort.signal.reason;
        } finally {
          received = performance.now();
          done = true;
          cancelWait?.();
          if (probe) await probe;
        }
        parseStart = performance.now();
        let data;
        try {
          data = JSON.parse(raw);
        } catch {
          data = null;
        }
        if (typeof data?.model === 'string' && /^[a-zA-Z0-9._:@/~+-]{1,120}$/.test(data.model))
          reportedModel = data.model;
        if (name === 'groq') {
          if (typeof data?.usage?.prompt_time === 'number') promptMs = data.usage.prompt_time * 1000;
          if (typeof data?.usage?.completion_time === 'number')
            completionMs = data.usage.completion_time * 1000;
        }
        report = normalize(name, data, response);
        status = report.status;
        if (report.blocked) {
          status = 403;
          kind = 'filtered';
        } else if (!billable && (report.cost ?? 0) > 0) {
          status = 402;
          kind = 'pricing';
        } else if (status !== 200) {
          kind =
            report.rejection ?? (status === 429 ? (report.daily ? 'daily_quota' : 'rate_limit') : 'provider');
          if (report.rejection && task === 'diary' && schema) groqJsonFallback = true;
        } else if (provisionalReview && Date.now() >= deadline) {
          // A transport may still deliver usage after the abort.
          status = 408;
          kind = 'timeout';
        } else {
          status = 422;
          kind = report.lengthLimited ? 'output_limit' : 'format';
          if (report.complete && !report.lengthLimited) {
            // Only an actual edit-only request uses the replay validator.
            // A subsequent full-copy backup keeps its own wire contract.
            const responseSchema = validation?.review ? singleCopySchema : wireSchema;
            result = await decode(
              report.content,
              schema,
              original,
              responseSchema,
              validation,
              recoveryState,
            );
            status = 200;
            kind = null;
          }
        }
      } catch (error) {
        if (status === 422 && task === 'diary') {
          if (error instanceof CorrectionError) kind = error.message;
          else if (error instanceof SyntaxError) kind = 'diary_json';
          else kind = 'diary_schema';
        }
        if (handoffMs !== null || (error instanceof Error && error.name === 'TimeoutError')) {
          status = 408;
          kind = handoffMs !== null ? 'handoff' : 'timeout';
        }
      } finally {
        busy.delete(id);
      }
      if (name === 'groq' && compact && status === 422) {
        groqJsonFallback = true;
        if (report?.output === body.max_tokens) kind = 'output_limit';
      }
      if (compact && validation?.changed && kind === 'diary_notes') unexplainedChange = true;
      if (validation && original && provisionalReview) {
        const first = JSON.parse(provisionalReview);
        const merged =
          result && validation.changed && Date.now() < deadline
            ? mergeReviewedEdits(original, first, JSON.parse(result))
            : undefined;
        validation.addedEdits = merged
          ? merged.spelling_feedback.length -
            first.spelling_feedback.filter((n: Record<string, string>) => n.original !== n.corrected).length
          : 0;
        if (merged) result = JSON.stringify(merged);
        else if (result) result = provisionalReview;
      }
      // When the first model rewrote text without explaining it, a single
      // usage note from the reviewer is weak evidence. Keep it in memory
      // while checking one other ready free model within the same cap.
      if (
        result &&
        onlineDiary &&
        unexplainedChange &&
        validation?.review &&
        validation.changed === false &&
        (validation.usageNotes ?? 0) < 2
      ) {
        validation.thinReview = true;
      }
      const parsedAt = performance.now();
      const target = report?.blocked
        ? null
        : report?.account || kind === 'pricing'
          ? account
          : status === 422 || report?.rejection || kind === 'handoff'
            ? task + '@' + id
            : id;
      const streak = local.get(target ?? '')?.streak ?? 0;
      const exhausted = report?.requests === 0 || report?.tokens === 0;
      const reset = report?.reset ?? 0;
      const seconds = !target
        ? 0
        : result
          ? exhausted
            ? reset || 60
            : 0
          : kind === 'handoff'
            ? 15
            : Math.max(status === 429 ? reset : 0, waitSeconds(response, status, streak));
      if (target)
        local.set(target, {
          model: target,
          streak: result ? 0 : streak + 1,
          last_status: status,
          last_used: new Date().toISOString(),
          retry_at: new Date(Date.now() + seconds * 1000).toISOString(),
        });
      if (result) {
        const taskKey = task + '@' + id;
        const previous = local.get(taskKey);
        if (previous && ready(taskKey))
          local.set(taskKey, {
            ...previous,
            streak: 0,
            last_status: 200,
            last_used: new Date().toISOString(),
          });
      }
      const metric = {
        status,
        kind,
        target,
        seconds,
        ms: Date.now() - start,
        hardLimitMs,
        handoffMs,
        headersMs: headersAt === undefined ? null : headersAt - sent,
        bodyMs: headersAt === undefined || received === undefined ? null : received - headersAt,
        jsonModeFallback: useJsonMode,
        lowReasoning: 'reasoning_effort' in body && body.reasoning_effort === 'low',
        input: report?.input,
        output: report?.output,
        cached: report?.cached,
        metered: report?.metered,
        cost: report?.cost,
        requests: report?.requests,
        tokens: report?.tokens,
        requestReset: report?.requestReset,
        tokenReset: report?.tokenReset,
      };
      // A 120B cooldown may have expired while 20B was working. Only
      // reconsider an unused peer, never a denied reservation or failed call.
      const retained = validation?.changed ? (validation.retained ?? 0) : 0;
      const proposed = (validation?.received ?? 0) - (validation?.usageNotes ?? 0);
      const coveragePeer =
        result &&
        onlineDiary &&
        compact &&
        recoveryState?.language &&
        attempts === 1 &&
        name === 'groq' &&
        model.size === 'small' &&
        (retained <= 5 || proposed > retained)
          ? [...candidates.slice(index + 1), ...deferred].find(
              (c) =>
                c.adapter.name === 'groq' &&
                c.model.size === 'large' &&
                !quotaDenied.has(c.model.id) &&
                eligible('groq', c.model) &&
                !busy.has(modelKey('groq', c.model.id)),
            )
          : undefined;
      const optional = !provisionalReview && attempts < 3 && (coveragePeer || validation?.thinReview);
      if (result && optional) {
        deadline = Math.min(deadline, reviewDeadline);
        keep(result, deadline);
      }
      const writeStart = performance.now();
      const accounting = store.finish(ticket, metric).then(
        () => true,
        () => {
          console.warn(JSON.stringify({ event: 'ai_accounting_pending', requestId: trace?.requestId, ticket }));
          return false;
        },
      );
      if (trace) {
        trace.attempts.push({
          ...(trace.captureTickets ? { ticket } : {}),
          httpStatus: response?.status ?? null,
          task,
          provider: name,
          model: model.id,
          reportedModel,
          failureKind: kind,
          validation,
          status,
          hardLimitMs,
          handoffMs,
          headersMs: metric.headersMs,
          bodyMs: metric.bodyMs,
          providerMs: (received ?? parsedAt) - sent,
          parseMs:
            parseStart === undefined
              ? 0
              : Math.max(0, parsedAt - parseStart - ((validation?.dictionaryMs ?? 0) - beforeRequestMs)),
          promptMs,
          completionMs,
          input: metric.input ?? null,
          output: metric.output ?? null,
          cost: metric.cost ?? null,
        });
      }
      console.info(
        JSON.stringify({
          requestId: trace?.requestId,
          event: 'ai_attempt',
          attempt: attempts,
          validation,
          httpStatus: response?.status ?? null,
          task,
          provider: name,
          model: model.id,
          reason,
          ...metric,
        }),
      );
      const accounted = await accounting;
      if (!accounted && trace) trace.attempts[trace.attempts.length - 1].accountingPending = true;
      if (trace) trace.accountingMs += performance.now() - writeStart;
      if (provisionalReview) return result && Date.now() < deadline ? result : provisionalReview;
      if (result && optional && recoveryState && deadline - Date.now() >= 1000) {
        const source = JSON.parse(result).content_furigana;
        if ((hasReading(source) || !/\p{Script=Han}/u.test(source)) && stripReadings(source) === original) {
          recoveryState.annotatedSource = source;
          provisionalReview = result;
          // Coverage uses only the unused Groq peer. Disagreement recovery
          // can still consult the next free provider within the same limit.
          if (coveragePeer) {
            candidates.splice(index + 1, candidates.length, coveragePeer);
            needBackups = false;
          }
          continue;
        }
      }
      if (result) return result;
      if (billable || report?.blocked || kind === 'pricing') break;
      reasons.add(name + ':' + kind);
    }
    if (provisionalReview) return provisionalReview;
    throw unavailable();
  }

  const generate =
    (task: AiTask): Generate =>
    async (prompt, schema, system, scope, original, trace, budgetMs) => {
      const start = () =>
        withReviewDeadline((keep) => run(keep, task, prompt, schema, system, original, trace, budgetMs));
      if (!scope) return start();
      // Only coalesce in-flight calls. Drop the scoped digest and promise on settlement.
      const bytes = new TextEncoder().encode(
        JSON.stringify([scope, task, prompt, schema, system, original, budgetMs]),
      );
      const key = Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', bytes))).join('.');
      const active = pending.get(key);
      if (active) return active;
      const work = start().finally(() => pending.delete(key));
      pending.set(key, work);
      return work;
    };
  return Object.assign(generate, {
    warmCatalogs: () => {
      void discoverPools(primary.length ? primary : backups).catch(() => {});
    },
  });
}
