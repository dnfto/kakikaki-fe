import { test } from 'node:test';
import assert from 'node:assert/strict';
import { saveCorrection } from '../supabase/functions/gemini-agent/diary-completion.ts';

test('commit retries a transient write, and stops at a superseded claim', async (t) => {
  t.mock.method(globalThis, 'setTimeout', (fn) => fn());
  for (const saved of [true, false]) {
    const calls = [];
    const result = await saveCorrection(async (include) => {
      calls.push(include);
      if (calls.length === 1) throw Error('private');
      return { status: 200, data: saved, error: null };
    }, true);
    assert.equal(result, saved);
    assert.deepEqual(calls, [true, true]);
  }
});

test('stale recommendation FK cannot discard the correction', async () => {
  const calls = [];
  const result = await saveCorrection(async (include) => {
    calls.push(include);
    return include
      ? { status: 409, data: null, error: { code: '23503' } }
      : { status: 200, data: true, error: null };
  }, true);
  assert.equal(result, true);
  assert.deepEqual(calls, [true, false]);
});

test('permanent, malformed or repeated database errors end safely without exposing content', async (t) => {
  t.mock.method(globalThis, 'setTimeout', (fn) => fn());
  for (const [status, count] of [
    [403, 1],
    [200, 1],
    [503, 2],
  ]) {
    let writes = 0;
    await assert.rejects(
      saveCorrection(async () => {
        writes++;
        return { status, data: null, error: status === 200 ? null : { message: 'private' } };
      }, false),
      { message: 'Diary completion unavailable' },
    );
    assert.equal(writes, count);
  }
});

test('first cancellation and final transport failure keep aggregate timing without private details', async (t) => {
  t.mock.method(globalThis, 'setTimeout', (fn) => fn());
  const stages = {};
  let writes = 0;
  await assert.rejects(
    saveCorrection(
      async () => {
        if (writes++) throw Error('private');
        return { status: 400, data: null, error: { code: '57014', message: 'private' } };
      },
      false,
      stages,
    ),
  );
  assert.equal(stages.saveAttempts, 2);
  assert.equal(stages.saveStatus, 0);
  assert.equal(stages.saveCanceled, 1);
  assert.equal(stages.saveTransportErrors, 1);
  assert.ok(stages.saveMs >= 0);
  assert.doesNotMatch(JSON.stringify(stages), /private/);
});
