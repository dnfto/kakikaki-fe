import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createAiProvider } from '../supabase/functions/gemini-agent/ai-provider.ts';
import { geminiModel } from '../supabase/functions/gemini-agent/providers.ts';

const cf = '@cf/openai/gpt-oss-120b';
const pricing = { prompt: '0', completion: '0' };
const json = (body, status = 200, headers = {}) => Response.json(body, { status, headers });
const success = (content = '成功') =>
  json({
    choices: [{ message: { content }, finish_reason: 'stop' }],
    usage: { prompt_tokens: 10, completion_tokens: 5 },
  });
const paid = () =>
  json({
    candidates: [
      { finishReason: 'STOP', content: { parts: [{ thought: true, text: 'hidden' }, { text: '成功' }] } },
    ],
    usageMetadata: {
      promptTokenCount: 100,
      cachedContentTokenCount: 10,
      candidatesTokenCount: 25,
      thoughtsTokenCount: 5,
    },
  });
const limit = () => json({ error: { message: 'daily quota exhausted' } }, 429, { 'Retry-After': '120' });
const down = () => json({ error: { message: 'unavailable' } }, 503);
function setup({
  env = {},
  router = ['a'],
  cloud = true,
  groq = ['20b'],
  groqPricing,
  deny = [],
  replies = [],
  history = [],
  health = [],
  readingLookup,
  badPrice = false,
} = {}) {
  const config = {
    OPENROUTER_API_KEY: 'or-secret',
    CLOUDFLARE_ACCOUNT_ID: 'a'.repeat(32),
    CLOUDFLARE_API_TOKEN: 'cf-secret',
    CLOUDFLARE_FREE_ZDR_VERIFIED: 'true',
    GROQ_API_KEY: 'g-secret',
    GROQ_FREE_ZDR_VERIFIED: 'true',
    GEMINI_API_KEY: 'paid-secret',
    GEMINI_PAID_VERIFIED: 'true',
    GEMINI_ZDR_VERIFIED: 'true',
    ...env,
  };
  const calls = [],
    events = [],
    urls = [];
  const store = {
    async load() {
      return health;
    },
    async recent() {
      return history;
    },
    async reserve(provider, model, task, tokens, reason) {
      if (deny.includes(provider)) return null;
      events.push({ provider, model, task, reserved: tokens, reason });
      return String(events.length - 1);
    },
    async finish(id, details) {
      Object.assign(events[+id], details);
    },
  };
  const ai = createAiProvider(
    (k) => config[k],
    store,
    async (url, options) => {
      urls.push(url);
      if (!options.body) {
        if (url.includes('groq.com'))
          return json({
            data: groq.map((size) => ({
              id: 'openai/gpt-oss-' + size,
              pricing: groqPricing,
              context_window: 131072,
              active: true,
            })),
          });
        if (url.includes('cloudflare.com'))
          return json({ success: true, result: cloud ? [{ name: cf }] : [] });
        return json({
          data: router.map((x) => ({
            id: 'lab/' + x + ':free',
            safety_retention: false,
            tag: 'mock/region',
            model_id: 'lab/' + x + ':free',
            context_length: 32000,
            pricing: badPrice ? { prompt: '0' } : pricing,
            supported_parameters: ['max_tokens', 'structured_outputs'],
            architecture: { input_modalities: ['text'], output_modalities: ['text'] },
          })),
        });
      }
      const provider = url.includes('googleapis')
        ? 'gemini'
        : url.includes('groq.com')
          ? 'groq'
          : url.includes('cloudflare.com')
            ? 'cloudflare'
            : 'openrouter';
      calls.push({
        provider,
        url,
        body: JSON.parse(options.body),
        headers: options.headers,
        cache: options.cache,
        redirect: options.redirect,
      });
      const reply = replies.shift();
      if (reply instanceof Error) throw reply;
      return reply ?? (provider === 'gemini' ? paid() : success());
    },
    undefined,
    false,
    readingLookup,
  );
  return { ai, calls, events, urls, order: () => calls.map((x) => x.provider) };
}

