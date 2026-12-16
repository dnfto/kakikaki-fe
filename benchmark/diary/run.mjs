import { parseArgs } from 'node:util';
import {
  readFileSync as read,
  writeFileSync as write,
  mkdtempSync,
  mkdirSync,
  rmSync,
  copyFileSync,
} from 'node:fs';
import { fileURLToPath } from 'node:url';
import { tmpdir } from 'node:os';
import { execFileSync } from 'node:child_process';
import { randomBytes, randomUUID, createHash } from 'node:crypto';
import { summarize, quality, sum, compare, mismatch } from './metrics.mjs';
const dir = fileURLToPath(new URL('.', import.meta.url));
const src = dir + '../../supabase/functions/gemini-agent/';
const { values: v, positionals } = parseArgs({
  allowPositionals: true,
  options: {
    'legacy-timeouts': { type: 'boolean' },
    'legacy-enrichment': { type: 'boolean' },
    trial: { type: 'boolean' },
    baseline: { type: 'boolean' },
    compact: { type: 'boolean' },
    live: { type: 'boolean' },
    workflow: { type: 'boolean' },
    review: { type: 'boolean' },
    targets: { type: 'string', default: 'route' },
    repeat: { type: 'string', default: '1' },
    concurrency: { type: 'string', default: '1' },
    gap: { type: 'string', default: '0' },
    cases: { type: 'string' },
    out: { type: 'string', default: dir + 'results' },
    compare: { type: 'boolean' },
    label: { type: 'string', default: 'run' },
  },
});
const hash = (x) => createHash('sha256').update(x).digest();
// Keep the six historical cases and their comparison hash unchanged.
const singleCase = v.cases === 'recovery' || v.cases === 'coverage';
const datasetBytes = read(dir + (singleCase ? v.cases + '.json' : 'cases.json'));
const parsed = JSON.parse(datasetBytes);
const dataset = singleCase ? { version: parsed.version, cases: [parsed] } : parsed;
const models = {
  groq120: ['groq', 'openai/gpt-oss-120b'],
  groq20: ['groq', 'openai/gpt-oss-20b'],
  cf: ['cloudflare', '@cf/openai/gpt-oss-120b'],
  groq: ['groq'],
  openrouter: ['openrouter'],
  route: [],
  lookup: [],
};
function display(r) {
  console.log(r.timestamp, r.config.label, r.config.mode);
  for (const [k, s] of Object.entries(r.summary)) console.log(k, JSON.stringify(s));
}
if (v.compare) {
  if (!positionals.length) throw Error('Pass result JSON paths');
  const reports = positionals.map((path) => JSON.parse(read(path)));
  for (const report of reports) display(report);
  for (const report of reports.slice(1)) console.log('Matched', JSON.stringify(compare(reports[0], report)));
  process.exit(0);
}
const targets = v.targets.split(',').map((key) => {
  if (!Object.hasOwn(models, key)) throw Error('Unknown free target');
  const [provider, model] = models[key];
  return { key, selection: provider ? { provider, model } : undefined };
});
if (v.cases && v.cases.split(',').some((id) => !dataset.cases.some((c) => c.id === id)))
  throw Error('Unknown synthetic case');
if (v.targets.includes('lookup') && (!v.live || v.targets !== 'lookup' || v.workflow || v.cases))
  throw Error('Use --live --targets lookup alone');
if (v['legacy-enrichment'] && !v.workflow) throw Error('Use --legacy-enrichment only with --workflow');
const cases =
  v.targets === 'lookup'
    ? [{ id: 'missing', text: '' }]
    : dataset.cases.filter((x) => !v.cases || v.cases.split(',').includes(x.id));
const repeat = Number(v.repeat),
  concurrency = Number(v.concurrency),
  gap = Number(v.gap);
if (
  !/^[\w-]{1,40}$/.test(v.label) ||
  !cases.length ||
  ![repeat, concurrency, gap].every(Number.isSafeInteger) ||
  repeat < 1 ||
  repeat > 20 ||
  concurrency < 1 ||
  concurrency > 4 ||
  gap < 0 ||
  gap > 300 ||
  targets.length > 6 ||
  new Set(targets.map((t) => t.key)).size !== targets.length
)
  throw Error('Invalid run configuration');
