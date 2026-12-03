export const offlineDiaryFeedbackCompleted = 'offline_diary_feedback_completed';

type OfflineFeedbackRecord = {
  user_id: string;
  request_id: string;
  diary_id: string;
};

type OfflineFeedbackPushServices = {
  claim: (record: OfflineFeedbackRecord) => Promise<boolean>;
  send: (userId: string, diaryId: string) => Promise<boolean>;
};

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function isUuid(value: unknown): value is string {
  return typeof value === 'string' && value.length === 36 && uuidPattern.test(value);
}

function readRecord(record: unknown): OfflineFeedbackRecord | null {
  if (record === null || typeof record !== 'object' || Array.isArray(record)) return null;
  const { user_id, request_id, diary_id } = record as Record<string, unknown>;
  if (!isUuid(user_id) || !isUuid(request_id) || !isUuid(diary_id)) return null;
  return { user_id, request_id, diary_id };
}

export async function handleOfflineDiaryFeedbackPush(
  request: Request,
  body: unknown,
  secret: string | undefined,
  createServices: () => OfflineFeedbackPushServices,
): Promise<Response> {
  if (!secret || request.headers.get('x-diary-webhook-secret') !== secret) {
    return new Response('Unauthorized', { status: 401 });
  }
  const record = readRecord(body);
  if (!record) return new Response('Invalid offline feedback event', { status: 400 });

  let services: OfflineFeedbackPushServices;
  try {
    services = createServices();
    if (!await services.claim(record)) {
      return new Response('No offline feedback notification claimed');
    }
  } catch {
    console.error('Offline diary feedback push claim failed');
    return new Response('Unable to claim offline feedback notification', { status: 500 });
  }

  try {
    if (await services.send(record.user_id, record.diary_id)) {
      return new Response('Offline feedback notification sent');
    }
  } catch {
    console.error('Offline diary feedback push failed');
  }
  // The diary is already saved and this event has been claimed once.
  return new Response('Offline feedback notification skipped');
}

export function diaryFeedbackCompletionMessage(token: string, diaryId: string) {
  return {
    message: {
      token,
      notification: {
        title: '✨AI 피드백이 완료되었어요✨',
        body: '어떤 표현을 추천했을까요? 지금 확인해 보세요!',
      },
      data: {
        type: 'diary_feedback_completed',
        diaryId,
      },
      android: {
        priority: 'high',
        notification: { sound: 'default' },
      },
      apns: {
        payload: { aps: { 'content-available': 1, sound: 'default' } },
      },
    },
  };
}
