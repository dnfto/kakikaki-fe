import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { setImmediate as flush } from 'node:timers/promises';
import { createAiProvider, newTrace } from '../supabase/functions/gemini-agent/ai-provider.ts';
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
  reserveHook,
  releaseHook,
  finishHook,
  selection,
  groqWindow,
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
    groqWindow,
    async load() {
      return health;
    },
    async recent() {
      return history;
    },
    async reserve(provider, model, task, tokens, reason) {
      if (reserveHook && !(await reserveHook(provider, model))) return null;
      if (deny.includes(provider)) return null;
      events.push({ provider, model, task, reserved: tokens, reason });
      return String(events.length - 1);
    },
    release: releaseHook,
    async finish(id, details) {
      if (finishHook) await finishHook(id, details);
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
      if (typeof reply === 'function') return reply(options.signal);
      if (reply instanceof Error) throw reply;
      return reply ?? (provider === 'gemini' ? paid() : success());
    },
    selection,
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
  reviewPrompt,
  singleCopyPrompt,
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
  assert.equal(h.calls[0].body.response_format.type, 'json_object');
  assert.match(h.calls[0].body.messages[0].content, /Match this JSON schema: /);
  assert.equal(h.calls[0].body.reasoning_effort, 'low');
  assert.equal(h.events[0].lowReasoning, true);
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
    const [large, small] = h.calls.map((c) => c.body.messages[1].content);
    assert.match(large, /each clause/);
    assert.match(small, /Never stop after a few examples/);
    for (const prompt of [large, small]) assert.ok(prompt.includes(JSON.stringify(longOriginal)));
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
test('all diary prompt variants ask for idiomatic edits and preserve natural alternatives', () => {
  for (const [locale, language] of [
    ['ko', '한국어'],
    ['ja', '日本語'],
    ['en', 'English'],
  ]) {
    const short = correctionPrompt('晴れた。', locale);
    const long = correctionPrompt(longOriginal, locale);
    for (const prompt of [
      short,
      long,
      singleCopyPrompt(long, longOriginal),
      singleCopyPrompt(long, longOriginal, language),
      reviewPrompt(short),
      reviewPrompt(long),
      reviewPrompt(long, true),
    ]) {
      assert.ok(prompt.includes(language));
      assert.match(prompt, /grammatically valid but awkward phrasing in spelling_feedback/);
      assert.match(prompt, /without calling it a grammar error/);
      assert.match(prompt, /Leave natural phrasing alone/);
      assert.match(prompt, /spelling_feedback: \[\]/);
      assert.doesNotMatch(prompt, /Skip correct sentences/);
    }
  }
});

