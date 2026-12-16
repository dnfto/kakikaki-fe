import type { RouteTrace } from './ai-provider.ts';

// Do not persist request payloads, free-form errors, model replies or quotes.
// Each ticket joins to the quota ledger, even if finish_ai_attempt timed out.
export function diaryDiagnostics(
  trace: RouteTrace,
  phase: string,
  outcome: string,
  stages: Record<string, number>,
  elapsed: number,
) {
  return {
    phase,
    routeError: trace.routeError,
    outcome,
    elapsedMs: Math.round(elapsed),
    dispatchMs: stages.dispatchMs,
    saveStatus: stages.saveStatus,
    saveAttempts: stages.saveAttempts,
    failureRecorded: stages.failureRecorded,
    skipped: trace.skipped.slice(0, 12).map(({ provider, reason }) => ({ provider, reason })),
    attempts: trace.attempts.map((a) => ({
      ticket: a.ticket,
      http: a.httpStatus,
      status: a.status,
      kind: a.failureKind,
      providerMs: Math.round(a.providerMs),
      accountingPending: a.accountingPending,
      review: a.validation?.review,
      received: a.validation?.received,
      retained: a.validation?.retained,
      localeRejected: a.validation?.localeRejected,
      noteFailure: a.validation?.noteFailure,
      dictionaryRuby: a.validation?.dictionaryRuby,
    })),
  };
}

// A missed acknowledgement may be retried because the first write wins.
// Observability must never fail an otherwise successful correction.
export async function recordDiagnostics(
  write: () => PromiseLike<{ data: unknown; error: unknown }>,
): Promise<boolean> {
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const response = await write();
      if (!response.error) return response.data === true;
    } catch {
      // Never log a transport error containing a request body.
    }
  }
  return false;
}
