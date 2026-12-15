import { test } from 'node:test';
import assert from 'node:assert/strict';
import { setImmediate as flush } from 'node:timers/promises';
import { createAiProvider, newTrace } from '../supabase/functions/gemini-agent/ai-provider.ts';
import {
  correctionPrompt,
  correctionSchema,
  correctionSystem,
} from '../supabase/functions/gemini-agent/diary-prompts.ts';

const cf = '@cf/openai/gpt-oss-120b';
const big = 'openai/gpt-oss-120b';
const small = 'openai/gpt-oss-20b';
const original = '昨日行きます。';
const result = {
  corrected_text: '昨日行きました。',
  content_furigana: '[昨日](きのう)行きます。',
  corrected_content_furigana: '[昨日](きのう)行きました。',
  spelling_feedback: [{ original: '行きます', corrected: '行きました', reason: '과거형' }],
  recommendations: [],
};

// Virtual time advances the actual router and fetch abort signals. Only the
// provider transports, catalogs and database are fakes. No paid API can run.
function fixture(
  t,
  {
    legacy = false,
    legacyOrder = true,
    models = [big, small],
    quota = true,
    zdr = true,
    delay = 30000,
    probe = 100,
    paid = false,
    cooling = false,
    fast20 = false,
    rateLimited = false,
    history = [],
    longDiary = false,
    failLarge = false,
  } = {},
) {
  t.mock.timers.enable({ apis: ['Date', 'setTimeout'], now: 100000 });
  t.mock.method(performance, 'now', () => Date.now() - 100000);
  t.mock.method(AbortSignal, 'timeout', (ms) => {
    const ctrl = new AbortController();
    setTimeout(() => ctrl.abort(new DOMException('timeout', 'TimeoutError')), ms);
    return ctrl.signal;
  });
  const input = longDiary ? original.repeat(120) : original;
  const output = longDiary
    ? {
        ...result,
        corrected_text: result.corrected_text.repeat(120),
        content_furigana: result.content_furigana.repeat(120),
        corrected_content_furigana: result.corrected_content_furigana.repeat(120),
      }
    : result;
  const router = 'lab/model:free';
  const env = {
    OPENROUTER_API_KEY: rateLimited ? 'test' : undefined,
    CLOUDFLARE_ACCOUNT_ID: 'a'.repeat(32),
    CLOUDFLARE_FREE_ZDR_VERIFIED: 'true',
    CLOUDFLARE_API_TOKEN: 'test',
    GROQ_API_KEY: 'test',
    GROQ_FREE_ZDR_VERIFIED: String(zdr),
    GEMINI_API_KEY: 'test',
    GEMINI_PAID_VERIFIED: String(paid),
    GEMINI_ZDR_VERIFIED: String(paid),
  };
  const sends = [],
    tickets = [],
    released = [],
    finishes = [];
  const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
  let active = 0;
  const ai = createAiProvider(
    (k) => env[k],
    {
      load: async () =>
        cooling
          ? [
              {
                model: cooling === 'large' ? 'groq:' + big : '@groq',
                last_used: new Date().toISOString(),
                retry_at: new Date(Date.now() + 60000).toISOString(),
                streak: 1,
              },
            ]
          : history,
      recent: async () =>
        fast20
          ? [
              {
                provider: 'groq',
                task: 'diary',
                model: big,
                attempts: 3,
                success_rate: 0.33,
                latency_ms: 8000,
              },
            ]
          : [],
      async reserve(provider, model, task, tokens) {
        if (provider === 'groq') {
          await wait(probe);
          if (quota === 'error') throw Error('unavailable');
          if (!quota || (quota === 'small-only' && model === big)) return null;
        }
        tickets.push({ provider, model, tokens });
        return String(tickets.length);
      },
      release: legacy ? undefined : async (ticket) => released.push(ticket),
      finish: async (ticket, metric) => finishes.push({ ticket, ...metric }),
    },
    async (url, { body, signal }) => {
      if (!body && url.includes('openrouter.ai'))
        return Response.json({
          data: [
            {
              id: router,
              model_id: router,
              tag: 'mock/region',
              safety_retention: false,
              context_length: 32000,
              pricing: { prompt: '0', completion: '0' },
              supported_parameters: ['max_tokens', 'structured_outputs'],
              architecture: { input_modalities: ['text'], output_modalities: ['text'] },
            },
          ],
        });
      if (!body)
        return Response.json(
          url.includes('groq.com')
            ? { data: models.map((id) => ({ id, active: true, context_window: 131072 })) }
            : { success: true, result: [{ name: cf }] },
        );
      const req = JSON.parse(body);
      const cloud = req.model === cf;
      sends.push({ model: req.model, at: performance.now(), active, req });
      if (req.model === router) {
        await wait(600);
        return Response.json({ error: { message: 'rate limit' } }, { status: 429 });
      }
      active++;
      try {
        await new Promise((resolve, reject) => {
          const timer = setTimeout(resolve, cloud ? delay : req.model === big && failLarge ? 12700 : 4000);
          signal.addEventListener(
            'abort',
            () => {
              clearTimeout(timer);
              reject(signal.reason);
            },
            { once: true },
          );
        });
        if (req.model === big && failLarge)
          return Response.json({ error: { code: 'json_validate_failed' } }, { status: 400 });
        const payload =
          longDiary && !cloud
            ? {
                corrected_content_furigana: output.corrected_content_furigana,
                spelling_feedback: output.spelling_feedback,
                recommendations: [],
              }
            : output;
        return Response.json({
          choices: [{ message: { content: JSON.stringify(payload) }, finish_reason: 'stop' }],
        });
      } finally {
        active--;
      }
    },
    undefined,
    legacyOrder,
  );
  const trace = newTrace('synthetic');
  async function run(task = 'diary', budgetMs) {
    const diary = task === 'diary';
    const response = ai(task)(
      diary ? correctionPrompt(input, 'ko') : 'fixture',
      diary ? correctionSchema : undefined,
      diary ? correctionSystem : undefined,
      undefined,
      diary ? input : undefined,
      trace,
      budgetMs,
    );
    let done = false;
    response.then(
      () => (done = true),
      () => (done = true),
    );
    for (let i = 0; i < 550 && !done; i++) {
      await flush();
      if (!done) t.mock.timers.tick(100);
    }
    assert.ok(done);
    return JSON.parse(await response);
  }
  return { run, sends, trace, tickets, released, finishes, output };
}