test('Groq success avoids all backup catalog requests', async () => {
  const h = setup();
  await h.ai('chat')('private');
  assert.deepEqual(h.order(), ['groq']);
  assert.equal(h.events[0].reason, null);
  assert.ok(h.urls.every((url) => url.startsWith('https://api.groq.com/')));
});
test('Groq and OpenRouter quotas yield to Cloudflare', async () => {
  const h = setup({ router: ['a', 'b'], replies: [limit(), limit()] });
  await h.ai('diary')('text');
  assert.deepEqual(h.order(), ['groq', 'openrouter', 'cloudflare']);
  assert.equal(h.events[0].kind, 'daily_quota');
  assert.equal(h.calls[0].body.provider, undefined);
  assert.equal(h.calls[2].body.provider, undefined);
  await h.ai('chat')('next');
  assert.equal(h.order().at(-1), 'cloudflare');
});
test('HTTP 5xx and timeout advance to another provider', async () => {
  const h = setup({ replies: [down(), new DOMException('timeout', 'TimeoutError')] });
  await h.ai('chat')('text');
  assert.deepEqual(h.order(), ['groq', 'openrouter', 'cloudflare']);
  assert.equal(h.events[1].status, 408);
});
test('all known free quotas exhausted invokes only paid Gemini, recording metered usage and reason', async () => {
  const h = setup({ deny: ['groq', 'openrouter', 'cloudflare'] });
  assert.equal(await h.ai('chat')('private'), '成功');
  assert.deepEqual(h.order(), ['gemini']);
  assert.ok(h.calls[0].url.endsWith('/' + geminiModel + ':generateContent'));
  assert.deepEqual(h.calls[0].body.contents, [{ role: 'user', parts: [{ text: 'private' }] }]);
  const e = h.events[0];
  assert.equal(e.output, 30);
  assert.equal(e.input, 100);
  assert.equal(e.cached, 10);
  assert.ok(Math.abs(e.metered - 0.00006775) < 1e-12);
  assert.equal(e.cost, null);
  assert.equal(e.reason, 'groq:quota,openrouter:quota,cloudflare:quota');
});
test('temporary cooldowns trigger fallback and then recover to free', async (t) => {
  const now = Date.now();
  t.mock.method(Date, 'now', () => now);
  const h = setup({ groq: [], replies: [down(), limit()] });
  await h.ai('chat')('1');
  assert.deepEqual(h.order(), ['openrouter', 'cloudflare', 'gemini']);
  await h.ai('chat')('2');
  assert.equal(h.order().at(-1), 'gemini');
  Date.now.mock.mockImplementation(() => now + 16000);
  await h.ai('chat')('3');
  assert.equal(h.order().at(-1), 'openrouter');
});
test('a model-specific 429 leaves another free model eligible', async () => {
  const h = setup({ router: ['a', 'b'], cloud: false, groq: [], replies: [json({}, 429)] });
  await h.ai('chat')('x');
  assert.deepEqual(
    h.calls.map((x) => x.body.model),
    ['lab/a:free', 'lab/b:free'],
  );
});
test('incompatible JSON advances to another free provider, private text stays out of telemetry', async () => {
  const h = setup({ replies: [success('bad'), success('{"text":"食べた"}')] });
  const raw = await h.ai('grammar')('private', { type: 'object', properties: { text: { type: 'string' } } });
  assert.equal(JSON.parse(raw).text, '食べた');
  assert.deepEqual(h.order(), ['groq', 'openrouter']);
  assert.equal(h.calls[1].body.response_format.type, 'json_schema');
  assert.doesNotMatch(JSON.stringify(h.events), /private|secret|食べた/);
});
test('Gemini outage returns controlled error without a paid retry', async () => {
  const h = setup({ router: [], cloud: false, groq: [], replies: [down()] });
  await assert.rejects(h.ai('chat')('x'), { status: 503 });
  assert.deepEqual(h.order(), ['gemini']);
});
test('unverified plans or privacy settings never receive sensitive input', async () => {
  for (const missing of ['GEMINI_PAID_VERIFIED', 'GEMINI_ZDR_VERIFIED']) {
    const h = setup({
      router: [],
      env: { [missing]: 'false', GROQ_FREE_ZDR_VERIFIED: '', CLOUDFLARE_FREE_ZDR_VERIFIED: 'false' },
    });
    await assert.rejects(h.ai('diary')('private'), { status: 503 });
    assert.deepEqual(h.order(), []);
    assert.ok(h.urls.every((x) => x.startsWith('https://openrouter.ai/')));
  }
});
test('ambiguous pricing, unknown direct models and absent entitlements are excluded', async () => {
  const h = setup({ badPrice: true, groq: ['999b'], cloud: false });
  await h.ai('chat')('hi');
  assert.deepEqual(h.order(), ['gemini']);
});
test('scope isolates identical calls while coalescing concurrent duplicates', async (t) => {
  // Hold both provider responses until all three async request digests have completed.
  const digest = crypto.subtle.digest.bind(crypto.subtle);
  const gate = Promise.withResolvers();
  let hashed = 0;
  t.mock.method(crypto.subtle, 'digest', async (...args) => {
    const hash = await digest(...args);
    if (++hashed === 3) setImmediate(() => gate.resolve());
    return hash;
  });
  const h = setup({ replies: [gate.promise.then(() => success()), gate.promise.then(() => success())] });
  const ask = (owner) => h.ai('diary')('same', undefined, undefined, owner);
  await Promise.all([ask('A'), ask('A'), ask('B')]);
  assert.equal(h.calls.length, 2);
  await ask('A');
  assert.equal(h.calls.length, 3);
});
test('budget exhaustion with remaining free options cannot trigger paid inference', async () => {
  const h = setup({ router: ['a', 'b'], replies: [down(), down(), down()] });
  await assert.rejects(h.ai('chat')('message'), { status: 503 });
  assert.deepEqual(h.order(), ['groq', 'openrouter', 'cloudflare']);
});
test('Groq headers record actual quota and prefer small models for chat, large for grammar', async () => {
  const h = setup({
    router: [],
    cloud: false,
    groq: ['120b', '20b'],
    replies: [
      json({ choices: [{ message: { content: 'ok' } }] }, 200, {
        'x-ratelimit-remaining-requests': '99',
        'x-ratelimit-remaining-tokens': '6700',
        'x-ratelimit-reset-requests': '1m2s',
        'x-ratelimit-reset-tokens': '4s',
      }),
    ],
  });
  await h.ai('chat')('x');
  await h.ai('grammar')('x');
  assert.deepEqual(
    h.calls.map((x) => x.body.model),
    ['openai/gpt-oss-20b', 'openai/gpt-oss-120b'],
  );
  assert.equal(h.events[0].requests, 99);
  assert.equal(h.events[0].tokens, 6700);
  assert.equal(h.events[0].requestReset, 62);
  assert.equal(h.events[0].tokenReset, 4);
});
test('secrets remain in server headers and never reach client files, telemetry or URL', async () => {
  const h = setup({ router: [], cloud: false, groq: [] });
  const reply = await h.ai('chat')('private');
  assert.equal(h.calls[0].headers['x-goog-api-key'], 'paid-secret');
  assert.doesNotMatch(JSON.stringify([reply, h.urls, h.events, h.calls[0].body]), /secret/);
  const client = readFileSync('lib/features/ai_agent/data/source/ai_remote_data_source.dart', 'utf8');
  assert.doesNotMatch(client, /GEMINI_API_KEY|GROQ_API_KEY|CLOUDFLARE_API_TOKEN|OPENROUTER_API_KEY/);
});

test('recent task failures and latency move a model behind a healthier free peer', async () => {
  const h = setup({
    router: ['a', 'b'],
    groq: [],
    history: [
      {
        provider: 'openrouter',
        task: 'diary',
        model: 'lab/a:free',
        attempts: 6,
        success_rate: 0.2,
        latency_ms: 12000,
      },
      {
        provider: 'openrouter',
        task: 'diary',
        model: 'lab/b:free',
        attempts: 6,
        success_rate: 1,
        latency_ms: 900,
      },
    ],
  });
  await h.ai('diary')('sample');
  assert.equal(h.calls[0].body.model, 'lab/b:free');
});

test('Gemini schema uses the native API and validates structured output', async () => {
  const h = setup({
    router: [],
    cloud: false,
    groq: [],
    replies: [
      json({
        candidates: [
          { finishReason: 'STOP', content: { parts: [{ text: '{"corrected_text":"行きました"}' }] } },
        ],
      }),
    ],
  });
  const result = await h.ai('diary')('private', {
    type: 'object',
    properties: { corrected_text: { type: 'string' } },
  });
  assert.equal(JSON.parse(result).corrected_text, '行きました');
  assert.equal(h.calls[0].body.generationConfig.responseJsonSchema.additionalProperties, false);
  assert.equal(h.calls[0].body.generationConfig.responseMimeType, 'application/json');
  assert.equal(h.events[0].metered, null);
});

test('a safety block is terminal even with all providers enabled', async () => {
  const h = setup({ replies: [json({ choices: [{ finish_reason: 'content_filter' }] })] });
  await assert.rejects(h.ai('diary')('input'), { status: 503 });
  assert.deepEqual(h.order(), ['groq']);
});

test('Groq standard list rates require a verified Free and ZDR account and a reviewed listing', async () => {
  const listing = {
    prompt: '0.00000017',
    completion: '0.00000036',
    input_cache_read: '0.00000009',
    image: '0',
    request: '0',
  };
  for (const [verified, groqPricing, expected] of [
    ['true', listing, 'groq'],
    ['false', listing, 'gemini'],
    ['true', { ...listing, request: '0.01' }, 'gemini'],
    ['true', { ...listing, extra: '1' }, 'gemini'],
    ['true', {}, 'gemini'],
  ]) {
    const h = setup({ env: { GROQ_FREE_ZDR_VERIFIED: verified }, router: [], cloud: false, groqPricing });
    await h.ai('chat')('test');
    assert.deepEqual(h.order(), [expected]);
  }
});

test('rejects placeholders and preserves original kana when the model changes spelling inside ruby', async () => {
  const schema = {
    type: 'object',
    properties: { corrected_text: { type: 'string' }, content_furigana: { type: 'string' } },
  };
  const h = setup({
    replies: [
      success(JSON.stringify({ corrected_text: 'Corrected text not needed', content_furigana: 'missing' })),
      success(JSON.stringify({ corrected_text: 'よかった。', content_furigana: '[良](よ)かった。' })),
    ],
  });
  const result = await h.ai('diary')('sample', schema, undefined, undefined, 'よかった。');
  assert.equal(JSON.parse(result).content_furigana, 'よかった。');
  assert.deepEqual(h.order(), ['groq', 'openrouter']);
});

