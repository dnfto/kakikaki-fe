import test from 'node:test';
import assert from 'node:assert/strict';
import { embedQuery } from '../supabase/functions/dictionary-semantic/provider.ts';

test('paid E5 queries fail before making an embedding request', async () => {
  let calls = 0;
  await assert.rejects(embedQuery('query', 'key', async () => { calls++; }), /Free embedding unavailable/);
  assert.equal(calls, 0);
});