test('a usage improvement alone is feedback, with natural neighboring text preserved', async () => {
  const original = '今日は友達と楽しい時間を持った。帰りにパンを買った。';
  const note = {
    original: '楽しい時間を持った',
    corrected: '楽しい時間を過ごした',
    reason: '친구와 즐겁게 시간을 보냈다는 뜻으로는 「時間を過ごす」가 더 자연스러워요.',
  };
  const source =
    '[今日](きょう)は[友達](ともだち)と[楽](たの)しい[時間](じかん)を[持](も)った。[帰](かえ)りにパンを[買](か)った。';
  const h = groqOnly([
    success(
      JSON.stringify({
        content_furigana: source,
        corrected_content_furigana: source.replace('[持](も)った', '[過](す)ごした'),
        spelling_feedback: [
          note,
          { original: 'パンを買った', corrected: 'パンを買った', reason: '자연스러워요.' },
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
  assert.equal(h.calls.length, 1);
  assert.equal(output.corrected_text, original.replace(note.original, note.corrected));
  assert.deepEqual(output.spelling_feedback, [note]);
  assert.equal(output.recommendations.length, 0);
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
    ['low', 'low'],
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

test('long diary with recommendations but no readings is retried and unchanged notes stay hidden', async () => {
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
  assert.deepEqual(result.spelling_feedback, []);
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
  assert.deepEqual(output.spelling_feedback, []);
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
  assert.equal(h.calls[0].body.response_format.type, 'json_object');
  const shape = JSON.parse(h.calls[0].body.messages[0].content.split('Match this JSON schema: ')[1]);
  assert.equal(shape.additionalProperties, false);
  assert.deepEqual(shape.properties.spelling_feedback.items.required, ['original', 'corrected', 'reason']);
  assert.deepEqual(shape.required, ['spelling_feedback', 'corrected_content_furigana', 'recommendations']);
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

test('long Groq wire format and primary reasoning stay stable after a task cooldown clears', async () => {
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
    ['json_object', 'json_object'],
  );
  assert.deepEqual(
    h.calls.map((x) => x.body.reasoning_effort),
    ['low', 'low'],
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
test('an explicit empty review keeps verified source readings without accepting a rewrite', async () => {
  const h = groqOnly([attempt(rejectedDraft), attempt({ spelling_feedback: [], recommendations: [] })]);
  const result = await run882(h);
  assert.deepEqual(
    h.events.map((e) => e.status),
    [422, 200],
  );
  assert.equal(result.corrected_text, recoveryCase.text);
  assert.match(result.content_furigana, /\[写真\]\(しゃしん\)/u);
  assert.deepEqual(result.spelling_feedback, []);
});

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
  assert.equal(result.spelling_feedback.length, 0);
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
    undefined,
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
  assert.deepEqual(output.spelling_feedback, []);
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

const groqJsonError = () =>
  json({ error: { code: 'json_validate_failed', failed_generation: 'private draft' } }, 400);

test('short JSON recovery still validates the second answer and stops after three free attempts', async (t) => {
  const logs = [];
  t.mock.method(console, 'info', (...args) => logs.push(...args));
  const original = '昨日、公園で散歩します。';
  const payload = {
    content_furigana: '[昨日](きのう)、[公園](こうえん)で[散歩](さんぽ)します。',
    corrected_content_furigana: '[昨日](きのう)、[公園](こうえん)で[散歩](さんぽ)しました。',
    spelling_feedback: [
      { original: '散歩します', corrected: '散歩しました', reason: '어제의 일은 과거형으로 써요.' },
    ],
    recommendations: [],
  };
  for (const [retry, failure] of [
    [success('{'), 'diary_json'],
    [attempt({ ...payload, spelling_feedback: [] }), 'diary_notes'],
    [attempt({ ...payload, corrected_content_furigana: '[昨日](bad)、公園で散歩しました。' }), 'diary_ruby'],
  ]) {
    const h = setup({ groq: ['120b', '20b'], replies: [groqJsonError(), retry, limit(), attempt(payload)] });
    await assert.rejects(
      h.ai('diary')(
        correctionPrompt(original, 'ko'),
        correctionSchema,
        correctionSystem,
        undefined,
        original,
      ),
      { status: 503 },
    );
    assert.deepEqual(h.order(), ['groq', 'groq', 'openrouter']);
    assert.deepEqual(
      h.events.map((e) => e.kind),
      ['groq_json', failure, 'daily_quota'],
    );
  }
  assert.doesNotMatch(JSON.stringify(logs), /private draft|公園|散歩|어제/);
});

test('a short correction can start on 20B and recover on 120B without discovering backups', async () => {
  const source = '写真を取った。';
  const payload = {
    content_furigana: '[写真](しゃしん)を[取](と)った。',
    corrected_content_furigana: '[写真](しゃしん)を[撮](と)った。',
    spelling_feedback: [{ original: '取った', corrected: '撮った', reason: '사진은 撮る를 써요.' }],
    recommendations: [],
  };
  const h = setup({
    groq: ['120b', '20b'],
    history: [healthyLarge],
    replies: [groqJsonError(), attempt(payload)],
  });
  const raw = await h.ai('diary')(
    correctionPrompt(source, 'ko'),
    correctionSchema,
    correctionSystem,
    undefined,
    source,
  );
  assert.deepEqual(JSON.parse(raw), { corrected_text: '写真を撮った。', ...payload });
  assert.deepEqual(
    h.calls.map((c) => c.body.model),
    ['openai/gpt-oss-20b', healthyLarge.model],
  );
  assert.equal(h.calls[0].body.response_format.type, 'json_schema');
  assert.equal(h.calls[1].body.response_format.type, 'json_object');
  assert.ok(h.urls.every((url) => url.startsWith('https://api.groq.com/')));
});

const fixtureReadings = async (words) =>
  ['公園', '写真', '散歩']
    .filter((word) => words.includes(word))
    .map((word) => ({
      word,
      reading: { 公園: 'こうえん', 写真: 'しゃしん', 散歩: 'さんぽ' }[word],
    }));

test('an exact clean echo gets verified readings without another model or invented feedback', async () => {
  const source = '公園でのんびりしました。';
  const h = setup({
    readingLookup: fixtureReadings,
    replies: [attempt({ content_furigana: source, corrected_content_furigana: '', spelling_feedback: [] })],
  });
  const raw = await h.ai('diary')(
    correctionPrompt(source, 'ko'),
    correctionSchema,
    correctionSystem,
    undefined,
    source,
  );
  const result = JSON.parse(raw);
  assert.equal(result.corrected_text, source);
  assert.equal(result.content_furigana, '[公園](こうえん)でのんびりしました。');
  assert.deepEqual(result.spelling_feedback, []);
  assert.equal(h.calls.length, 1);
  assert.match(h.calls[0].body.messages.at(-1).content, /N2 > N3 > N1 > N4 > N5/);
});
test('short recovery accepts explicit empty feedback, keeps edits grounded and leaves full backups usable', async () => {
  const source = '公園でのんびりしました。';
  const valid = { original: '公園で', corrected: '公園で', reason: '동작이 일어나는 장소예요.' };
  const annotated = '[公園](こうえん)でのんびりしました。';
  const full = {
    content_furigana: annotated,
    corrected_content_furigana: '',
    spelling_feedback: [valid],
    recommendations: [],
  };
  for (const [note, lookup] of [
    [valid, fixtureReadings],
    [null, fixtureReadings],
    [{ ...valid, original: '昨日', corrected: '明日' }, fixtureReadings],
    [{ ...valid, reason: 'Wrong language' }, fixtureReadings],
    [valid, async () => []],
  ]) {
    const review = lookup === fixtureReadings;
    const h = setup({
      groq: ['120b', '20b'],
      readingLookup: lookup,
      replies: [
        groqJsonError(),
        attempt(review ? { spelling_feedback: note ? [note] : [] } : full),
        attempt(full),
      ],
    });
    const raw = await h.ai('diary')(
      correctionPrompt(source, 'ko'),
      correctionSchema,
      correctionSystem,
      undefined,
      source,
    );
    assert.deepEqual(JSON.parse(raw), { ...full, corrected_text: source, spelling_feedback: [] });
    assert.equal(h.calls.length, !note || note === valid ? 2 : 3);
    assert.equal(h.calls[1].body.messages[0].content.includes('content_furigana'), !review);
    if (h.calls.length === 3) assert.equal(h.calls[2].provider, 'openrouter');
  }
});

test('882 characters: Groq 400 then echoed plain source with an actual edit recovers before 429', async (t) => {
  const logs = [];
  t.mock.method(console, 'info', (...args) => logs.push(...args));
  let lookups = 0;
  const h = setup({
    groq: ['120b', '20b'],
    readingLookup: async (keys) => {
      lookups++;
      assert.ok(keys.length <= 40);
      return fixtureReadings(keys);
    },
    replies: [
      groqJsonError(),
      attempt({ corrected_content_furigana: recoveryCase.text, spelling_feedback: [edits[0]] }),
      limit(),
    ],
  });
  const result = await run882(h);
  assert.equal(result.corrected_text, recoveryCase.text.replace(edits[0].original, edits[0].corrected));
  assert.deepEqual(result.spelling_feedback, [edits[0]]);
  assert.match(result.content_furigana, /\[公園\]\(こうえん\)/);
  assert.match(result.corrected_content_furigana, /\[散歩\]\(さんぽ\)/);
  assert.equal(lookups, 1);
  assert.deepEqual(h.order(), ['groq', 'groq']);
  assert.deepEqual(
    h.events.map((e) => e.status),
    [400, 200],
  );
  assert.doesNotMatch(JSON.stringify(h.calls[1].body), /corrected_content_furigana|private draft/);
  assert.doesNotMatch(JSON.stringify([logs, h.events]), /公園|しゃしん|과거형|private draft/);
});

test('dictionary-backed independent review accepts grounded edits only, even without a copied diary', async () => {
  for (const notes of [
    edits,
    [usageNote],
    [{ ...edits[0], original: '架空' }],
    [{ ...edits[0], reason: 'English only' }],
    [],
  ]) {
    const h = setup({
      groq: ['120b', '20b'],
      router: [],
      cloud: false,
      env: { GEMINI_ZDR_VERIFIED: 'false' },
      readingLookup: fixtureReadings,
      replies: [groqJsonError(), attempt({ spelling_feedback: notes })],
    });
    if (!notes.length || notes === edits || notes[0] === usageNote) {
      const result = await run882(h);
      assert.equal(result.corrected_text, notes === edits ? recoveryCase.reference : recoveryCase.text);
      assert.match(result.content_furigana, /\[散歩\]\(さんぽ\)/);
      assert.deepEqual(result.spelling_feedback, notes === edits ? edits : []);
    } else {
      await assert.rejects(run882(h), { status: 503 });
    }
    assert.equal(h.calls.length, 2);
  }
});

test('no trustworthy dictionary coverage keeps the complete annotated fallback contract', async () => {
  for (const readingLookup of [
    async () => [],
    async () => {
      throw Error('private');
    },
  ]) {
    const h = setup({
      groq: ['120b', '20b'],
      readingLookup,
      replies: [groqJsonError(), attempt({ ...rejectedDraft, spelling_feedback: edits })],
    });
    assert.equal((await run882(h)).corrected_text, recoveryCase.reference);
    assert.match(h.calls[1].body.messages[0].content, /corrected_content_furigana/);
  }
});

test('minute quota denial recovers on one untried free model without repeating a sent request', async (t) => {
  let now = Date.now();
  t.mock.method(Date, 'now', () => now);
  const deny = ['groq'];
  const waits = [];
  t.mock.method(globalThis, 'setTimeout', (fn, ms) => {
    waits.push(ms);
    now += ms;
    deny.length = 0;
    fn();
  });
  const h = setup({
    deny,
    cloud: false,
    env: { GEMINI_ZDR_VERIFIED: 'false' },
    groqWindow: async (models) => {
      assert.deepEqual(models, ['openai/gpt-oss-20b']);
      return [{ model: models[0], wait_ms: 57000 }];
    },
    replies: [limit(), attempt(singleCopy)],
  });
  assert.deepEqual(JSON.parse(await longDiary(h)), fullCorrection);
  assert.deepEqual(waits, [57250]);
  assert.deepEqual(h.order(), ['openrouter', 'groq']);
  assert.equal(h.events[1].reserved, 8000);
});

test('quota recovery honors daily exhaustion, reservation races and explicit deadlines', async (t) => {
  let now = Date.now();
  t.mock.method(Date, 'now', () => now);
  const waits = [];
  t.mock.method(globalThis, 'setTimeout', (fn, ms) => {
    waits.push(ms);
    now += ms;
    fn();
  });
  for (const mode of ['daily', 'race', 'budget', 'error']) {
    let probes = 0;
    const h = setup({
      deny: ['groq'],
      router: [],
      cloud: false,
      env: { GEMINI_ZDR_VERIFIED: 'false' },
      groqWindow: async ([model]) => {
        probes++;
        if (mode === 'error') throw Error('offline');
        return mode === 'daily' ? [] : [{ model, wait_ms: 39500 }];
      },
    });
    await assert.rejects(
      h.ai('diary')(
        correctionPrompt(longOriginal, 'ko'),
        correctionSchema,
        correctionSystem,
        undefined,
        longOriginal,
        undefined,
        mode === 'budget' ? 7000 : undefined,
      ),
      { status: 503 },
    );
    assert.equal(probes, 1);
    assert.deepEqual(h.order(), []);
  }
  assert.deepEqual(waits, [39750]);
});

test('recovery never extends three attempts or retries filtered responses', async () => {
  for (const refusal of [false, true]) {
    let probes = 0;
    const h = setup({
      deny: ['groq'],
      router: ['a', 'b', 'c'],
      cloud: false,
      env: { GEMINI_ZDR_VERIFIED: 'false' },
      groqWindow: async () => {
        probes++;
        return [];
      },
      replies: refusal
        ? [json({ choices: [{ message: { content: 'blocked' }, finish_reason: 'content_filter' }] })]
        : [down(), down(), down()],
    });
    await assert.rejects(longDiary(h), { status: 503 });
    assert.equal(probes, 0);
    assert.equal(h.calls.length, refusal ? 1 : 3);
  }
});

test('after dictionary preparation a returned plain correction must match the exact edits', async () => {
  for (const extra of ['', '別の文。']) {
    const h = setup({
      groq: ['120b', '20b'],
      router: [],
      cloud: false,
      env: { GEMINI_ZDR_VERIFIED: 'false' },
      readingLookup: fixtureReadings,
      replies: [
        groqJsonError(),
        attempt({
          corrected_content_furigana: recoveryCase.reference + extra,
          spelling_feedback: edits,
        }),
      ],
    });
    if (extra) await assert.rejects(run882(h), { status: 503 });
    else assert.equal((await run882(h)).corrected_text, recoveryCase.reference);
  }
});

test('long diary disagreement checks one available free model and retains grounded corrections', async (t) => {
  const logs = [];
  t.mock.method(console, 'info', (...args) => logs.push(...args));
  const h = setup({
    groq: ['120b', '20b'],
    replies: [
      attempt(rejectedDraft),
      attempt({ spelling_feedback: [usageNote] }),
      attempt({ spelling_feedback: edits }),
    ],
  });
  const result = await run882(h);
  assert.equal(result.corrected_text, recoveryCase.reference);
  assert.deepEqual(result.spelling_feedback, edits);
  assert.deepEqual(h.order(), ['groq', 'groq', 'openrouter']);
  assert.equal(h.calls[1].body.reasoning_effort, undefined);
  for (const call of h.calls.slice(0, 2))
    assert.match(call.body.messages.at(-1).content, /Recommend 5 distinct/);
  assert.doesNotMatch(JSON.stringify(h.calls[2].body), /recommendations|corrected_content_furigana/);
  for (const call of h.calls.slice(1)) {
    assert.match(call.body.messages.at(-1).content, /Review every paragraph/);
    assert.doesNotMatch(call.body.messages.at(-1).content, /산책 장소|公園に行きました/);
  }
  assert.ok(h.events[2].hardLimitMs <= 8000);
  assert.equal(h.calls[2].body.max_tokens, 6000);
  assert.equal(h.calls[2].body.provider.zdr, true);
  assert.equal(logs.map((x) => JSON.parse(x)).filter((e) => e.validation?.thinReview).length, 1);
  assert.doesNotMatch(JSON.stringify([logs, h.events]), /公園|과거형|산책 장소/);
});

test('thin review remains usable on a third 429, invalid result, or no free alternative', async () => {
  for (const mode of ['429', 'malformed', 'paid', 'quota']) {
    const h = setup({
      groq: ['120b', '20b'],
      router: mode === 'paid' ? [] : ['a'],
      cloud: false,
      deny: mode === 'quota' ? ['openrouter'] : [],
      replies: [
        attempt(rejectedDraft),
        attempt({ spelling_feedback: [usageNote] }),
        mode === '429' ? limit() : attempt({ spelling_feedback: [{ ...edits[0], original: '架空' }] }),
      ],
    });
    const result = await run882(h);
    assert.equal(result.corrected_text, recoveryCase.text);
    assert.deepEqual(result.spelling_feedback, []);
    assert.ok(!h.order().includes('gemini'));
    assert.equal(h.calls.length, ['429', 'malformed'].includes(mode) ? 3 : 2);
  }
});

test('a genuine unchanged review with multiple distinct explanations stops on Groq', async () => {
  const h = setup({
    groq: ['120b', '20b'],
    replies: [
      attempt(rejectedDraft),
      attempt({
        spelling_feedback: [
          usageNote,
          { original: '写真', corrected: '写真', reason: '사진의 쓰임을 설명해요.' },
        ],
      }),
    ],
  });
  const result = await run882(h);
  assert.equal(result.spelling_feedback.length, 0);
  assert.deepEqual(h.order(), ['groq', 'groq']);
});

test('882 characters: mixed review after a Groq 400 saves only exact edits before a third 429', async (t) => {
  const logs = [];
  t.mock.method(console, 'info', (...args) => logs.push(...args));
  const h = setup({
    groq: ['120b', '20b'],
    history: [
      {
        provider: 'groq',
        model: 'openai/gpt-oss-120b',
        task: 'diary',
        success_rate: 0,
        latency_ms: 3500,
        attempts: 1,
      },
    ],
    readingLookup: fixtureReadings,
    replies: [
      groqJsonError(),
      attempt({
        spelling_feedback: [
          edits[0],
          { ...edits[1], original: '未記載' },
          { ...usageNote, corrected: '駅' },
          edits[1],
          edits[0],
        ],
      }),
      limit(),
    ],
  });
  const output = await run882(h);
  assert.equal(output.corrected_text, recoveryCase.reference);
  assert.deepEqual(output.spelling_feedback, edits);
  assert.match(output.content_furigana, /\[公園\]\(こうえん\)/u);
  assert.match(output.corrected_content_furigana, /\[写真\]\(しゃしん\)/u);
  assert.deepEqual(
    h.events.map((e) => [e.model, e.status]),
    [
      ['openai/gpt-oss-20b', 400],
      ['openai/gpt-oss-120b', 200],
    ],
  );
  const validation = logs.map((s) => JSON.parse(s)).find((e) => e.validation?.review).validation;
  assert.equal(validation.received, 5);
  assert.deepEqual(validation.reviewRejected, { missing: 1, ambiguous: 1, duplicate: 1 });
  assert.equal(validation.retained, 2);
  assert.doesNotMatch(JSON.stringify([logs, h.events]), /未記載|公園|산책|과거형|こうえん|private draft/);
});

test('conflicting review drops every member of a conflict and keeps unrelated edits', async () => {
  for (const conflict of [
    { ...edits[0], corrected: '駅に行きました' },
    { ...edits[0], original: '行きます', corrected: '行った' },
  ]) {
    const h = groqOnly([
      attempt(rejectedDraft),
      attempt({ spelling_feedback: [conflict, edits[1], edits[0]] }),
    ]);
    const output = await run882(h);
    assert.equal(output.corrected_text, recoveryCase.text.replace(edits[1].original, edits[1].corrected));
    assert.deepEqual(output.spelling_feedback, [edits[1]]);
  }
});

test('invalid review markup and empty fields are isolated without saving their reasons', async () => {
  const bad = [
    { ...edits[1], corrected: '[駅](invalid)' },
    { ...edits[1], corrected: '[駅](えき)' },
    { ...edits[1], reason: '오류 [駅](invalid)' },
    { ...edits[1], corrected: ' ' },
  ];
  const h = groqOnly([attempt(rejectedDraft), attempt({ spelling_feedback: [...bad, edits[0]] })]);
  const output = await run882(h);
  assert.equal(output.corrected_text, recoveryCase.text.replace(edits[0].original, edits[0].corrected));
  assert.deepEqual(output.spelling_feedback, [edits[0]]);
});

test('discarded edits cannot turn a failed correction into an unchanged diary', async () => {
  for (const invalid of [
    { original: edits[0].original, corrected: edits[0].corrected },
    { ...usageNote, corrected: '駅' },
    { ...edits[1], original: '未記載' },
    { ...usageNote, corrected: '[公園]' },
  ]) {
    const h = groqOnly([attempt(rejectedDraft), attempt({ spelling_feedback: [usageNote, invalid] })]);
    await assert.rejects(run882(h), { status: 503 });
  }
});

test('an unusable review still tries another eligible free model and records only rejection counts', async (t) => {
  const logs = [];
  t.mock.method(console, 'info', (...args) => logs.push(...args));
  const h = setup({
    groq: ['120b', '20b'],
    readingLookup: fixtureReadings,
    replies: [
      groqJsonError(),
      attempt({
        spelling_feedback: [
          edits[0],
          { ...edits[0], corrected: '駅に行った' },
          { ...usageNote, corrected: '駅' },
        ],
      }),
      attempt({ ...rejectedDraft, spelling_feedback: edits }),
    ],
  });
  const output = await run882(h);
  assert.equal(output.corrected_text, recoveryCase.reference);
  assert.deepEqual(output.spelling_feedback, edits);
  assert.deepEqual(h.order(), ['groq', 'groq', 'openrouter']);
  assert.equal(h.calls[2].body.provider.zdr, true);
  assert.equal(h.calls[2].body.provider.max_price.completion, 0);
  const failed = logs.map((s) => JSON.parse(s)).find((e) => e.kind === 'diary_notes');
  assert.equal(failed.status, 422);
  assert.deepEqual(failed.validation.reviewRejected, { ambiguous: 1, overlap: 2 });
  assert.doesNotMatch(JSON.stringify([logs, h.events]), /駅|公園|과거형|こうえん|private draft/);
});

test('long full correction restores an unexplained omission without changing grounded edits or calling another model', async (t) => {
  const logs = [];
  t.mock.method(console, 'info', (...args) => logs.push(...args));
  const missing = '久しぶりにゆっくり話す時間';
  assert.equal(missing.length, 13);
  const clipped = recoveryCase.reference.replace(missing, '');
  assert.equal(clipped.length, 869);
  const h = groqOnly([
    attempt({ ...rejectedDraft, corrected_content_furigana: rubyFixture(clipped), spelling_feedback: edits }),
  ]);
  const result = await run882(h);
  assert.equal(result.corrected_text, recoveryCase.reference);
  assert.equal(result.corrected_content_furigana, rubyFixture(recoveryCase.reference));
  assert.deepEqual(result.spelling_feedback, edits);
  assert.equal(h.calls.length, 1);
  assert.equal(h.calls[0].body.reasoning_effort, 'low');
  const stats = logs.map((s) => JSON.parse(s)).find((e) => e.validation).validation;
  assert.equal(stats.restoredChars, 13);
  assert.doesNotMatch(JSON.stringify(logs), /久しぶり|公園|과거형/);
});

test('an explained deletion in a full correction stays deleted', async () => {
  const deletion = {
    original: '久しぶりにゆっくり話す',
    corrected: 'ゆっくり話す',
    reason: '수식어를 생략해요.',
  };
  const corrected = recoveryCase.reference.replace(deletion.original, deletion.corrected);
  const h = groqOnly([
    attempt({
      ...rejectedDraft,
      corrected_content_furigana: rubyFixture(corrected),
      spelling_feedback: [...edits, deletion],
    }),
  ]);
  assert.equal((await run882(h)).corrected_text, corrected);
});

const coverage = JSON.parse(readFileSync('benchmark/diary/coverage.json'));
const coverageNotes = coverage.edits.map((e, i) => ({ ...e, reason: '문법 설명 ' + i }));
const covered = (h, trace, budgetMs) =>
  h
    .ai('diary')(
      correctionPrompt(coverage.text, 'ko'),
      correctionSchema,
      correctionSystem,
      undefined,
      coverage.text,
      trace,
      budgetMs,
    )
    .then(JSON.parse);
const coverageRun = (replies, options = {}) =>
  setup({
    groq: ['120b', '20b'],
    history: [
      {
        provider: 'groq',
        model: 'openai/gpt-oss-120b',
        task: 'diary',
        success_rate: 0.33,
        latency_ms: 7421,
        attempts: 3,
      },
    ],
    readingLookup: fixtureReadings,
    replies,
    ...options,
  });
const firstPass = {
  corrected_content_furigana: coverage.text,
  spelling_feedback: [
    ...coverageNotes.slice(0, 3),
    usageNote,
    { original: '写真', corrected: '写真', reason: '사진이라는 뜻이에요.' },
  ],
  recommendations: [{ type: 'word', word: '公園', reading: 'こうえん', pos: 'noun' }],
};
test('coverage: three edits and two usage notes can recover all eight distinct errors on a free peer', async (t) => {
  const logs = [];
  t.mock.method(console, 'info', (...args) => logs.push(...args));
  const h = coverageRun([
    attempt(firstPass),
    attempt({
      spelling_feedback: [
        ...coverageNotes,
        { ...coverageNotes[0], corrected: '行った' },
        { original: '駅前', corrected: '海辺', reason: 'English only' },
      ],
    }),
  ]);
  const result = await covered(h);
  assert.equal(result.corrected_text, coverage.reference);
  assert.deepEqual(result.spelling_feedback, coverageNotes);
  assert.deepEqual(result.recommendations, firstPass.recommendations);
  assert.match(result.corrected_content_furigana, /\[公園\]\(こうえん\)/u);
  assert.deepEqual(
    h.events.map((e) => e.model),
    ['openai/gpt-oss-20b', 'openai/gpt-oss-120b'],
  );
  assert.ok(h.events[1].hardLimitMs <= 8000);
  assert.equal(h.calls[1].body.max_tokens, 6000);
  assert.match(h.calls[0].body.messages.at(-1).content, /ALL errors and awkward expressions/);
  assert.doesNotMatch(
    JSON.stringify(h.calls[1].body),
    /문법 설명|사진이라는|corrected_content_furigana|recommendations/,
  );
  const validations = logs
    .map((s) => JSON.parse(s))
    .filter((e) => e.event === 'ai_attempt')
    .map((e) => e.validation);
  assert.equal(validations[0].usageNotes, 2);
  assert.equal(validations[1].addedEdits, 5);
  assert.doesNotMatch(JSON.stringify([logs, h.events]), /写真|공원|문법 설명|かんじ/);
});
test('coverage: peer failure, conflict or missing quota always keeps the original corrections', async () => {
  for (const [reply, options] of [
    [down(), {}],
    [limit(), {}],
    [new DOMException('timeout', 'TimeoutError'), {}],
    [attempt({ spelling_feedback: [{ ...coverageNotes[0], corrected: '行った' }] }), {}],
    [attempt({ spelling_feedback: [usageNote] }), {}],
    [attempt({ spelling_feedback: [] }), {}],
    [down(), { groq: ['20b'] }],
  ]) {
    const h = coverageRun([attempt(firstPass), reply], options);
    const result = await covered(h);
    assert.deepEqual(result.spelling_feedback, coverageNotes.slice(0, 3));
    assert.equal(h.calls.length, options.groq ? 1 : 2);
    assert.ok(h.calls.every((c) => c.provider === 'groq'));
    assert.ok(h.urls.every((url) => url.includes('groq.com')));
  }
});
test('coverage: a complete first answer keeps all eight edits in a single call', async () => {
  const h = coverageRun([attempt({ ...firstPass, spelling_feedback: coverageNotes })]);
  const result = await covered(h);
  assert.equal(result.corrected_text, coverage.reference);
  assert.deepEqual(result.spelling_feedback, coverageNotes);
  assert.equal(h.calls.length, 1);
});

test('coverage: an annotated echo keeps the actual edits and original readings without a second call', async () => {
  const h = coverageRun(
    [
      attempt({
        ...firstPass,
        corrected_content_furigana: rubyFixture(coverage.text),
        spelling_feedback: coverageNotes,
      }),
    ],
    {
      readingLookup: async () => assert.fail('source readings were supplied'),
    },
  );
  const output = await covered(h);
  assert.equal(output.corrected_text, coverage.reference);
  assert.equal(output.content_furigana, rubyFixture(coverage.text));
  assert.deepEqual(output.spelling_feedback, coverageNotes);
  assert.equal(h.calls.length, 1);
});

test('coverage: an unchanged weak first pass can gain genuine edits, never extra usage padding', async () => {
  const h = coverageRun([
    attempt({ ...firstPass, spelling_feedback: [usageNote] }),
    attempt({ spelling_feedback: coverageNotes }),
  ]);
  const output = await covered(h);
  assert.deepEqual(output.spelling_feedback, coverageNotes);
  assert.equal(output.corrected_text, coverage.reference);
  assert.equal(h.calls.length, 2);
});

test('coverage: a quota denial or reservation outage on the second model never waits or spends money', async () => {
  for (const fail of [false, true]) {
    let reservations = 0;
    const h = coverageRun([attempt(firstPass)], {
      reserveHook: () => {
        if (++reservations === 1) return true;
        if (fail) throw Error('offline');
        return false;
      },
      groqWindow: async () => assert.fail('no window wait'),
    });
    const output = await covered(h);
    assert.equal(reservations, 2);
    assert.deepEqual(output.spelling_feedback, coverageNotes.slice(0, 3));
    assert.equal(h.calls.length, 1);
    assert.ok(h.urls.every((url) => url.includes('groq.com')));
  }
});

test('coverage: a cooling 120B does not trigger discovery, a third request or a paid review', async () => {
  const h = coverageRun([attempt(firstPass)], {
    health: [
      {
        model: 'groq:openai/gpt-oss-120b',
        last_status: 429,
        streak: 1,
        last_used: new Date().toISOString(),
        retry_at: new Date(Date.now() + 60000).toISOString(),
      },
    ],
  });
  const output = await covered(h);
  assert.deepEqual(output.spelling_feedback, coverageNotes.slice(0, 3));
  assert.equal(h.calls.length, 1);
  assert.ok(h.urls.every((url) => url.includes('groq.com')));
});

test('coverage: five retained edits after discarded items still allow a distinct verified correction', async () => {
  const h = coverageRun([
    attempt({ ...firstPass, spelling_feedback: [...coverageNotes.slice(0, 5), usageNote, usageNote] }),
    attempt({ spelling_feedback: [coverageNotes[7], { ...coverageNotes[6], reason: 'Wrong script' }] }),
  ]);
  const output = await covered(h);
  assert.deepEqual(output.spelling_feedback, [...coverageNotes.slice(0, 5), coverageNotes[7]]);
  assert.equal(h.calls.length, 2);
});

const partialCopy = (count, other = []) => {
  const notes = coverageNotes.slice(0, count);
  const corrected = notes.reduce((s, n) => s.replace(n.original, n.corrected), coverage.text);
  return attempt({
    ...firstPass,
    spelling_feedback: [...notes, ...other],
    corrected_content_furigana: rubyFixture(corrected),
  });
};
test('coverage counts real edits and checks for rejected corrections above five', async () => {
  for (const [count, extra, review] of [
    [0, [usageNote, { original: '写真', corrected: '写真', reason: '사진' }], true],
    [4, [], true],
    [5, [], true],
    [6, [], false],
    [6, [usageNote], false],
    [6, [{ ...coverageNotes[6], reason: '' }], true],
    [6, [coverageNotes[7]], true], // quoted replacement absent from the returned copy
    [6, [{ ...coverageNotes[7], original: '架空' }], true],
  ]) {
    const h = coverageRun([partialCopy(count, extra), attempt({ spelling_feedback: coverageNotes })]);
    const result = await covered(h);
    assert.equal(h.calls.length, review ? 2 : 1);
    assert.deepEqual(result.spelling_feedback, coverageNotes.slice(0, review ? 8 : count));
    assert.deepEqual(result.recommendations, firstPass.recommendations);
    assert.equal(result.content_furigana.replace(/\[([^\]]+)\]\([^)]+\)/gu, '$1'), coverage.text);
    assert.equal(
      result.corrected_content_furigana.replace(/\[([^\]]+)\]\([^)]+\)/gu, '$1'),
      result.corrected_text,
    );
    if (review) assert.equal(result.corrected_text, coverage.reference);
  }
});

function reviewClock(t) {
  t.mock.timers.enable({ apis: ['Date', 'setTimeout'], now: 100000 });
  t.mock.method(AbortSignal, 'timeout', (ms) => {
    const controller = new AbortController();
    setTimeout(() => controller.abort(new DOMException('timeout', 'TimeoutError')), ms);
    return controller.signal;
  });
  return async (ms) => {
    t.mock.timers.tick(ms);
    await flush();
  };
}
const pause = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

test('coverage stops at 8s including claim, first answer and reservation, and accounts for the abort', async (t) => {
  const tick = reviewClock(t);
  const trace = newTrace('synthetic');
  await tick(2000);
  let aborted = false;
  const h = coverageRun(
    [
      async () => {
        await pause(3000);
        return partialCopy(5);
      },
      (signal) =>
        new Promise((_, reject) =>
          signal.addEventListener('abort', () => {
            aborted = true;
            reject(signal.reason);
          }),
        ),
    ],
    {
      reserveHook: async () => {
        await pause(250);
        return true;
      },
    },
  );
  let result;
  const done = covered(h, trace).then((value) => {
    result = value;
  });
  await flush();
  await tick(250);
  await tick(3000);
  await tick(250);
  await tick(2499);
  assert.equal(h.calls.length, 2);
  assert.equal(result, undefined);
  await tick(1);
  assert.ok(result);
  await done;
  assert.deepEqual(result.spelling_feedback, coverageNotes.slice(0, 5));
  assert.equal(aborted, true);
  assert.equal(h.events[1].hardLimitMs, 2500);
  assert.equal(h.events[1].status, 408);
  assert.equal(Date.now() - trace.serverStartedAt, 8000);
});

for (const stage of ['reservation', 'accounting', 'transport']) {
  test('coverage keeps the first answer at the deadline during slow ' + stage, async (t) => {
    const tick = reviewClock(t);
    const released = [];
    const h = coverageRun(
      [
        partialCopy(5),
        async () => {
          if (stage === 'transport') await pause(9000);
          return attempt({ spelling_feedback: coverageNotes });
        },
      ],
      {
        reserveHook: async (_, model) => {
          if (stage === 'reservation' && model.endsWith('120b')) await pause(9000);
          return true;
        },
        releaseHook: async (id) => released.push(id),
        finishHook: async (id) => {
          if (stage === 'accounting' && id === '1') await pause(9000);
        },
      },
    );
    let result;
    const done = covered(h).then((value) => {
      result = value;
    });
    await flush();
    await tick(8000);
    assert.deepEqual(result?.spelling_feedback, coverageNotes.slice(0, 5));
    await tick(1000);
    await done;
    assert.deepEqual(released, stage === 'reservation' ? ['1'] : []);
    assert.equal(h.calls.length, stage === 'reservation' ? 1 : 2);
    if (stage !== 'reservation') assert.equal(h.events[1].status, stage === 'transport' ? 408 : 200);
    assert.deepEqual(result.spelling_feedback, coverageNotes.slice(0, 5));
  });
}

test('coverage honors a shorter caller deadline and skips reviews with less than 1s left', async (t) => {
  const tick = reviewClock(t);
  const trace = newTrace('synthetic');
  const h = coverageRun([partialCopy(5), attempt({ spelling_feedback: coverageNotes })]);
  assert.equal((await covered(h, trace, 2200)).corrected_text, coverage.reference);
  assert.equal(h.events[1].hardLimitMs, 2200);
  for (const elapsed of [7001, 8000, 10000]) {
    const next = newTrace('synthetic');
    await tick(elapsed);
    const late = coverageRun([partialCopy(5)]);
    const result = await covered(late, next);
    assert.deepEqual(result.spelling_feedback, coverageNotes.slice(0, 5));
    assert.equal(late.calls.length, 1);
  }
});

test('the 8s cutoff leaves ordinary recovery intact when there is no valid answer', async (t) => {
  const tick = reviewClock(t);
  const trace = newTrace('synthetic');
  const h = coverageRun([
    async () => {
      await pause(9500);
      return groqJsonError();
    },
    attempt({ spelling_feedback: coverageNotes }),
  ]);
  const result = covered(h, trace);
  await flush();
  await tick(9500);
  assert.equal((await result).corrected_text, coverage.reference);
  assert.deepEqual(
    h.events.map((e) => e.status),
    [400, 200],
  );
  assert.ok(h.events[1].hardLimitMs > 8000);
  assert.equal(trace.attempts[1].validation.audit, undefined);
});

const healthyLarge = {
  provider: 'groq',
  model: 'openai/gpt-oss-120b',
  task: 'diary',
  success_rate: 1,
  latency_ms: 7200,
  attempts: 24,
};
test('only a long diary prefers healthy 120B over a less used 20B at the Unicode boundary', async () => {
  for (const [length, model] of [
    [500, 'openai/gpt-oss-20b'],
    [501, healthyLarge.model],
  ]) {
    const entry = '🌸' + '本'.repeat(length - 1);
    const annotated = '🌸[本](ほん)' + '本'.repeat(length - 2);
    const h = coverageRun(
      [
        attempt({
          content_furigana: annotated,
          corrected_content_furigana: length === 500 ? '' : annotated,
          spelling_feedback: [],
          recommendations: [],
        }),
        attempt({ spelling_feedback: [] }),
      ],
      { history: [healthyLarge], groq: ['20b', '120b'], cloud: false, router: [] },
    );
    const result = await h.ai('diary')(
      correctionPrompt(entry, 'ko'),
      correctionSchema,
      correctionSystem,
      undefined,
      entry,
    );
    assert.equal(JSON.parse(result).corrected_text, entry);
    assert.equal(h.calls[0].body.model, model);
    assert.equal(h.calls[0].body.response_format.type, length === 500 ? 'json_schema' : 'json_object');
    assert.equal(h.calls.length, 1);
  }
});

test('verified long preference still honors quota, failures and cooldowns', async () => {
  for (const options of [
    { reserveHook: (_, model) => model !== healthyLarge.model },
    {
      health: [
        { model: 'diary@groq:' + healthyLarge.model, retry_at: new Date(Date.now() + 60000).toISOString() },
      ],
    },
    { history: [{ ...healthyLarge, success_rate: 0.33 }] },
  ]) {
    const h = coverageRun([partialCopy(8)], { history: [healthyLarge], ...options });
    assert.equal((await covered(h)).corrected_text, coverage.reference);
    assert.deepEqual(
      h.calls.map((c) => c.body.model),
      ['openai/gpt-oss-20b'],
    );
  }
});

test('a busy 120B never races a 20B answer on the same worker', async () => {
  const gate = Promise.withResolvers();
  const h = coverageRun([gate.promise, partialCopy(5)], { history: [healthyLarge] });
  const first = covered(h);
  await flush();
  assert.deepEqual((await covered(h)).spelling_feedback, coverageNotes.slice(0, 5));
  gate.resolve(partialCopy(8));
  assert.equal((await first).corrected_text, coverage.reference);
  assert.deepEqual(
    h.calls.map((c) => c.body.model),
    [healthyLarge.model, 'openai/gpt-oss-20b'],
  );
});

test('an optional review cannot drop a sentence or paragraph, add broken brackets or replace a prior edit', async () => {
  const h = coverageRun([
    partialCopy(5),
    attempt({
      spelling_feedback: [
        { ...coverageNotes[3], corrected: '甘かったです' },
        {
          original: 'あんパンは、もう売り切れていました。クリームパン',
          corrected: 'クリームパン',
          reason: '생략',
        },
        { original: '静かかったです。\n夕飯', corrected: '静かでした。夕飯', reason: '줄 바꿈 삭제' },
        { original: '借りてきた本', corrected: '[借りた本', reason: '괄호' },
        coverageNotes[7],
      ],
    }),
  ]);
  const result = await covered(h);
  const expected = [...coverageNotes.slice(0, 5), coverageNotes[7]];
  assert.deepEqual(result.spelling_feedback, expected);
  assert.equal(
    result.corrected_text,
    expected.reduce((s, n) => s.replace(n.original, n.corrected), coverage.text),
  );
});

test('a kana-only diary can be reviewed without invented readings', async () => {
  const entry = 'こんにちは。'.repeat(84) + 'わたしわうれしい。';
  const note = { original: 'わたしわ', corrected: 'わたしは', reason: '주제 조사' };
  const h = coverageRun([
    attempt({ corrected_content_furigana: entry, spelling_feedback: [] }),
    attempt({ spelling_feedback: [note] }),
  ]);
  const result = JSON.parse(
    await h.ai('diary')(correctionPrompt(entry, 'ko'), correctionSchema, correctionSystem, undefined, entry),
  );
  assert.equal(result.corrected_text, entry.replace('わたしわ', 'わたしは'));
  assert.deepEqual(result.spelling_feedback, [note]);
  assert.equal(result.corrected_content_furigana, result.corrected_text);
});

test('120B can review when cooldown ends during 20B without waiting or retrying a denial', async (t) => {
  const tick = reviewClock(t);
  for (const denied of [false, true]) {
    const reservations = [];
    const h = coverageRun(
      [
        async () => {
          await pause(2600);
          return partialCopy(5);
        },
        attempt({ spelling_feedback: coverageNotes }),
      ],
      {
        history: [healthyLarge],
        health: denied
          ? []
          : [
              {
                model: 'groq:' + healthyLarge.model,
                retry_at: new Date(Date.now() + 2500).toISOString(),
              },
            ],
        reserveHook: (_, model) => {
          reservations.push(model);
          return !denied || model !== healthyLarge.model;
        },
        groqWindow: async () => assert.fail('no post-success wait'),
      },
    );
    const started = Date.now();
    const result = covered(h);
    await flush();
    await tick(2600);
    assert.deepEqual((await result).spelling_feedback, coverageNotes.slice(0, denied ? 5 : 8));
    assert.equal(reservations.filter((m) => m === healthyLarge.model).length, 1);
    assert.equal(h.calls.length, denied ? 1 : 2);
    assert.equal(Date.now() - started, 2600);
  }
});

test('the two pinned coverage requests have identical prompts and cannot start an audit', async () => {
  const calls = [];
  for (const model of ['openai/gpt-oss-20b', healthyLarge.model]) {
    const h = coverageRun([partialCopy(4)], { selection: { provider: 'groq', model } });
    const trace = newTrace('synthetic');
    const result = await covered(h, trace);
    assert.deepEqual(result.spelling_feedback, coverageNotes.slice(0, 4));
    assert.deepEqual(
      h.calls.map((c) => c.body.model),
      [model],
    );
    assert.equal(h.calls[0].body.max_tokens, 6000);
    assert.equal(h.events.length, 1);
    assert.equal(trace.attempts[0].validation.audit, undefined);
    assert.equal(trace.attempts[0].cost, 0);
    calls.push(h.calls[0].body.messages);
  }
  assert.deepEqual(calls[0], calls[1]);
});

test('late disagreement after mandatory recovery skips extra discovery and retains the valid review', async (t) => {
  const tick = reviewClock(t);
  const h = setup({
    groq: ['120b', '20b'],
    replies: [
      attempt(rejectedDraft),
      async () => {
        await pause(8100);
        return attempt({ spelling_feedback: [usageNote] });
      },
    ],
  });
  const result = run882(h);
  await flush();
  await tick(8100);
  assert.deepEqual((await result).spelling_feedback, []);
  assert.deepEqual(h.order(), ['groq', 'groq']);
  assert.ok(h.urls.every((u) => u.startsWith('https://api.groq.com/')));
});

test('long correction keeps six supported fixes and removes silent rewrites and a casual ending', async () => {
  const quoted = coverageNotes.filter((_, i) => i !== 5).map((n) => ({ ...n }));
  quoted[5].reason = '과거형은 かったです 형태로 써야 합니다.';
  quoted[6].corrected = '送った';
  const copy = coverage.reference
    .replace('よく', '良く')
    .replace('入れ替え', '入替え')
    .replace('かばん', '鞄')
    .replace('お昼', '昼')
    .replace('おいしく', '美味しく')
    .replace('そば', '側')
    .replace('売り切れ', '売切れ')
    .replace('にぎわって', '賑わって')
    .replace('送りました', '送った');
  const trace = newTrace('synthetic');
  const h = coverageRun(
    [
      attempt({
        ...firstPass,
        spelling_feedback: quoted,
        corrected_content_furigana: rubyFixture(copy),
      }),
    ],
    { history: [healthyLarge] },
  );
  const result = await covered(h, trace);
  const supported = coverageNotes.filter((_, i) => i !== 5 && i !== 7);
  const expected = supported.reduce((s, n) => s.replace(n.original, n.corrected), coverage.text);
  assert.equal(result.corrected_text, expected);
  assert.equal(result.corrected_content_furigana, rubyFixture(expected));
  assert.equal(result.content_furigana, rubyFixture(coverage.text));
  assert.deepEqual(result.recommendations, firstPass.recommendations);
  assert.equal(result.spelling_feedback.length, 6);
  assert.match(result.spelling_feedback[5].reason, /でした/);
  assert.deepEqual(result.spelling_feedback.slice(0, 5), supported.slice(0, 5));
  assert.equal(trace.attempts[0].validation.rebuiltCopy, true);
  assert.equal(trace.attempts[0].validation.retained, 6);
  assert.equal(h.calls.length, 1);
  assert.match(h.calls[0].body.messages[1].content, /each clause/);
  assert.doesNotMatch(JSON.stringify(trace), /よく|でした|과거형/);
});

test('a change inside a subordinate clause can use plain past, while a final polite ending stays intact', async () => {
  const { applyReview, checkEndingReason } =
    await import('../supabase/functions/gemini-agent/diary-prompts.ts');
  const source = '本を読みましたとき、雨が降りました。';
  const rejected = {};
  const notes = [
    { original: '読みました', corrected: '読んだ', reason: '관형절' },
    { original: '降りました。', corrected: '降った。', reason: '보통체' },
  ];
  const replay = applyReview(source, source, notes, rejected);
  assert.equal(replay.annotated, '本を読んだとき、雨が降りました。');
  assert.deepEqual(rejected, { register: 1 });
  const wrong = { original: '便利かったです。', corrected: '便利でした。', reason: 'Use かったです.' };
  for (const [language, pattern] of [
    ['English', /polite past/],
    ['日本語', /過去形/],
    ['한국어', /과거형/],
  ]) {
    const fixed = checkEndingReason(wrong, language);
    assert.match(fixed.reason, pattern);
    assert.match(fixed.reason, /でした/);
    assert.equal(checkEndingReason(fixed, language), fixed);
  }
  const valid = { original: '高いでした', corrected: '高かったです', reason: 'Use かったです.' };
  assert.equal(checkEndingReason(valid, 'English'), valid);
});

test('419-character incident: reject both wrong-language reasons and use a healthy free final review', async () => {
  const original = '公園で写真を取った。' + 'あ'.repeat(408) + '。';
  assert.equal(Array.from(original).length, 419);
  const note = { original: '写真を取った', corrected: '写真を撮った', reason: '사진 촬영에는 撮る를 써요.' };
  const bad = { spelling_feedback: [
    { ...note, reason: 'Use this verb for photographs.' },
    { original: '公園で', corrected: '公園で', reason: '場所を表します。' },
  ] };
  const now = Date.now();
  const h = setup({
    groq: ['120b','20b'],
    readingLookup: fixtureReadings,
    health: [{ model: 'lab/a:free', last_used: new Date(now - 1800000).toISOString(),
      retry_at: new Date(now - 1000).toISOString(), streak: 10, last_status: 429 }],
    replies: [groqJsonError(), attempt(bad), attempt({ spelling_feedback: [note] })],
  });
  const trace = newTrace('synthetic');
  trace.captureTickets = true;
  const reply = JSON.parse(await h.ai('diary')(correctionPrompt(original, 'ko'), correctionSchema,
    correctionSystem, undefined, original, trace));
  assert.deepEqual(h.order(), ['groq','groq','cloudflare']);
  assert.deepEqual(reply.spelling_feedback, [note]);
  assert.equal(reply.corrected_text,original.replace(note.original,note.corrected));
  assert.equal(trace.attempts[1].httpStatus,200);
  assert.equal(trace.attempts[1].status,422);
  assert.equal(trace.attempts[1].failureKind,'diary_language');
  assert.equal(trace.attempts[1].validation.localeRejected,2);
  assert.equal(trace.attempts[2].validation.reusedReadings,true);
  assert.deepEqual(trace.attempts.map(a=>a.ticket),['0','1','2']);
  for (const { body } of h.calls) assert.match(body.messages[0].content,/reason in Korean/);
  assert.doesNotMatch(JSON.stringify(h.calls[2].body),/content_furigana|photographs/);
  assert.doesNotMatch(JSON.stringify(trace),/写真|撮った|photographs/);
});

test('a rate-limited backup stays ahead of paid when the alternative has no quota', async () => {
  const original = '公園で写真を取った。';
  const h = setup({
    deny: ['cloudflare'], groq: ['120b','20b'], readingLookup: fixtureReadings,
    health: [{model:'lab/a:free',last_status:429,streak:3,
      last_used:new Date(Date.now()-2000000).toISOString(),retry_at:new Date(0).toISOString()}],
    replies:[groqJsonError(),attempt({spelling_feedback:[
      {original:'写真を取った',corrected:'写真を撮った',reason:'In English'}
    ]}),limit()],
  });
  await assert.rejects(h.ai('diary')(correctionPrompt(original,'ko'),correctionSchema,
    correctionSystem,undefined,original),{status:503});
  assert.deepEqual(h.order(),['groq','groq','openrouter']);
});
