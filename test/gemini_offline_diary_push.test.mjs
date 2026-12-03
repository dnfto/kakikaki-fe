import assert from 'node:assert/strict';
import test from 'node:test';
import {
  diaryFeedbackCompletionMessage,
  handleOfflineDiaryFeedbackPush,
} from '../supabase/functions/gemini-agent/diary-feedback-push.ts';

const secret = 'webhook-secret';
const record = {
  user_id: '00000000-0000-4000-8000-000000000001',
  request_id: '00000000-0000-4000-8000-000000000002',
  diary_id: '00000000-0000-4000-8000-000000000003',
};

function request(headers) {
  return new Request('https://example.test/functions/v1/gemini-agent', {
    method: 'POST',
    headers,
  });
}

const authorized = request({ 'x-diary-webhook-secret': secret });
const unexpected = () => assert.fail('An invalid event must not open a service connection');

test('offline notification requires the configured webhook secret', async () => {
  for (const [incoming, expected] of [
    [request({ authorization: 'Bearer service-role-key' }), secret],
    [request({ 'x-diary-webhook-secret': 'wrong-secret' }), secret],
    [authorized, undefined],
  ]) {
    const response = await handleOfflineDiaryFeedbackPush(incoming, record, expected, unexpected);
    assert.equal(response.status, 401);
  }
});

test('validates each UUID before any service call', async () => {
  for (const invalid of [
    null,
    { ...record, user_id: 4 },
    { ...record, request_id: '' },
    { ...record, diary_id: record.diary_id + '\n' },
  ]) {
    const response = await handleOfflineDiaryFeedbackPush(authorized, invalid, secret, unexpected);
    assert.equal(response.status, 400);
  }
});

test('sends only for a successful claim and only to the recorded owner', async () => {
  let claimed = false;
  const sent = [];
  const services = () => ({
    async claim(event) {
      assert.deepEqual(event, record);
      if (claimed) return false;
      claimed = true;
      return true;
    },
    async send(userId, diaryId) {
      assert.equal(claimed, true);
      sent.push([userId, diaryId]);
      return true;
    },
  });

  const results = await Promise.all([
    handleOfflineDiaryFeedbackPush(authorized, {
      ...record,
      content: 'private diary text',
    }, secret, services),
    handleOfflineDiaryFeedbackPush(authorized, record, secret, services),
  ]);
  assert.deepEqual(results.map(response => response.status), [200, 200]);
  assert.deepEqual(sent, [[record.user_id, record.diary_id]]);
  const { message } = diaryFeedbackCompletionMessage('device-token', record.diary_id);
  assert.equal(message.token, 'device-token');
  assert.deepEqual(message.data, {
    type: 'diary_feedback_completed',
    diaryId: record.diary_id,
  });
  assert.doesNotMatch(JSON.stringify(message), /private diary text|user_id|request_id/);
});

test('reports failure to claim and keeps notification failures best effort', async t => {
  t.mock.method(console, 'error', () => {});
  const unavailable = await handleOfflineDiaryFeedbackPush(authorized, record, secret, () => ({
    async claim() { throw new Error('Private DB error'); },
    send: unexpected,
  }));
  assert.equal(unavailable.status, 500);
  assert.doesNotMatch(await unavailable.text(), /Private DB error/);

  for (const send of [
    async () => false,
    async () => { throw new Error('Private Firebase error'); },
  ]) {
    const skipped = await handleOfflineDiaryFeedbackPush(authorized, record, secret, () => ({
      async claim() { return true; },
      send,
    }));
    assert.equal(skipped.status, 200);
    assert.match(await skipped.text(), /skipped/);
  }
});