test('normalizes duplicated ruby in vocabulary details', async () => {
  const schema = { type: 'array', items: { type: 'object', properties: { ruby: { type: 'string' } } } };
  const h = setup({ replies: [success('{"items":[{"ruby":"散[散](さん)歩[歩](ぽ)"}]}')] });
  const result = await h.ai('enrichment')('sample', schema);
  assert.equal(JSON.parse(result)[0].ruby, '[散](さん)[歩](ぽ)');
});

test('direct stateless Cloudflare calls never retain diary content in metrics, errors or logs', async (t) => {
  const logs = [];
  for (const method of ['info', 'error', 'warn'])
    t.mock.method(console, method, (...args) => logs.push(args));
  const prompt = 'SENSITIVE_DIARY_MARKER';
  const output = 'PRIVATE_RESPONSE_MARKER';
  const h = setup({
    router: [],
    groq: [],
    env: { GEMINI_ZDR_VERIFIED: 'false' },
    replies: [success(output), json({ error: { message: prompt + output } }, 503)],
  });
  const ask = () => h.ai('diary')(prompt, undefined, undefined, 'account');
  assert.equal(await ask(), output);
  await assert.rejects(ask(), { message: 'AI temporarily unavailable' });
  assert.equal(h.calls.length, 2);
  for (const call of h.calls) {
    assert.equal(
      call.url,
      'https://api.cloudflare.com/client/v4/accounts/' + 'a'.repeat(32) + '/ai/v1/chat/completions',
    );
    assert.equal(call.cache, 'no-store');
    assert.equal(call.redirect, 'error');
    assert.deepEqual(Object.keys(call.body).sort(), ['max_tokens', 'messages', 'model']);
    assert.deepEqual(Object.keys(call.headers).sort(), ['Authorization', 'Content-Type']);
  }
  assert.doesNotMatch(
    JSON.stringify([logs, h.events, h.urls]),
    /SENSITIVE_DIARY_MARKER|PRIVATE_RESPONSE_MARKER|cf-secret/,
  );
});

test('an existing Gemini credential alone cannot enable paid calls', async () => {
  const h = setup({
    router: [],
    cloud: false,
    groq: [],
    env: { GEMINI_PAID_VERIFIED: undefined, GEMINI_ZDR_VERIFIED: undefined },
  });
  await assert.rejects(h.ai('diary')('sensitive'), { status: 503 });
  assert.deepEqual(h.calls, []);
});

import {
  canonicalRuby,
  correctionPrompt,
  correctionSchema,
  correctionSystem,
} from '../supabase/functions/gemini-agent/diary-prompts.ts';

const longOriginal = '今日は部屋で日本語の小説を読みました。'.repeat(48);
const annotatedLong = longOriginal.replaceAll('部屋', '[部屋](へや)');
const fullCorrection = {
  corrected_text: longOriginal,
  content_furigana: annotatedLong,
  corrected_content_furigana: '',
  spelling_feedback: [],
  recommendations: [],
};
const singleCopy = { corrected_content_furigana: annotatedLong, spelling_feedback: [], recommendations: [] };
function longDiary(h) {
  return h.ai('diary')(
    correctionPrompt(longOriginal, 'ko'),
    correctionSchema,
    correctionSystem,
    undefined,
    longOriginal,
  );
}
function groqOnly(replies) {
  return setup({
    router: [],
    cloud: false,
    groq: ['120b', '20b'],
    env: { GEMINI_ZDR_VERIFIED: 'false' },
    replies,
  });
}

test('long Japanese diary keeps output headroom and reserves one full Groq minute', async () => {
  const h = groqOnly([success(JSON.stringify(singleCopy))]);
  assert.ok(longOriginal.length > 900 && longOriginal.length <= 1000);
  assert.deepEqual(JSON.parse(await longDiary(h)), fullCorrection);
  assert.equal(h.calls[0].body.max_tokens, 6000);
  assert.equal(h.events[0].reserved, 8000);
  assert.equal(h.calls[0].body.response_format.type, 'json_schema');
  assert.equal(h.calls[0].body.reasoning_effort, undefined);
});

for (const code of ['json_validate_failed', 'unknown-sensitive-data']) {
  test('400 is recovered on another free model with local schema validation ' + code, async (t) => {
    const logs = [];
    t.mock.method(console, 'info', (...args) => logs.push(...args));
    const h = groqOnly([
      json({ error: { code, message: 'secret diary', failed_generation: 'private text' } }, 400),
      success(JSON.stringify(singleCopy)),
    ]);
    assert.deepEqual(JSON.parse(await longDiary(h)), fullCorrection);
    assert.deepEqual(
      h.calls.map((c) => c.body.model),
      ['openai/gpt-oss-120b', 'openai/gpt-oss-20b'],
    );
    assert.equal(h.calls[1].body.response_format.type, 'json_object');
    assert.match(h.calls[1].body.messages[0].content, /corrected_content_furigana/);
    assert.equal(h.calls[1].body.messages[1].content, h.calls[0].body.messages[1].content);
    assert.equal(h.events[0].kind, code === 'json_validate_failed' ? 'groq_json' : 'groq_400');
    assert.match(h.events[0].target, /^diary@/);
    assert.doesNotMatch(
      JSON.stringify([logs, h.events]),
      /secret diary|private text|unknown-sensitive-data|小説/,
    );
  });
}

test('400 recovery never accepts incomplete output or starts an extra inference', async () => {
  const h = groqOnly([
    json({ error: { code: 'json_validate_failed' } }, 400),
    success('{"corrected_text":"日本語"}'),
  ]);
  await assert.rejects(longDiary(h), { status: 503 });
  assert.deepEqual(
    h.events.map((e) => e.status),
    [400, 422],
  );
});
test('Groq policy refusal in HTTP 400 is terminal', async () => {
  const h = groqOnly([json({ error: { code: 'content_policy_violation' } }, 400)]);
  await assert.rejects(longDiary(h), { status: 503 });
  assert.deepEqual(
    h.events.map((e) => e.kind),
    ['filtered'],
  );
});

test('a long request validates JSON object mode on its only available model', async () => {
  const ruby = longOriginal.replaceAll('部屋', '[部屋](へや)').replace('読みました', '[読](よ)んだ');
  const note = { original: '読みました', corrected: '読んだ', reason: '文体' };
  const h = setup({
    router: [],
    cloud: false,
    replies: [
      success(
        JSON.stringify({
          ...singleCopy,
          corrected_content_furigana: ruby,
          spelling_feedback: [{ ...note, extra: true }],
          corrected_text: '無効',
          extra: true,
        }),
      ),
    ],
  });
  const result = JSON.parse(await longDiary(h));
  assert.equal(h.calls.length, 1);
  assert.equal(h.calls[0].body.response_format.type, 'json_object');
  assert.doesNotMatch(h.calls[0].body.messages[0].content, /"corrected_text"/);
  assert.deepEqual(result, {
    ...fullCorrection,
    corrected_text: longOriginal.replace('読みました', '読んだ'),
    content_furigana: longOriginal.replaceAll('部屋', '[部屋](へや)'),
    corrected_content_furigana: ruby,
    spelling_feedback: [note],
  });
});
test('reject a truncated diary and invalid ruby even with valid JSON', async () => {
  const h = groqOnly(
    ['今日は。', longOriginal.replace('部屋', '[部屋](bad)')].map((text) =>
      success(JSON.stringify({ ...singleCopy, corrected_content_furigana: text })),
    ),
  );
  await assert.rejects(longDiary(h), { status: 503 });
  assert.deepEqual(
    h.events.map((e) => e.status),
    [422, 422],
  );
});
test('short entries request four fields and return the same five, even when unchanged', async () => {
  const original = '雨でした。';
  const h = groqOnly([
    success(
      JSON.stringify({
        content_furigana: '[雨](あめ)でした。',
        corrected_content_furigana: '',
        spelling_feedback: [],
        recommendations: [],
      }),
    ),
  ]);
  const output = JSON.parse(
    await h.ai('diary')(
      correctionPrompt(original, 'ja'),
      correctionSchema,
      correctionSystem,
      undefined,
      original,
    ),
  );
  const format = h.calls[0].body.response_format.json_schema;
  assert.equal(format.strict, true);
  assert.deepEqual(format.schema.required, correctionSchema.required.slice(1));
  assert.equal('corrected_text' in format.schema.properties, false);
  assert.deepEqual(Object.keys(output), correctionSchema.required);
  assert.equal(output.corrected_text, original);
  assert.equal(output.content_furigana, '[雨](あめ)でした。');
});

