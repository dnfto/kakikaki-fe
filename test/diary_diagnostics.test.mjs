import { test } from 'node:test';
import assert from 'node:assert/strict';
import { diaryDiagnostics, recordDiagnostics } from '../supabase/functions/gemini-agent/diary-diagnostics.ts';

test('only operational metadata survives and independent validation is distinct from HTTP status', () => {
  const summary = diaryDiagnostics({
    requestId: 'client-id', content: 'private', skipped: [],
    attempts: [{
      ticket:'ledger-id', httpStatus: 200, status: 422, failureKind:'diary_language',
      providerMs: 1754.2, accountingPending:true, raw:'private',
      validation: { received:2, localeRejected:2, reason:'private' },
    }],
  }, 'correction','failed',{ failureRecorded:1, untrusted:'private' },10406.7);
  assert.doesNotMatch(JSON.stringify(summary),/private|client-id/);
  assert.equal(summary.attempts[0].http,200);
  assert.equal(summary.attempts[0].status,422);
  assert.equal(summary.attempts[0].localeRejected,2);
  assert.equal(summary.attempts[0].accountingPending,true);
  assert.equal(summary.attempts[0].ticket,'ledger-id');
  assert.equal(summary.elapsedMs,10407);
  const empty = diaryDiagnostics({ routeError:'health_unavailable', attempts:[],skipped:[] },
    'correction','failed',{},100);
  assert.equal(empty.routeError,'health_unavailable');
  assert.deepEqual(empty.attempts,[]);
});

test('a lost acknowledgement retries once and telemetry failure never rejects', async () => {
  let calls = 0;
  assert.equal(await recordDiagnostics(async () => {
    if (++calls === 1) throw Error('private');
    return {data:true,error:null};
  }),true);
  assert.equal(calls,2);
  assert.equal(await recordDiagnostics(async () => ({data:false,error:null})),false);
  assert.equal(await recordDiagnostics(async () => {throw Error('private');}),false);
});