for (const legacy of [true, false])
  test('virtual stalled Workers AI with 4s Groq, legacy=' + legacy, async (t) => {
    const h = fixture(t, { legacy });
    assert.deepEqual(await h.run(), result);
    assert.deepEqual(
      h.sends.map((s) => s.model),
      [cf, big],
    );
    assert.deepEqual(
      h.sends.map((s) => s.active),
      [0, 0],
    );
    assert.deepEqual(
      h.finishes.map((s) => s.status),
      [408, 200],
    );
    if (!legacy) {
      assert.equal(h.finishes[0].kind, 'handoff');
      assert.match(h.finishes[0].target, /^diary@cloudflare:/);
      assert.equal(h.finishes[0].seconds, 15);
    }
    assert.equal(h.sends[1].at, legacy ? 16100 : 5100);
    assert.equal(h.trace.attempts[0].handoffMs, legacy ? null : 5100);
    assert.equal(h.tickets.length, 2);
    assert.equal(h.tickets[1].tokens, 8000);
    assert.deepEqual(h.released, []);
    assert.equal(h.sends[1].req.messages.at(-1).content, correctionPrompt(original, 'ko'));
    assert.equal(h.sends[1].req.response_format.json_schema.strict, true);
    assert.equal(h.sends[1].req.reasoning_effort, undefined);
    assert.equal(performance.now(), legacy ? 20100 : 9100);
  });

for (const options of [
  { quota: false },
  { quota: 'error' },
  { zdr: false },
  { cooling: true },
  { models: [small], delay: 7900 },
  { models: [], paid: true },
  { delay: 1000 },
])
  test('preserves Cloudflare completion ' + JSON.stringify(options), async (t) => {
    const h = fixture(t, { delay: 8000, ...options });
    assert.deepEqual(await h.run(), result);
    assert.deepEqual(
      h.sends.map((s) => s.model),
      [cf],
    );
    assert.equal(h.tickets.length, 1);
    assert.equal(h.trace.attempts[0].handoffMs, null);
  });