test('short entries preserve replaced kanji readings and retry an empty conflicting correction', async () => {
  const original = '写真を取った。';
  const payload = {
    content_furigana: '[写真](しゃしん)を[取](と)った。',
    corrected_content_furigana: '[写真](しゃしん)を[撮](と)った。',
    spelling_feedback: [{ original: '取った', corrected: '撮った', reason: '사진 촬영에는 撮る를 써요.' }],
    recommendations: [],
  };
  const h = setup({
    replies: [
      success(JSON.stringify({ ...payload, corrected_content_furigana: '' })),
      success(JSON.stringify(payload)),
    ],
  });
  const output = JSON.parse(
    await h.ai('diary')(
      correctionPrompt(original, 'ko'),
      correctionSchema,
      correctionSystem,
      undefined,
      original,
    ),
  );
  assert.deepEqual(output, { corrected_text: '写真を撮った。', ...payload });
  assert.equal(h.calls.length, 2);
});

test('synthetic reference corrections round-trip without a generated plain copy', async () => {
  const { cases } = JSON.parse(readFileSync('benchmark/diary/cases.json'));
  for (const { text, reference } of cases) {
    // Only mark the shared first word. This checks reconstruction, not model fluency.
    const word = ['昨日', '朝', '電車', '今日', '雨', '週末'].find((w) => text.startsWith(w));
    const reading = {
      昨日: 'きのう',
      朝: 'あさ',
      電車: 'でんしゃ',
      今日: 'きょう',
      雨: 'あめ',
      週末: 'しゅうまつ',
    }[word];
    assert.ok(reading);
    const mark = (s) => s.replace(word, '[' + word + '](' + reading + ')');
    const h = groqOnly([
      success(
        JSON.stringify({
          content_furigana: mark(text),
          corrected_content_furigana: text === reference ? '' : mark(reference),
          spelling_feedback: [{ original: text, corrected: reference, reason: '합성 테스트' }],
          recommendations: [],
        }),
      ),
    ]);
    const output = JSON.parse(
      await h.ai('diary')(correctionPrompt(text, 'ko'), correctionSchema, correctionSystem, undefined, text),
    );
    assert.equal(output.corrected_text, reference);
    assert.equal(output.content_furigana, mark(text));
    assert.equal(h.calls.length, 1);
  }
});

test('120B rejection then 20B at 6000 tokens never commits truncated JSON or requests a fourth model', async () => {
  const h = groqOnly([
    json({ error: { code: 'json_validate_failed' } }, 400),
    json({
      choices: [{ message: { content: JSON.stringify(singleCopy) }, finish_reason: 'length' }],
      usage: { prompt_tokens: 1165, completion_tokens: 6000 },
    }),
  ]);
  await assert.rejects(longDiary(h), { status: 503 });
  assert.deepEqual(
    h.events.map((e) => e.kind),
    ['groq_json', 'output_limit'],
  );
  assert.deepEqual(
    h.calls.map((c) => c.body.reasoning_effort),
    [undefined, 'low'],
  );
  assert.equal(h.events[1].output, 6000);
  assert.match(h.events[1].target, /^diary@/);
});
test('long correction after a length stop keeps full validation on a different free model', async () => {
  const h = groqOnly([
    json({ choices: [{ message: { content: '{"partial":' }, finish_reason: 'length' }] }),
    success(JSON.stringify(singleCopy)),
  ]);
  assert.deepEqual(JSON.parse(await longDiary(h)), fullCorrection);
  assert.equal(h.calls[1].body.reasoning_effort, 'low');
  assert.equal(h.calls[1].body.response_format.type, 'json_object');
  assert.deepEqual(
    h.events.map((e) => e.kind),
    ['output_limit', null],
  );
});
test('long correction uses bounded reasoning on its only remaining Groq attempt', async () => {
  const h = setup({ router: [], cloud: false, replies: [success(JSON.stringify(singleCopy))] });
  assert.deepEqual(JSON.parse(await longDiary(h)), fullCorrection);
  assert.equal(h.calls[0].body.reasoning_effort, 'low');
  assert.equal(h.calls[0].body.max_tokens, 6000);
  assert.equal(h.calls[0].body.response_format.type, 'json_object');
});

test('long Groq correction preserves mixed-script ruby and removes only markup from corrected text', async () => {
  const original =
    '昨日友達と公園に行きます。シャボン玉を見て、パン屋でパンを食べた。図書館で本を三冊を借りました。' +
    longOriginal.slice(0, 780);
  const corrected = original.replace('行きます', '行きました').replace('三冊を借り', '三冊借り');
  const annotated = corrected
    .replace('シャボン玉', '[シャボン玉](しゃぼんだま)')
    .replace('パン屋', '[パン屋](ぱんや)')
    .replace('食べた', '[食べた](たべた)');
  const wire = {
    ...singleCopy,
    corrected_content_furigana: annotated,
    spelling_feedback: [
      { original: '行きます', corrected: '行きました', reason: '過去形' },
      { original: '三冊を', corrected: '三冊', reason: '助詞' },
    ],
  };
  const h = setup({ router: [], cloud: false, groq: ['120b'], replies: [success(JSON.stringify(wire))] });
  const result = JSON.parse(
    await h.ai('diary')(
      correctionPrompt(original, 'ko'),
      correctionSchema,
      correctionSystem,
      undefined,
      original,
    ),
  );
  const expected = (text) =>
    text
      .replace('シャボン玉', 'シャボン[玉](だま)')
      .replace('パン屋', 'パン[屋](や)')
      .replace('食べた', '[食](た)べた');
  assert.deepEqual(result, {
    ...wire,
    corrected_text: corrected,
    content_furigana: expected(original),
    corrected_content_furigana: expected(corrected),
  });
  assert.equal(h.calls.length, 1);
  assert.equal(h.calls[0].body.response_format.type, 'json_object');
});
test('long correction diagnostic codes distinguish malformed output without disclosing response data', async () => {
  for (const [body, kind] of [
    ['{"private diary"', 'diary_json'],
    [{ ...singleCopy, corrected_content_furigana: '短い。' }, 'diary_short'],
    [{ ...singleCopy, corrected_content_furigana: longOriginal + '[部屋](private diary)' }, 'diary_ruby'],
    [{ ...singleCopy, spelling_feedback: [{ reason: 'private diary' }] }, 'diary_notes'],
    [{ ...singleCopy, corrected_content_furigana: null }, 'diary_text'],
  ]) {
    const h = setup({
      router: [],
      cloud: false,
      env: { GEMINI_ZDR_VERIFIED: 'false' },
      replies: [success(typeof body === 'string' ? body : JSON.stringify(body))],
    });
    await assert.rejects(longDiary(h), { status: 503 });
    assert.equal(h.events[0].kind, kind);
    assert.doesNotMatch(JSON.stringify(h.events), /private diary|部屋/);
  }
});

