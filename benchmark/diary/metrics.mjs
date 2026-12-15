export function stats(values) {
  const a = values.filter(Number.isFinite).sort((x, y) => x - y),
    n = a.length;
  if (!n) return null;
  const round = (x) => Math.round(x * 100) / 100;
  return {
    n,
    mean: round(a.reduce((s, x) => s + x, 0) / n),
    p50: round((a[Math.floor((n - 1) / 2)] + a[Math.floor(n / 2)]) / 2),
    p95: round(a[Math.ceil(0.95 * n) - 1]),
    min: round(a[0]),
    max: round(a.at(-1)),
  };
}
export function quality(c, result) {
  if (!result) return null;
  const text = result.corrected_text;
  const missing = c.fix.filter((x) => !new RegExp(x, 'u').test(text)).length;
  return {
    missing,
    anchorsLost: c.anchors.filter((x) => !new RegExp(x, 'u').test(text)).length,
    languageFlags: result.spelling_feedback.filter((n) => !/[가-힣]/u.test(n.reason)).length,
    originalHasRuby: /\[.+?\]\(.+?\)/u.test(result.content_furigana ?? ''),
    exact: text === c.reference,
    overedit: c.fix.length === 0 && text !== c.text,
    unchangedNotes: result.spelling_feedback.filter((n) => n.original === n.corrected).length,
    notes: result.spelling_feedback.length,
    unexplained: c.fix.length > 0 && !result.spelling_feedback.length,
  };
}
export function sum(a, key) {
  return !a.length || a.some((x) => !Number.isFinite(x[key])) ? null : a.reduce((s, x) => s + x[key], 0);
}
export function summarize(rows) {
  const ok = rows.filter((r) => r.ok),
    q = ok.map((r) => r.quality).filter(Boolean),
    n = rows.length;
  const rate = (count) => (n ? count / n : null);
  const timing = {};
  for (const k of [
    'legacyMs', 'combinedMs', 'totalMs',
    'transportMs',
    'initMs',
    'serverMs',
    'providerMs',
    'parseMs',
    'discoveryMs',
    'quotaMs',
    'accountingMs',
    'postMs',
    'correctionMs',
    'recommendationMs',
    'promptMs',
    'completionMs',
    'ttftMs',
    'meaningfulMs',
    'input',
    'output',
    'cost',
  ])
    timing[k] = stats(ok.map((r) => r[k]));
  return {
    n,
    success: ok.length,
    failures: n - ok.length,
    successRate: rate(ok.length),
    errorRate: rate(n - ok.length),
    fallbackRate: rate(rows.filter((r) => r.fallback).length),
    failedLatency: stats(rows.filter((r) => !r.ok).map((r) => r.totalMs)),
    exact: q.filter((v) => v.exact).length,
    missed: q.reduce((s, v) => s + v.missing, 0),
    redundantNotes: q.filter((v) => v.unchangedNotes).length,
    localeFlags: q.filter((v) => v.languageFlags).length,
    unexplained: q.filter((v) => v.unexplained).length,
    overedits: q.filter((v) => v.overedit).length,
    meaningFlags: q.filter((v) => v.anchorsLost).length,
    schemaFailures: rows.flatMap((r) => r.attempts).filter((a) => a.status === 422).length,
    enrichmentFailures: ok.filter((r) => r.missingCount && !r.enriched).length,
    ...timing,
  };
}

export function compare(a, b) {
  const keys = ['mode', 'workflow', 'language', 'datasetSha256'];
  if (keys.some((k) => a.config[k] !== b.config[k])) throw Error('Incompatible datasets or modes');
  const pairs = {};
  for (const key of Object.keys(a.summary)) {
    if (!b.summary[key]) continue;
    const usable = (r) => r.ok && r.target === key && Number.isFinite(r.totalMs);
    const differences = [];
    for (const row of a.rows.filter(usable)) {
      const other = b.rows.find(
        (r) =>
          usable(r) &&
          r.id === row.id &&
          r.iteration === row.iteration &&
          r.provider === row.provider &&
          r.model === row.model,
      );
      if (other) differences.push(other.totalMs - row.totalMs);
    }
    pairs[key] = {
      pairedDeltaMs: stats(differences),
      before: a.summary[key].success,
      after: b.summary[key].success,
    };
  }
  return pairs;
}

export function mismatch(target, attempts) {
  const { provider, model } = target.selection ?? {};
  return (
    !!provider &&
    (!attempts.some((a) => a.task === 'diary') ||
      attempts.some(
        (a) =>
          a.provider !== provider ||
          (model && (a.model !== model || (a.reportedModel && a.reportedModel !== model))),
      ))
  );
}