const timestamp = new Date().toISOString();
const source = (file) => src + file;
const harnessSha256 = hash(
  Buffer.concat(
    ['edge.ts', 'run.mjs', 'metrics.mjs', 'baseline.ts', 'trial.ts', 'compact.ts'].map((f) => read(dir + f)),
  ),
).toString('hex');
const rev = hash(
  Buffer.concat(
    ['ai-provider.ts', 'providers.ts', 'ai-store.ts', 'diary-prompts.ts', 'diary-recommendations.ts'].map(
      (f) => read(source(f)),
    ),
  ),
).toString('hex');
if ([v.baseline, v.trial, v.compact].filter(Boolean).length > 1)
  throw Error('Select only one prompt variant');
const config = {
  harnessSha256,
  legacyTimeouts: !!v['legacy-timeouts'],
  legacyEnrichment: !!v['legacy-enrichment'],
  trial: !!v.trial,
  compact: !!v.compact,
  baseline: !!v.baseline,
  label: v.label,
  mode: v.live ? 'live' : 'fixture',
  targets,
  repeat,
  concurrency,
  gap,
  workflow: !!v.workflow,
  language: 'ko',
  caseIds: cases.map((x) => x.id),
  sourceSha256: rev,
  datasetSha256: hash(datasetBytes).toString('hex'),
};
const report = { timestamp, dataset: dataset.version, config, rows: [], summary: {} };
const project = process.env.BENCH_PROJECT_REF;
if (v.live && !/^[a-z0-9]{20}$/.test(project ?? '')) throw Error('Set BENCH_PROJECT_REF explicitly');
// The deployed app shares provider quotas and cooldowns with every function
// in this project. Never run synthetic inference against that pool.
if (v.live && project === 'xmfmtudmvukdcpsvypjr')
  throw Error('Production benchmarks disabled. Use a dedicated test project.');
const slug = 'diary-bench-' + randomBytes(6).toString('hex'),
  token = randomBytes(32).toString('hex');
const path = v.out + '/' + timestamp.replaceAll(':', '-') + '-' + v.label + '-' + slug.slice(-12);
mkdirSync(v.out, { recursive: true });
const scratch = mkdtempSync(tmpdir() + '/kaki-bench-');
const cli = (command, ...args) =>
  execFileSync(
    'supabase',
    ['functions', command, slug, '--workdir', scratch, '--project-ref', project, ...args],
    { stdio: 'inherit' },
  );
let deployed = false,
  stop = false;