test('long diary with recommendations but no readings is retried and a real usage note survives', async () => {
  const usage = { original: '部屋で', corrected: '部屋で', reason: '동작이 일어나는 장소에 で를 씁니다.' };
  const h = groqOnly([
    success(
      JSON.stringify({
        ...singleCopy,
        corrected_content_furigana: longOriginal,
        recommendations: [{ type: 'word', word: '部屋', reading: 'へや', pos: 'noun' }],
      }),
    ),
    success(JSON.stringify({ ...singleCopy, spelling_feedback: [usage] })),
  ]);
  const result = JSON.parse(await longDiary(h));
  assert.deepEqual(
    h.events.map((e) => e.kind),
    ['diary_missing_ruby', null],
  );
  assert.deepEqual(result.spelling_feedback, [usage]);
  assert.equal(result.content_furigana, annotatedLong);
});
test('an edited diary needs an explanation and a valid reading even on the last attempt', async () => {
  const h = groqOnly([
    success(
      JSON.stringify({
        ...singleCopy,
        corrected_content_furigana: annotatedLong.replace('読みました', '読んだ'),
      }),
    ),
    success(JSON.stringify({ ...singleCopy, corrected_content_furigana: longOriginal })),
  ]);
  await assert.rejects(longDiary(h), { status: 503 });
  assert.deepEqual(
    h.events.map((e) => e.kind),
    ['diary_notes', 'diary_missing_ruby'],
  );
});

test('ruby canonicalization preserves spelling, prose and mixed-script readings', () => {
  for (const [wire, plain, expected] of [
    ['［今日］（キョウ）は[食べた](たべた)', '今日は食べた', '[今日](きょう)は[食](た)べた'],
    ['<ruby>学校<rt>ガッコウ</rt></ruby>', '学校', '[学校](がっこう)'],
    ['｜明日《あした》', '明日', '[明日](あした)'],
    ['今日は学校《がっこう》へ', '今日は学校へ', '今日は[学校](がっこう)へ'],
    ['学校[がっこう]', '学校', '[学校](がっこう)'],
    ['雨（あめ）', '雨', '[雨](あめ)'],
    ['雨（あめ）', '雨（あめ）', '雨（あめ）'],
    ['山[山](やま)', '山', '[山](やま)'],
    ['山[山](やま)', '山山', '山[山](やま)'],
    ['[行](イ)く', '行く', '[行](い)く'],
  ]) {
    const actual = canonicalRuby(wire, plain);
    assert.equal(actual, expected);
    assert.equal(canonicalRuby(actual, plain), actual);
    assert.equal(actual.replace(/\[([^\]]+)\]\([^)]+\)/gu, '$1'), plain);
  }
  for (const invalid of ['[学校](gakkou)', '[学校](がっこう', '<ruby>学校</ruby>', '[学校]()'])
    assert.throws(() => canonicalRuby(invalid), /diary_ruby/);
});

test('short correction normalizes notes, exact readings, recommendation aliases and duplicate keys', async () => {
  const note = { original: '[行](い)きます', corrected: '行きました', reason: '과거형입니다.' };
  const word = { word: '学校', reading: 'ガッコウ', type: 'word', pos: 'noun' };
  const h = setup({
    replies: [
      success(
        JSON.stringify({
          corrected_text: '学校に行きました。',
          content_furigana: '［学校］（ガッコウ）に行きます。',
          corrected_content_furigana: '学校《がっこう》に行きました。',
          spelling_feedback: [note, note],
          recommendations: [word, word],
          extra: 'unknown',
        }),
      ),
    ],
  });
  const original = '学校に行きます。';
  const result = JSON.parse(
    await h.ai('diary')(
      correctionPrompt(original, 'ko'),
      correctionSchema,
      correctionSystem,
      undefined,
      original,
    ),
  );
  assert.deepEqual(Object.keys(result), correctionSchema.required);
  assert.equal(result.content_furigana, '[学校](がっこう)に行きます。');
  assert.equal(result.corrected_content_furigana, '[学校](がっこう)に行きました。');
  assert.deepEqual(result.spelling_feedback, [{ ...note, original: '行きます' }]);
  assert.deepEqual(result.recommendations, [{ ...word, reading: 'がっこう' }]);
});

test('invalid optional suggestions cannot invalidate a complete correction', async () => {
  const h = groqOnly([
    success(
      JSON.stringify({
        ...singleCopy,
        recommendations: [
          { type: 'unexpected' },
          { type: 'word', word: '小説', reading: 'ショウセツ', pos: 'noun' },
        ],
      }),
    ),
  ]);
  assert.deepEqual(JSON.parse(await longDiary(h)), {
    ...fullCorrection,
    recommendations: [{ type: 'word', word: '小説', reading: 'しょうせつ', pos: 'noun' }],
  });
  assert.equal(h.calls.length, 1);
});

test('long diary falls back to a third free provider when both Groq models fail', async () => {
  const h = setup({ groq: ['120b', '20b'], replies: [down(), limit(), success(JSON.stringify(singleCopy))] });
  assert.deepEqual(JSON.parse(await longDiary(h)), fullCorrection);
  assert.deepEqual(h.order(), ['groq', 'groq', 'openrouter']);
  assert.equal(h.events.length, 3);
});

test('short diary removes model-added kana brackets without inventing an edit', async () => {
  const original = '今日は[ゆっくり]運動する。';
  const annotated = '[今日](きょう)は[ゆっくり][運動](うんどう)する。';
  const usage = { original: '運動する', corrected: '運動する', reason: '「する」를 붙여 동사로 씁니다.' };
  const h = groqOnly([
    success(
      JSON.stringify({
        corrected_text: '今日は[ゆっくり]運動[する]。',
        content_furigana: '[今日](きょう)は[ゆっくり][運動](うんどう)[する]。',
        corrected_content_furigana: '[今日](きょう)は[ゆっくり][運動](うんどう)［する］。',
        spelling_feedback: [
          { original: 'する', corrected: '[する]', reason: '불필요한 변경' },
          { ...usage, original: '運動[する]', corrected: '運動[する]' },
        ],
        recommendations: [],
      }),
    ),
  ]);
  const output = JSON.parse(
    await h.ai('diary')(
      correctionPrompt(original, 'ko'),
      correctionSchema,
      correctionSystem,
      undefined,
      original,
    ),
  );
  assert.equal(output.corrected_text, original);
  assert.equal(output.content_furigana, annotated);
  assert.equal(output.corrected_content_furigana, '');
  assert.deepEqual(output.spelling_feedback, [usage]);
  assert.equal(h.calls.length, 1);
});

