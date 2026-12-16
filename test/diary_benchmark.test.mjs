import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, readdirSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { stats, compare, mismatch, quality, sum, summarize } from '../benchmark/diary/metrics.mjs';
import { createAiProvider, newTrace } from '../supabase/functions/gemini-agent/ai-provider.ts';
import { correctionSchema } from '../supabase/functions/gemini-agent/diary-prompts.ts';
import { correctionSchema as baseline } from '../benchmark/diary/baseline.ts';

test('quantiles exclude unknown timings and missing cost is not free', () => {
  assert.deepEqual(stats([100, 1, null, 3, 2]), { n: 4, mean: 26.5, p50: 2.5, p95: 100, min: 1, max: 100 });
  assert.equal(stats([null, undefined]), null);
  assert.equal(sum([{ cost: null }, { cost: 0 }], 'cost'), null);
  const q = quality(
    { text: '雨', fix: [], anchors: ['雨'] },
    { corrected_text: '雪', spelling_feedback: [] },
  );
  assert.equal(q.anchorsLost, 1);
  assert.ok(q.overedit);
  const r = { ok: true, id: 'a', target: 'cf', iteration: 1, totalMs: 40, quality: q, attempts: [] };
  const a = {
    config: {},
    rows: [r],
    summary: { cf: summarize([r, { ok: false, attempts: [{ status: 422 }], totalMs: 10 }]) },
  };
  assert.equal(a.summary.cf.schemaFailures, 1);
  assert.equal(a.summary.cf.successRate, 0.5);
  assert.equal(a.summary.cf.totalMs.mean, 40);
  assert.equal(compare(a, { ...a, rows: [{ ...r, totalMs: 10 }] }).cf.pairedDeltaMs.mean, -30);
  assert.throws(() => compare(a, { ...a, config: { mode: 'live' } }));
});