process.on('SIGINT', () => {
  stop = true;
});
process.on('SIGTERM', () => {
  stop = true;
});
function deploy() {
  const d = scratch + '/supabase/functions/' + slug + '/';
  mkdirSync(d, { recursive: true });
  for (const file of [
    'ai-provider.ts',
    'providers.ts',
    'ai-store.ts',
    'diary-prompts.ts',
    'diary-recommendations.ts',
  ])
    copyFileSync(source(file), d + file);
  const variant = v.baseline ? 'baseline.ts' : v.trial ? 'trial.ts' : v.compact ? 'compact.ts' : null;
  if (variant)
    write(
      d + variant,
      read(dir + variant, 'utf8').replaceAll('../../supabase/functions/gemini-agent/', './'),
    );
  write(
    d + 'index.ts',
    read(dir + 'edge.ts', 'utf8').replace(
      './diary-prompts.ts',
      variant ? './' + variant : './diary-prompts.ts',
    ),
  );
  const plan = {
    legacyTimeouts: config.legacyTimeouts,
    legacyEnrichment: config.legacyEnrichment,
    trial: config.trial,
    targets,
    cases: cases.map(({ id, text }) => ({ id, text })),
    proof: [...hash(token)].join('.'),
    expires: Date.now() + 3600000,
    workflow: config.workflow,
  };
  write(
    d + 'plan.ts',
    Object.entries(plan)
      .map(([k, val]) => 'export const ' + k + '=' + JSON.stringify(val) + ';')
      .join('\n'),
  );
  console.log('Temporary function', slug);
  cli('deploy', '--no-verify-jwt', '--use-api');
  deployed = true;
}
async function one(item, target, iteration) {
  const requestId = randomUUID(),
    start = performance.now();
  let data;
  if (v.live) {
    try {
      const res = await fetch('https://' + project + '.supabase.co/functions/v1/' + slug, {
        method: 'POST',
        redirect: 'error',
        signal: AbortSignal.timeout(100000),
        headers: { 'Content-Type': 'application/json', 'x-check': token },
        body: JSON.stringify({ id: item.id, target: target.key, requestId, reverse: iteration % 2 === 0 }),
      });
      if (!res.ok) throw Error();
      data = await res.json();
      if (data.requestId !== requestId) throw Error();
    } catch {
      data = { ok: false, error: 'transport' };
    }
  } else data = { ok: true, result: { corrected_text: item.reference, spelling_feedback: [] } };
  const totalMs = v.live ? performance.now() - start : null;
  const { result, trace, ...base } = data;

  const attempts = trace?.attempts ?? [];
  const corrections = attempts.filter((a) => a.task === 'diary');
  const primary = corrections.filter((a) => !a.validation?.audit).at(-1);
  const mismatched = v.live && base.ok && mismatch(target, attempts);
  const row = {
    ...base,
    requestId,
    skipped: trace?.skipped ?? [],
    transportMs: Number.isFinite(base.serverMs) ? totalMs - base.serverMs : null,
    id: item.id,
    target: target.key,
    iteration,
    attempts,
    totalMs,
    ok: !!base.ok && !mismatched,
    fallback: ['diary', 'grammar', 'enrichment'].some(
      (t) => attempts.filter((a) => a.task === t && !a.validation?.audit).length > 1,
    ),
    audit: corrections.some((a) => a.validation?.audit),
    model: primary?.reportedModel ?? primary?.model ?? null,
    provider: primary?.provider ?? null,
    discoveryMs: trace?.discoveryMs,
    quotaMs: trace?.quotaMs,
    accountingMs: trace?.accountingMs,
    ttftMs: null,
    meaningfulMs: null,
    quality: quality(item, result),
  };
  if (mismatched) row.error = 'model_mismatch';
  if (!row.ok && !row.error) row.error = corrections.length ? 'attempt_failed' : 'unavailable';
  for (const key of ['providerMs', 'parseMs', 'promptMs', 'completionMs', 'input', 'output', 'cost'])
    row[key] = sum(attempts, key);
  if (v.review && result)
    write(
      path + '-' + item.id + '-' + target.key + '-' + iteration + '.review.json',
      JSON.stringify(result, null, 2),
      { flag: 'wx', mode: 0o600 },
    );
  report.rows.push(row);
  console.log(
    item.id,
    target.key,
    row.ok ? 'ok' : (row.error ?? 'unavailable'),
    row.model,
    Math.round(totalMs ?? 0),
  );
}
try {
  if (v.live) deploy();
  const jobs = Array.from({ length: repeat }, (_, i) =>
    cases.flatMap((item) => targets.map((t) => () => one(item, t, i + 1))),
  ).flat();
  for (let i = 0; i < jobs.length && !stop; i += concurrency) {
    for (let left = i ? gap : 0; left > 0 && !stop; left--) await new Promise((r) => setTimeout(r, 1000));
    if (stop) break;
    await Promise.allSettled(jobs.slice(i, i + concurrency).map((run) => run())).then((out) => {
      const failed = out.find((x) => x.status === 'rejected');
      if (failed) throw failed.reason;
    });
  }
} finally {
  try {
    if (report.rows.length) {
      for (const t of targets)
        report.summary[t.key] = summarize(report.rows.filter((r) => r.target === t.key));
      report.excluded = repeat * targets.length * cases.length - report.rows.length;
      write(path + '.json', JSON.stringify(report, null, 2), { flag: 'wx', mode: 0o600 });
      console.log('Results', path + '.json');
      display(report);
    }
  } finally {
    try {
      if (deployed) cli('delete', '--yes');
    } finally {
      rmSync(scratch, { recursive: true, force: true });
    }
  }
}