test('long diary strips stray kana brackets and keeps real edits and readings', async () => {
  const original = '今日は少しずつ運動する。'.repeat(50).replace('運動する', '散歩ををする');
  const corrected = original.replace('散歩ををする', '散歩をする');
  const real = { original: '散歩ををする', corrected: '散歩をする', reason: '중복 조사 삭제' };
  const h = groqOnly([
    success(
      JSON.stringify({
        corrected_content_furigana: corrected.replace('散歩', '[散歩](さんぽ)').replaceAll('する', '[する]'),
        spelling_feedback: [
          { ...real, corrected: '散歩を[する]' },
          { original: 'する', corrected: '［する］', reason: '불필요한 변경' },
        ],
        recommendations: [],
      }),
    ),
  ]);
  const output = JSON.parse(
    await h.ai('diary')(
      correctionPrompt(original, 'ko'),
      correctionSchema,
      correctionSystem,
      undefined,
      original,
    ),
  );
  assert.equal(output.corrected_text, corrected);
  assert.equal(output.corrected_content_furigana, corrected.replace('散歩', '[散歩](さんぽ)'));
  assert.deepEqual(output.spelling_feedback, [real]);
  assert.equal(h.calls.length, 1);
});

test('long correction recovers numeric and HTML ruby after Groq JSON rejection without using a third slot', async () => {
  const original = '12月に３回散歩しました。' + longOriginal.slice(0, 869);
  assert.equal(original.length, 882);
  const annotated =
    '[12月](じゅうにがつ)に［ ３回 ］（サンカイ）<ruby><rb>散歩</rb><rp>（</rp><rt>さんぽ</rt><rp>）</rp></ruby>しました。' +
    original.slice(13);
  const h = setup({
    groq: ['120b', '20b'],
    replies: [
      json({ error: { code: 'json_validate_failed' } }, 400),
      success(JSON.stringify({ ...singleCopy, corrected_content_furigana: annotated })),
      limit(),
    ],
  });
  const output = JSON.parse(
    await h.ai('diary')(
      correctionPrompt(original, 'ko'),
      correctionSchema,
      correctionSystem,
      undefined,
      original,
    ),
  );
  assert.equal(output.corrected_text, original);
  assert.ok(output.content_furigana.startsWith('[12月](じゅうにがつ)に[３回](さんかい)[散歩](さんぽ)'));
  assert.deepEqual(h.order(), ['groq', 'groq']);
  const strict = h.calls[0].body.response_format.json_schema;
  assert.equal(strict.strict, true);
  assert.equal(strict.schema.additionalProperties, false);
  assert.deepEqual(strict.schema.required, [
    'corrected_content_furigana',
    'spelling_feedback',
    'recommendations',
  ]);
  assert.equal(h.calls[1].body.response_format.type, 'json_object');
});

test('JSON rejection, unusable readings and OpenRouter rate limit cannot commit bad data', async () => {
  const h = setup({
    groq: ['120b', '20b'],
    replies: [
      json({ error: { code: 'json_validate_failed' } }, 400),
      success(
        JSON.stringify({
          ...singleCopy,
          corrected_content_furigana: longOriginal.replace('部屋', '[部屋](invalid)'),
        }),
      ),
      json({ error: { message: 'rate limit' } }, 429),
    ],
  });
  await assert.rejects(longDiary(h), { status: 503 });
  assert.deepEqual(h.order(), ['groq', 'groq', 'openrouter']);
  assert.deepEqual(
    h.events.map((e) => e.kind),
    ['groq_json', 'diary_ruby', 'rate_limit'],
  );
});

test('insertion and deletion explanations are preserved when context is provably unique', async (t) => {
  const logs = [];
  t.mock.method(console, 'info', (...args) => logs.push(...args));
  for (const [before, after, from, to] of [
    ['駅行った。', '駅に行った。', '', 'に'],
    ['駅へに行った。', '駅へ行った。', 'に', ''],
  ]) {
    const original = before + longOriginal;
    const result = after + longOriginal;
    const h = groqOnly([
      success(
        JSON.stringify({
          ...singleCopy,
          corrected_content_furigana: after.replace('駅', '[駅](えき)') + annotatedLong,
          spelling_feedback: [
            { reason: 'private malformed' },
            { original: from, corrected: to, reason: 'private valid' },
          ],
        }),
      ),
    ]);
    const output = JSON.parse(
      await h.ai('diary')(
        correctionPrompt(original, 'ko'),
        correctionSchema,
        correctionSystem,
        undefined,
        original,
      ),
    );
    assert.equal(output.corrected_text, result);
    assert.equal(output.spelling_feedback.length, 1);
    const note = output.spelling_feedback[0];
    assert.equal(note.reason, 'private valid');
    assert.equal(original.replace(note.original, note.corrected), result);
    assert.equal(h.calls.length, 1);
  }
  const events = logs.map((x) => JSON.parse(x)).filter((e) => e.event === 'ai_attempt');
  assert.equal(events.length, 2);
  assert.deepEqual(events[0].validation, {
    received: 2,
    structured: 1,
    contextualized: 1,
    changed: true,
    retained: 1,
  });
  assert.doesNotMatch(JSON.stringify(logs), /private|小説|駅|secret/);
});

test('notes failures distinguish missing, malformed, empty, blank and unchanged without logging text', async (t) => {
  const logs = [];
  t.mock.method(console, 'info', (...args) => logs.push(...args));
  for (const [notes, failure] of [
    [undefined, 'missing'],
    [[{ reason: 'private' }], 'malformed'],
    [[], 'empty'],
    [[{ original: '読みました', corrected: '読んだ', reason: '' }], 'blank'],
    [[{ original: '小説', corrected: '小説', reason: 'private' }], 'no_edit'],
  ]) {
    const h = groqOnly([
      success(
        JSON.stringify({
          ...singleCopy,
          corrected_content_furigana: annotatedLong.replace('読みました', '読んだ'),
          spelling_feedback: notes,
        }),
      ),
      success(JSON.stringify(singleCopy)),
    ]);
    assert.deepEqual(JSON.parse(await longDiary(h)), fullCorrection);
    const last = logs
      .map((x) => JSON.parse(x))
      .filter((e) => e.kind === 'diary_notes')
      .at(-1);
    assert.equal(last.validation.noteFailure, failure);
    assert.equal(last.status, 422);
    assert.equal(last.httpStatus, 200);
    assert.equal(last.attempt, 1);
  }
  assert.doesNotMatch(JSON.stringify(logs), /private|小説|読んだ|secret/);
});

test('task cooldown is logged, honored and reset by the next successful correction', async (t) => {
  const logs = [];
  t.mock.method(console, 'info', (...args) => logs.push(...args));
  let now = Date.now();
  t.mock.method(Date, 'now', () => now);
  const invalid = {
    ...singleCopy,
    corrected_content_furigana: annotatedLong.replace('読みました', '読んだ'),
  };
  const h = setup({
    router: [],
    cloud: false,
    env: { GEMINI_ZDR_VERIFIED: 'false' },
    replies: [invalid, singleCopy, invalid].map((value) => success(JSON.stringify(value))),
  });
  await assert.rejects(longDiary(h), { status: 503 });
  const wait = t.mock.method(globalThis, 'setTimeout', (fn, ms) => {
    assert.equal(ms, 15000);
    assert.equal(h.calls.length, 1);
    now += ms;
    fn();
  });
  const start = now;
  assert.deepEqual(JSON.parse(await longDiary(h)), fullCorrection);
  assert.equal(wait.mock.callCount(), 1);
  wait.mock.restore();
  const skipped = logs.map((x) => JSON.parse(x)).find((e) => e.event === 'ai_cooldown');
  assert.equal(skipped.scope, 'task');
  assert.equal(Date.parse(skipped.until), start + 15000);
  await assert.rejects(longDiary(h), { status: 503 });
  assert.deepEqual(
    h.events.map((e) => e.seconds),
    [15, 0, 15],
  );
});