test('pinning never falls through to a different model or a configured paid provider', async () => {
  assert.deepEqual(correctionSchema, baseline);
  const model = 'openai/gpt-oss-120b',
    selection = { provider: 'groq', model };
  const trace = newTrace('test-id');
  const calls = [];
  const env = {
    GROQ_API_KEY: 'fake-key',
    GROQ_FREE_ZDR_VERIFIED: 'true',
    GEMINI_API_KEY: 'fake-paid',
    GEMINI_PAID_VERIFIED: 'true',
    GEMINI_ZDR_VERIFIED: 'true',
  };
  const store = {
    load: async () => [],
    recent: async () => [],
    reserve: async () => 1,
    finish: async () => {},
  };
  const ai = createAiProvider(
    (k) => env[k],
    store,
    async (url, options) => {
      assert.match(url, /^https:\/\/api.groq.com\//);
      if (!options.body)
        return Response.json({
          data: [model, 'openai/gpt-oss-20b'].map((id) => ({ id, active: true, context_window: 8000 })),
        });
      calls.push(JSON.parse(options.body).model);
      return Response.json({
        model,
        choices: [{ message: { content: 'bad-private-output' }, finish_reason: 'stop' }],
        usage: { prompt_time: 0.04, completion_time: 0.14, completion_tokens: 12, prompt_tokens: 7 },
      });
    },
    selection,
  );
  await assert.rejects(
    ai('diary')('private-input', correctionSchema, undefined, undefined, 'private-input', trace),
  );
  assert.deepEqual(calls, [model]);
  assert.equal(trace.attempts[0].status, 422);
  assert.equal(trace.attempts[0].completionMs, 140);
  assert.doesNotMatch(JSON.stringify(trace), /fake-key|private/);
  assert.ok(mismatch({ selection }, [{ task: 'diary', ...selection, reportedModel: 'wrong' }]));
  assert.ok(!mismatch({ selection }, trace.attempts));
});

test('offline runner repeats all synthetic cases without secrets, overwrites or live timings', () => {
  const dir = mkdtempSync(tmpdir() + '/diary-tests-');
  try {
    const cli = (...args) =>
      execFileSync(process.execPath, ['benchmark/diary/run.mjs', '--out', dir, ...args], {
        stdio: 'pipe',
      }).toString();
    for (let i = 0; i < 2; i++) cli('--repeat', '2', '--concurrency', '3');
    const files = readdirSync(dir).map((f) => dir + '/' + f);
    assert.equal(files.length, 2);
    const result = JSON.parse(readFileSync(files[0]));
    assert.equal(result.rows.length, 12);
    assert.equal(result.summary.route.totalMs, null);
    assert.equal(result.summary.route.missed, 0);
    assert.equal(result.config.legacyEnrichment, false);
    assert.throws(() => cli('--legacy-enrichment'), /only with --workflow/);
    assert.doesNotMatch(JSON.stringify(result), /corrected_text|公園|x-check/);
    assert.match(cli('--compare', ...files), /Matched/);
    cli('--cases', 'recovery', '--targets', 'groq120', '--workflow', '--label', 'recovery');
    const smoke = JSON.parse(
      readFileSync(dir + '/' + readdirSync(dir).find((f) => f.includes('-recovery-'))),
    );
    assert.equal(smoke.dataset, 'ja-recovery-1');
    assert.equal(smoke.rows.length, 1);
    assert.equal(smoke.summary.groq120.missed, 0);
    assert.equal(smoke.summary.groq120.meaningFlags, 0);
    assert.throws(() => compare(smoke, result), /Incompatible/);
    assert.throws(() => cli('--targets', 'gemini'));
    assert.throws(() => cli('--concurrency', '5'));
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test('database comparison keeps paired durations separate from inference', () => {
  const report = summarize([{ ok: true, attempts: [], quality: null, legacyMs: 145, combinedMs: 60 }]);
  assert.equal(report.combinedMs.p50, 60);
  assert.equal(report.legacyMs.p50, 145);
  assert.equal(report.providerMs, null);
  assert.equal(report.cost, null);
});

test('public catalog warmup cannot invoke inference or reserve an attempt', async () => {
  const urls = [];
  const ai = createAiProvider(
    (k) => (k === 'OPENROUTER_API_KEY' ? 'fixture' : undefined),
    { load: async () => [], recent: async () => [], reserve: () => assert.fail('reservation') },
    async (url, options) => {
      urls.push(url);
      assert.equal(options.body, undefined);
      return Response.json({ data: [] });
    },
  );
  ai.warmCatalogs();
  assert.equal(urls.length, 2);
  await assert.rejects(ai('diary')('synthetic'));
  assert.equal(urls.length, 2);
});

test('archived benchmark data contains only metadata and free routes', () => {
  const folder = 'benchmark/diary/samples/';
  for (const name of readdirSync(folder).filter((n) => n.endsWith('.json'))) {
    const raw = readFileSync(folder + name, 'utf8');
    assert.doesNotMatch(
      raw,
      /corrected_text|spelling_feedback|content_furigana|authorization|api_key|x-check|[ぁ-ん一-龠]/iu,
    );
    const data = JSON.parse(raw);
    for (const row of data.rows) {
      for (const attempt of row.attempts) {
        assert.equal(['cloudflare', 'groq', 'openrouter'].includes(attempt.provider), true);
        assert.ok(attempt.cost === 0 || attempt.cost === null);
      }
    }
  }
});

test('live benchmarks refuse the app project before deploying anything', () => {
  assert.throws(
    () =>
      execFileSync(process.execPath, ['benchmark/diary/run.mjs', '--live'], {
        env: { ...process.env, BENCH_PROJECT_REF: 'xmfmtudmvukdcpsvypjr', PATH: '' },
        stdio: 'pipe',
      }),
    /Production benchmarks disabled/,
  );
});

test('the coverage case scores missed fixes and explanations separately from raw note count', () => {
  const c = JSON.parse(readFileSync('benchmark/diary/coverage.json'));
  assert.equal(Array.from(c.text).length, 785);
  const edits = c.edits.map((n) => ({ ...n, reason: '문법 설명' }));
  assert.equal(
    edits.reduce((s, n) => s.replace(n.original, n.corrected), c.text),
    c.reference,
  );
  const partial = quality(c, { corrected_text: c.reference, spelling_feedback: edits.slice(0, 3) });
  assert.equal(partial.targets, 8);
  assert.equal(partial.targetHits, 8);
  assert.equal(partial.explainedTargets, 3);
  assert.equal(quality(c, { corrected_text: c.text, spelling_feedback: edits }).targetHits, 0);
  const all = quality(c, { corrected_text: c.reference, spelling_feedback: edits });
  assert.equal(all.explainedTargets, 8);
  assert.equal(all.anchorsLost, 0);
  assert.equal(all.nonReferenceChanges, false);
  assert.equal(all.readingsMatch, false);
  const text = edits.slice(0, 5).reduce((s, n) => s.replace(n.original, n.corrected), c.text);
  const marked = (s) => s.replace('昨日', '[昨日](きのう)');
  const answer = {
    corrected_text: text,
    content_furigana: marked(c.text),
    corrected_content_furigana: marked(text),
    spelling_feedback: edits.slice(0, 5),
  };
  const scored = quality(c, answer);
  assert.equal(scored.targetHits, 5);
  assert.equal(scored.nonReferenceChanges, false);
  assert.equal(scored.readingsMatch, true);
  const lost = quality(c, { ...answer, corrected_text: text.replace('よく', '') });
  assert.equal(lost.nonReferenceChanges, true);
  assert.equal(lost.readingsMatch, false);
  assert.equal(lost.anchorsLost, 0);
});
