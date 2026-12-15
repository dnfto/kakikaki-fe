import test from 'node:test';
import assert from 'node:assert/strict';
import { createAiProvider } from '../supabase/functions/gemini-agent/ai-provider.ts';

const ids = ['group/a:free', 'group/b:free', 'group/c:free', 'group/d:free'];
const pricing = { prompt: '0', completion: '0.00' };
const architecture = { input_modalities: ['text'], output_modalities: ['text'] };
const ok = (content = 'OK', finish_reason = 'stop') =>
  Response.json({ choices: [{ message: { content }, finish_reason }] });
const schema = { type: 'array', items: { type: 'object', properties: { index: { type: 'integer' } } } };

function setup(replies = [], models = ids, health = new Map()) {
  const calls = [];
  const catalog = models.map((id) => ({ id, pricing, architecture }));
  const endpoints = models.map((model_id, i) => ({
    model_id,
    tag: "reviewed/region",
    safety_retention: false,
    pricing,
    context_length: 32000,
    status: 0,
    supported_parameters: [
      'max_tokens',
      ...([['structured_outputs', 'reasoning'], ['response_format']][i] ?? []),
    ],
  }));
  const store = {
    async load() {
      return [...health.values()];
    },
    async recent() {
      return [];
    },
    async reserve() {
      return 'ticket';
    },
    async finish(id, { target: model, status, seconds }) {
      if (!model) return;
      health.set(model, {
        model,
        status,
        seconds,
        last_used: new Date().toISOString(),
        retry_at: new Date(Date.now() + seconds * 1000).toISOString(),
        streak: status === 200 ? 0 : 1,
      });
    },
  };
  const ai = createAiProvider(
    (k) => (k === 'OPENROUTER_API_KEY' ? 'test' : 'paid/model'),
    store,
    async (url, options) => {
      if (url.endsWith('/models')) return Response.json({ data: catalog });
      if (url.endsWith('/endpoints/zdr')) return Response.json({ data: endpoints });
      const body = JSON.parse(options.body);
      calls.push(body);
      const reply = replies.shift() ?? ok();
      if (reply instanceof Error) throw reply;
      return reply;
    },
  );
  return { ai, calls, catalog, endpoints, health };
}

test('rejects paid, ambiguous, non-text and non-ZDR routes and ignores paid env overrides', async () => {
  const { ai, calls, catalog, endpoints } = setup(
    [],
    ['brand/paid', 'brand/name:free:online', ...ids, 'brand/e:free', 'brand/f:free'],
  );
  catalog[2].pricing = { ...pricing, request: '0.00001' };
  catalog[3].pricing = { prompt: '0' };
  endpoints[4].pricing = { ...pricing, completion: '1' };
  catalog[5].architecture = {};
  endpoints.pop();
  assert.equal(await ai('chat')('hi'), 'OK');
  assert.equal(calls.length, 1);
  assert.equal(calls[0].model, 'brand/e:free');
  assert.equal(calls[0].models, undefined);
  assert.deepEqual(calls[0].provider, {
    only: ["reviewed/region"],
    max_price: { prompt: 0, completion: 0, request: 0 },
    require_parameters: true,
    zdr: true,
    data_collection: 'deny',
    allow_fallbacks: false,
  });
});

test('rotates healthy models and honors cooldowns across workers', async () => {
  const { ai, health, calls } = setup([new Response('', { status: 429, headers: { 'Retry-After': '180' } })]);
  await ai('chat')('hello');
  await ai('chat')('hello');
  assert.deepEqual(
    calls.map((x) => x.model),
    ids.slice(0, 3),
  );
  assert.equal(health.get(ids[0]).seconds, 180);
  const next = setup([], ids.slice(0, 2), health);
  await next.ai('chat')('hello');
  assert.equal(next.calls[0].model, ids[1]);
});

test('network errors, 5xx, embedded errors and unavailable endpoints rotate without repeats', async () => {
  for (const failure of [
    new Error('timeout'),
    new Response('', { status: 503 }),
    Response.json({ error: { code: 502 } }),
    new Response('', { status: 404 }),
    ok('', 'error'),
  ]) {
    const { ai, calls } = setup([failure]);
    assert.equal(await ai('chat')('hello'), 'OK');
    assert.deepEqual(
      calls.map((x) => x.model),
      ids.slice(0, 2),
    );
  }
});