test('long diary uses recovery mode on the sole ready Groq when all backups are cooling', async () => {
  const health = ['diary@groq:openai/gpt-oss-120b', '@account', '@cloudflare'].map((model) => ({
    model,
    last_status: 400,
    streak: 2,
    last_used: new Date().toISOString(),
    retry_at: new Date(Date.now() + 60000).toISOString(),
  }));
  const h = setup({
    health,
    groq: ['120b', '20b'],
    env: { GEMINI_ZDR_VERIFIED: 'false' },
    replies: [success(JSON.stringify(singleCopy))],
  });
  assert.deepEqual(JSON.parse(await longDiary(h)), fullCorrection);
  assert.deepEqual(h.order(), ['groq']);
  assert.equal(h.calls[0].body.model, 'openai/gpt-oss-20b');
  assert.equal(h.calls[0].body.response_format.type, 'json_object');
  assert.equal(h.events[0].jsonModeFallback, true);
  assert.match(h.calls[0].body.messages[0].content, /corrected_content_furigana/);
});

test('recovered Groq remembers task rejection across workers and restores strict mode after success', async () => {
  const health = [
    {
      model: 'diary@groq:openai/gpt-oss-120b',
      last_status: 400,
      streak: 2,
      last_used: new Date(Date.now() - 60000).toISOString(),
      retry_at: new Date(Date.now() - 30000).toISOString(),
    },
  ];
  const h = setup({
    health,
    groq: ['120b', '20b'],
    replies: [success(JSON.stringify(singleCopy)), success(JSON.stringify(singleCopy))],
  });
  assert.deepEqual(JSON.parse(await longDiary(h)), fullCorrection);
  assert.deepEqual(JSON.parse(await longDiary(h)), fullCorrection);
  assert.deepEqual(
    h.calls.map((x) => x.body.response_format.type),
    ['json_object', 'json_schema'],
  );
  assert.deepEqual(
    h.calls.map((x) => x.body.reasoning_effort),
    ['low', undefined],
  );
});

const recoveryCase = JSON.parse(readFileSync('benchmark/diary/recovery.json'));
const usageNote = { original: '公園', corrected: '公園', reason: '산책 장소입니다.' };
const rubyFixture = (value) =>
  value.replaceAll('写真', '[写真](しゃしん)').replaceAll('公園', '[公園](こうえん)');
const rejectedDraft = {
  ...singleCopy,
  corrected_content_furigana: rubyFixture(recoveryCase.reference),
  spelling_feedback: [usageNote],
};
const edits = [
  { original: '公園に行きます', corrected: '公園に行きました', reason: '어제 일이라 과거형을 사용해요.' },
  { original: '本を三冊を借りました', corrected: '本を三冊借りました', reason: '수량 뒤의 조사를 생략해요.' },
];
const attempt = (data) => success(JSON.stringify(data));
const run882 = async (h) =>
  JSON.parse(
    await h.ai('diary')(
      correctionPrompt(recoveryCase.text, 'ko'),
      correctionSchema,
      correctionSystem,
      undefined,
      recoveryCase.text,
    ),
  );
test('882 characters: unexplained rewrite and plain unchanged review recover before a third 429', async (t) => {
  const logs = [];
  t.mock.method(console, 'info', (...args) => logs.push(...args));
  const h = setup({
    groq: ['120b', '20b'],
    replies: [
      attempt(rejectedDraft),
      attempt({
        ...singleCopy,
        corrected_content_furigana: recoveryCase.text,
        spelling_feedback: [
          usageNote,
          { original: '写真', corrected: '写真', reason: '사진이라는 뜻이에요.' },
        ],
      }),
      limit(),
    ],
  });
  const result = await run882(h);
  assert.equal(result.corrected_text, recoveryCase.text);
  assert.equal(result.corrected_content_furigana, '');
  assert.match(result.content_furigana, /\[写真\]\(しゃしん\)/u);
  assert.equal(result.spelling_feedback.length, 2);
  assert.deepEqual(
    h.events.map((e) => e.status),
    [422, 200],
  );
  assert.doesNotMatch(
    JSON.stringify(h.calls[1].body),
    /corrected_content_furigana|公園に行きました|산책 장소/,
  );
  assert.equal(logs.map((x) => JSON.parse(x)).at(-1).validation.reusedReadings, true);
  assert.doesNotMatch(JSON.stringify([logs, h.events]), /公園|사진|산책|しゃしん/);
});
test('882 characters: independent edits are applied to source, never the unexplained rewrite', async () => {
  const h = groqOnly([
    attempt({
      ...rejectedDraft,
      corrected_content_furigana: rejectedDraft.corrected_content_furigana.replace('散歩', '運動'),
    }),
    attempt({ spelling_feedback: edits.slice().reverse() }),
  ]);
  const output = await run882(h);
  assert.equal(output.corrected_text, recoveryCase.reference);
  assert.equal(output.spelling_feedback.length, 2);
  assert.match(output.corrected_content_furigana, /\[写真\]\(しゃしん\)/u);
  assert.equal(
    output.corrected_content_furigana.replace(/\[([^\]]+)\]\([^)]+\)/gu, '$1'),
    recoveryCase.reference,
  );
  assert.equal(output.content_furigana.replace(/\[([^\]]+)\]\([^)]+\)/gu, '$1'), recoveryCase.text);
});
test('review rejects ambiguous, missing, overlapping, blank or absent evidence and unsafe markup', async () => {
  for (const notes of [
    [],
    [{ ...usageNote, corrected: '駅' }],
    [{ ...usageNote, original: '未記載', corrected: '未記載' }],
    [edits[0], { ...edits[0], original: '行きます' }],
    [{ ...edits[0], reason: '' }],
    [{ ...edits[0], corrected: '[駅](えき)' }],
  ]) {
    const h = groqOnly([attempt(rejectedDraft), attempt({ spelling_feedback: notes })]);
    await assert.rejects(run882(h), { status: 503 });
    assert.equal(h.calls.length, 2);
  }
});