test('reservation race releases only the unsent ticket', async (t) => {
  const h = fixture(t, { probe: 400, delay: 5200 });
  await h.run();
  assert.deepEqual(h.released, ['2']);
  assert.deepEqual(
    h.finishes.map((x) => x.ticket),
    ['1'],
  );
  assert.equal(h.trace.attempts[0].providerMs, 5200);
  assert.equal(h.sends.length, 1);
});

for (const task of ['grammar', 'enrichment', 'chat'])
  test('task deadline ' + task, async (t) => {
    const h = fixture(t, { delay: 8000 });
    await h.run(task);
    if (task === 'chat') assert.equal(h.sends.length, 1);
    else assert.equal(h.sends[1].at, 3100);
  });

for (const task of ['grammar', 'enrichment']) {
  for (const legacy of [true, false]) {
    test('stalled Cloudflare ' + task + ' legacy=' + legacy, async (t) => {
      const h = fixture(t, { legacy });
      await h.run(task);
      assert.equal(h.sends[1].at, legacy ? 12100 : 3100);
      assert.equal(performance.now(), legacy ? 16100 : 7100);
      assert.equal(h.tickets.length, 2);
      assert.equal(h.sends[1].active, 0);
    });
  }
}

test('Cloudflare keeps the full budget without a free peer', async (t) => {
  const h = fixture(t, { models: [], delay: 23000 });
  await h.run();
  assert.equal(h.trace.attempts[0].hardLimitMs, 24000);
  assert.equal(h.trace.attempts[0].providerMs, 23000);
  assert.equal(h.sends.length, 1);
});

for (const options of [
  { models: [small] },
  { fast20: true },
  { cooling: 'large' },
  { quota: 'small-only' },
]) {
  test('virtual diary stall with 20B next ' + JSON.stringify(options), async (t) => {
    const h = fixture(t, options);
    assert.deepEqual(await h.run(), result);
    assert.deepEqual(
      h.sends.map((s) => s.model),
      [cf, small],
    );
    assert.equal(h.sends[1].active, 0);
    assert.equal(h.tickets.length, 2);
    assert.deepEqual(h.released, []);
    assert.equal(h.sends[1].at, 8100);
    assert.equal(performance.now(), 12100);
    assert.equal(h.finishes[0].kind, 'handoff');
    assert.equal(h.finishes[0].seconds, 15);
    assert.equal(h.sends[1].req.response_format.json_schema.strict, true);
  });
}

test('Cloudflare wins at 8s while a 20B ticket is in flight', async (t) => {
  const h = fixture(t, { models: [small], delay: 8000 });
  assert.deepEqual(await h.run(), result);
  assert.deepEqual(
    h.sends.map((s) => s.model),
    [cf],
  );
  assert.equal(h.trace.attempts[0].handoffMs, null);
  assert.equal(h.tickets.length - h.released.length, 1);
});
test('a denied 120B probe does not delay an on-time Cloudflare response', async (t) => {
  const h = fixture(t, { quota: 'small-only', delay: 6100 });
  assert.deepEqual(await h.run(), result);
  assert.equal(performance.now(), 6100);
  assert.equal(h.tickets.length, 1);
});

for (const legacy of [true, false])
  test('OpenRouter 429, stalled Workers AI, only 20B available, legacy=' + legacy, async (t) => {
    const h = fixture(t, { legacy, rateLimited: true, models: [small], paid: true });
    assert.deepEqual(await h.run(), result);
    assert.deepEqual(
      h.sends.map((x) => x.model),
      ['lab/model:free', cf, small],
    );
    assert.deepEqual(
      h.sends.map((x) => x.active),
      [0, 0, 0],
    );
    assert.deepEqual(
      h.finishes.map((x) => x.status),
      [429, 408, 200],
    );
    assert.equal(h.tickets.length, 3);
    assert.equal(h.sends[2].at, legacy ? 24400 : 8700);
    assert.equal(performance.now(), legacy ? 28400 : 12700);
  });