test('strict schema, JSON mode and plain text fallback validate and normalize arrays', async () => {
  const { ai, calls } = setup([
    ok('{"items":[{"index":"wrong"}]}'),
    ok('partial', 'length'),
    ok([{ type: 'text', text: '```json\n[{"index":0}]\n```' }]),
  ]);
  assert.equal(await ai('enrichment')('words', schema), '[{"index":0}]');
  assert.equal(calls[0].response_format.json_schema.schema.additionalProperties, false);
  assert.equal(calls[0].reasoning, undefined);
  assert.equal(calls[0].max_tokens, 7168);
  assert.equal(calls[1].response_format.type, 'json_object');
  assert.equal(calls[2].response_format, undefined);
  assert.match(calls[2].messages[0].content, /JSON schema/);
});

test('format failure is scoped to the task', async () => {
  const { ai, calls } = setup([ok('broken')], [ids[0]]);
  await assert.rejects(ai('enrichment')('words', schema));
  await assert.rejects(ai('enrichment')('words', schema));
  assert.equal(await ai('chat')('hi'), 'OK');
  assert.equal(calls.length, 2);
});

test('exhaustion, empty discovery and account quota fail closed', async () => {
  const { ai, calls } = setup(ids.map(() => new Response('', { status: 500 })));
  await assert.rejects(ai('chat')('hello'), { status: 503 });
  assert.equal(calls.length, 3);
  const empty = setup([], []);
  await assert.rejects(empty.ai('chat')('hello'));
  assert.equal(empty.calls.length, 0);
  const limited = setup([Response.json({ error: { message: 'free-models-per-day' } }, { status: 429 })]);
  await assert.rejects(limited.ai('chat')('test'));
  await assert.rejects(limited.ai('chat')('test'));
  assert.equal(limited.calls.length, 1);
});

test('filtered content and auth errors never go to a second model', async () => {
  for (const reply of [
    ok('', 'content_filter'),
    new Response('', { status: 401 }),
    new Response('', { status: 402 }),
  ]) {
    const { ai, calls } = setup([reply]);
    await assert.rejects(ai('chat')('hello'));
    assert.equal(calls.length, 1);
  }
});

test('an expired cooldown allows a model to rejoin and resets the streak', async (t) => {
  const now = Date.now();
  t.mock.method(Date, 'now', () => now);
  const { ai, calls, health } = setup([new Response('', { status: 429 })], [ids[0]]);
  await assert.rejects(ai('chat')('hi'));
  await assert.rejects(ai('chat')('hi'));
  assert.equal(calls.length, 1);
  Date.now.mock.mockImplementation(() => now + 61000);
  assert.equal(await ai('chat')('hi'), 'OK');
  assert.equal(health.get(ids[0]).streak, 0);
});

test('catalog expiry rejects a previously eligible model whose price changed', async (t) => {
  const now = Date.now();
  t.mock.method(Date, 'now', () => now);
  const { ai, calls, endpoints } = setup([], [ids[0]]);
  await ai('chat')('hi');
  endpoints[0].pricing = { ...pricing, prompt: '0.001' };
  Date.now.mock.mockImplementation(() => now + 121000);
  await assert.rejects(ai('chat')('hi'), { status: 503 });
  assert.equal(calls.length, 1);
});

test('invalid diary fields fail over before storing the correction', async () => {
  const diary = {
    type: 'object',
    properties: {
      corrected_text: { type: 'string' },
      spelling_feedback: { type: 'array', items: { type: 'string' } },
    },
  };
  const { ai, calls } = setup([
    ok('{"corrected_text":" ","spelling_feedback":[]}'),
    ok('{"corrected_text":"テスト","spelling_feedback":[]}'),
  ]);
  const answer = JSON.parse(await ai('diary')('sample', diary));
  assert.equal(answer.corrected_text, 'テスト');
  assert.equal(calls.length, 2);
});

test('excludes Safety Retention, absent attestation and ambiguous backend variants', async () => {
  const { ai, calls, endpoints } = setup();
  endpoints[0].safety_retention = true;
  delete endpoints[1].safety_retention;
  endpoints[2].tag = 'backend';
  endpoints.push({ ...endpoints[2], tag: 'backend/unsafe', safety_retention: true });
  endpoints[3].tag = 'backend/reviewed';
  endpoints.push({ ...endpoints[3], tag: 'backend/unsafe', safety_retention: true });
  await ai('diary')('synthetic');
  assert.equal(calls.length, 1);
  assert.equal(calls[0].model, ids[3]);
  assert.deepEqual(calls[0].provider.only, ['backend/reviewed']);
});