test('review drops unsupported-language edits together with their explanation', async () => {
  const mixed = { ...edits[0], original: '旅行の本', corrected: '本', reason: 'Unneeded change' };
  const h = groqOnly([attempt(rejectedDraft), attempt({ spelling_feedback: [...edits, mixed] })]);
  const result = await run882(h);
  assert.equal(result.corrected_text, recoveryCase.reference);
  assert.deepEqual(result.spelling_feedback, edits);
  const wrong = groqOnly([attempt(rejectedDraft), attempt({ spelling_feedback: [mixed, usageNote] })]);
  await assert.rejects(run882(wrong), { status: 503 });
});
test('plain kanji with grounded notes recover through one bounded dictionary lookup', async (t) => {
  const logs = [];
  t.mock.method(console, 'info', (...args) => logs.push(...args));
  let calls = 0;
  const h = setup({
    readingLookup: async (words) => {
      calls++;
      assert.ok(words.length <= 40 && words.every((w) => /^[\p{Script=Han}々]{2,6}$/u.test(w)));
      assert.ok(words.includes('公園'));
      return [
        { word: '公園', reading: 'コウエン' },
        { word: '公園', reading: 'こうえん' },
        { word: '昨日', reading: 'きのう' },
        { word: '昨日', reading: 'さくじつ' },
        { word: '写真', reading: 'invalid' },
        { word: '図書館', reading: 'としょかん' },
      ];
    },
    replies: [
      attempt({
        ...singleCopy,
        corrected_content_furigana: recoveryCase.reference,
        spelling_feedback: edits,
      }),
    ],
  });
  const result = await run882(h);
  assert.equal(calls, 1);
  assert.equal(h.calls.length, 1);
  assert.equal(result.corrected_text, recoveryCase.reference);
  assert.match(result.corrected_content_furigana, /昨日友達と\[公園\]\(こうえん\)/);
  assert.doesNotMatch(result.corrected_content_furigana, /\[写真\]|\[昨日\]/);
  assert.equal(logs.map((x) => JSON.parse(x)).at(-1).validation.dictionaryRuby, true);
  assert.doesNotMatch(JSON.stringify([logs, h.events]), /公園|さくじつ|写真|図書館/);
});
test('unavailable or ambiguous dictionary fails closed without repeated lookups or ungrounded notes', async () => {
  for (const error of [true, false]) {
    let count = 0;
    const item = {
      ...singleCopy,
      corrected_content_furigana: recoveryCase.text,
      spelling_feedback: [usageNote],
    };
    const h = setup({
      groq: ['120b', '20b'],
      router: [],
      cloud: false,
      env: { GEMINI_ZDR_VERIFIED: 'false' },
      readingLookup: async () => {
        count++;
        if (error) throw Error('private');
        return [
          { word: '公園', reading: 'こうえん' },
          { word: '公園', reading: 'べつ' },
        ];
      },
      replies: [attempt(item), attempt(item)],
    });
    await assert.rejects(run882(h), { status: 503 });
    assert.equal(count, 1);
    assert.equal(h.events.length, 2);
  }
  let calls = 0;
  const h = setup({
    readingLookup: async () => {
      calls++;
      return [];
    },
    replies: [
      attempt({
        ...singleCopy,
        corrected_content_furigana: recoveryCase.text,
        spelling_feedback: [{ ...usageNote, original: '存在しない', corrected: '存在しない' }],
      }),
      attempt({ ...rejectedDraft, spelling_feedback: edits }),
    ],
  });
  await run882(h);
  assert.equal(calls, 0);
});
test('a cooldown extended by another worker is rechecked once without duplicate inference', async (t) => {
  let now = Date.now();
  t.mock.method(Date, 'now', () => now);
  const health = [
    {
      model: '@groq',
      last_used: new Date(now).toISOString(),
      retry_at: new Date(now + 5000).toISOString(),
      streak: 1,
    },
  ];
  const wait = t.mock.method(globalThis, 'setTimeout', (fn, ms) => {
    now += ms;
    health[0] = {
      ...health[0],
      last_used: new Date(now).toISOString(),
      retry_at: new Date(now + 5000).toISOString(),
    };
    fn();
  });
  const h = setup({ health, router: [], cloud: false, env: { GEMINI_ZDR_VERIFIED: 'false' } });
  await assert.rejects(longDiary(h), { status: 503 });
  assert.equal(wait.mock.callCount(), 1);
  assert.equal(h.calls.length, 0);
});

test('partial ruby repairs bare kanji, okurigana and mixed-width brackets with one dictionary POST', async (t) => {
  const logs = [];
  t.mock.method(console, 'info', (...args) => logs.push(...args));
  const original = '[題名] 今日、駅で本を読みました。学校に行った後、食べた。';
  const marked = '[題名] [今日](きょう)、[駅]で[本]を[読]みました。［学校］に[行]った後、[食べ]た。';
  const annotated =
    '[題名] [今日](きょう)、[駅](えき)で[本](ほん)を[読](よ)みました。[学校](がっこう)に行った後、[食](た)べた。';
  let calls = 0;
  const h = setup({
    readingLookup: async (keys) => {
      calls++;
      assert.ok(keys.length <= 40);
      assert.ok(!keys.includes('題名') && !keys.includes('今日') && !keys.includes('行く'));
      const entries = { 駅: 'えき', 本: 'ほん', 読む: 'よむ', 学校: 'がっこう', 食べる: 'たべる' };
      return keys.filter((word) => entries[word]).map((word) => ({ word, reading: entries[word] }));
    },
    replies: [
      attempt({
        content_furigana: marked,
        corrected_content_furigana: marked,
        spelling_feedback: [
          { original: '学校', corrected: '[学校]', reason: 'fake edit' },
          { original: '本', corrected: '本', reason: '[本]의 쓰임' },
        ],
      }),
    ],
  });
  const output = JSON.parse(
    await h.ai('diary')(
      correctionPrompt(original, 'ko'),
      correctionSchema,
      correctionSystem,
      undefined,
      original,
    ),
  );
  assert.equal(calls, 1);
  assert.equal(output.corrected_text, original);
  assert.equal(output.content_furigana, annotated);
  assert.equal(output.corrected_content_furigana, '');
  assert.deepEqual(output.spelling_feedback, [{ original: '本', corrected: '本', reason: '本의 쓰임' }]);
  assert.equal(h.calls.length, 1);
  const log = logs.map((x) => JSON.parse(x)).at(-1);
  assert.equal(log.validation.bareKanji, 12);
  assert.equal(log.validation.filledKanji, 10);
  assert.doesNotMatch(JSON.stringify([logs, h.events]), /今日|学校|がっこう|題名/);
});

test('54 orphan kanji spans cannot become edits or survive a failed optional lookup', async () => {
  const original = '[予定] 今日、公園で散歩してから家に帰った。'.repeat(27);
  const annotated = '[予定] [今日](きょう)、[公園]で［散歩］してから家に帰った。'.repeat(27);
  const fixed = '[予定] [今日](きょう)、公園で散歩してから家に帰った。'.repeat(27);
  const h = setup({
    readingLookup: async () => {
      throw Error('unavailable');
    },
    replies: [
      attempt({
        ...singleCopy,
        corrected_content_furigana: annotated,
        spelling_feedback: [{ original: '散歩', corrected: '[散歩]', reason: 'fake' }],
      }),
    ],
  });
  const result = JSON.parse(
    await h.ai('diary')(
      correctionPrompt(original, 'ko'),
      correctionSchema,
      correctionSystem,
      undefined,
      original,
    ),
  );
  assert.equal(result.corrected_text, original);
  assert.equal(result.content_furigana, fixed);
  assert.deepEqual(result.spelling_feedback, []);
  assert.equal(h.calls.length, 1);
});
test('orphan repair rejects conflicting readings and preserves author marks, existing readings and numbers', async () => {
  const { repairDiaryBrackets, canonicalDiaryRuby } =
    await import('../supabase/functions/gemini-agent/diary-prompts.ts');
  const source = '[見出し] [123] [abc] 生と雨と駅。';
  const [result] = (
    await repairDiaryBrackets(['[見出し] [123] [abc] [生]と[雨](あめ)と[駅]()。'], source, async () => [
      { word: '生', reading: 'なま' },
      { word: '生', reading: 'せい' },
      { word: '駅', reading: 'えき' },
    ])
  ).repaired;
  assert.equal(result, '[見出し] [123] [abc] 生と[雨](あめ)と[駅](えき)。');
  assert.equal(canonicalDiaryRuby('[食べる][𠮷]［漢字］[する]', '食べる𠮷漢字する'), '食べる𠮷漢字する');
  assert.equal(canonicalDiaryRuby('学校[がっこう]', '学校', '学校'), '[学校](がっこう)');
});