const slowCloud = [
  {
    model: 'cloudflare:' + cf,
    streak: 8,
    last_status: 408,
    last_used: new Date(100000 - 6000000).toISOString(),
    retry_at: new Date(0).toISOString(),
  },
];
for (const model of [big, small]) {
  test('recent Cloudflare timeout streak, free peer ' + model, async (t) => {
    const h = fixture(t, { rateLimited: true, models: [model], history: slowCloud });
    assert.deepEqual(await h.run(), result);
    assert.deepEqual(
      h.sends.map((s) => s.active),
      [0, 0, 0],
    );
    assert.equal(h.tickets.length, 3);
    assert.equal(h.trace.attempts[1].handoffMs, model === big ? 1600 : 3100);
    assert.equal(performance.now(), model === big ? 6200 : 7700);
    assert.equal(h.trace.attempts[1].headersMs, null);
    assert.equal(h.trace.attempts[1].bodyMs, null);
    assert.equal(h.trace.attempts[2].headersMs, 4000);
    assert.equal(h.trace.attempts[2].bodyMs, 0);
  });
}

for (const state of [
  { last_status: 200, streak: 0 },
  { last_status: 503 },
  { streak: 1 },
  { model: 'diary@cloudflare:' + cf },
  { last_used: new Date(100000 - 7200000).toISOString() },
]) {
  test('normal Cloudflare timing after recovery or unrelated signal ' + JSON.stringify(state), async (t) => {
    const h = fixture(t, { history: [{ ...slowCloud[0], ...state }] });
    await h.run();
    assert.equal(h.trace.attempts[0].handoffMs, 5100);
  });
}

for (const options of [
  { quota: false },
  { quota: 'error' },
  { zdr: false },
  { models: [], paid: true },
  { delay: 1100 },
]) {
  test('recent timeout never bypasses eligibility ' + JSON.stringify(options), async (t) => {
    const h = fixture(t, { history: slowCloud, delay: 9000, ...options });
    assert.deepEqual(await h.run(), result);
    assert.deepEqual(
      h.sends.map((s) => s.model),
      [cf],
    );
    assert.equal(h.trace.attempts[0].handoffMs, null);
  });
}

test('recent timeout returns unused slot when Cloudflare wins the accelerated probe', async (t) => {
  const h = fixture(t, { history: slowCloud, delay: 1600, probe: 300 });
  assert.deepEqual(await h.run(), result);
  assert.deepEqual(h.released, ['2']);
  assert.equal(h.sends.length, 1);
  assert.equal(h.trace.attempts[0].providerMs, 1600);
});

for (const model of [big, small])
  test('Groq-first skips both slow providers for ' + model, async (t) => {
    const h = fixture(t, { legacyOrder: false, rateLimited: true, models: [model], history: slowCloud });
    assert.deepEqual(await h.run(), result);
    assert.deepEqual(
      h.sends.map((x) => x.model),
      [model],
    );
    assert.equal(h.tickets.length, 1);
    assert.equal(performance.now(), 4100);
  });
test('Groq-first reserves the other free Groq model when 120B quota is spent', async (t) => {
  const h = fixture(t, { legacyOrder: false, quota: 'small-only', rateLimited: true });
  await h.run();
  assert.deepEqual(
    h.sends.map((x) => x.model),
    [small],
  );
  assert.equal(h.tickets.length, 1);
});
test('Groq-first skips a cooling account before trying other free providers', async (t) => {
  const h = fixture(t, { legacyOrder: false, cooling: true, rateLimited: true, delay: 800 });
  await h.run();
  assert.deepEqual(
    h.sends.map((x) => x.model),
    ['lab/model:free', cf],
  );
});

test('long correction recovers on the second Groq before slow backup providers', async (t) => {
  const h = fixture(t, { legacyOrder: false, longDiary: true, rateLimited: true, failLarge: true });
  assert.deepEqual(await h.run(), { ...h.output, content_furigana: original.repeat(120) });
  assert.deepEqual(
    h.sends.map((s) => s.model),
    [big, small],
  );
  assert.deepEqual(
    h.sends.map((s) => s.req.response_format.type),
    ['json_schema', 'json_object'],
  );
  assert.deepEqual(
    h.sends.map((s) => s.active),
    [0, 0],
  );
  assert.deepEqual(
    h.finishes.map((x) => x.status),
    [400, 200],
  );
  assert.equal(performance.now(), 16900);
});

test('optional enrichment honors the smaller budget on a stalled provider', async (t) => {
  const h = fixture(t, { models: [], delay: 12000 });
  await assert.rejects(h.run('grammar', 6500), { status: 503 });
  assert.equal(performance.now(), 6500);
  assert.equal(h.sends.length, 1);
  assert.equal(h.finishes[0].kind, 'timeout');
});
