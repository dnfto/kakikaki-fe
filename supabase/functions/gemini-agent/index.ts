// @ts-ignore
declare const Deno: any;

// @ts-ignore
import { createClient, type SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2.39.3';
import {
  extractRecommendationKeys,
  localizedRecommendations,
  providerErrorStatus,
  resolveRecommendations,
} from './diary-recommendations.ts';
import {
  diaryFeedbackCompletionMessage,
  handleOfflineDiaryFeedbackPush,
  offlineDiaryFeedbackCompleted,
} from './diary-feedback-push.ts';
import { createAiProvider, newTrace } from './ai-provider.ts';
import { diaryDiagnostics, recordDiagnostics } from './diary-diagnostics.ts';
import { saveCorrection } from './diary-completion.ts';

import { healthStore } from './ai-store.ts';
import { correctionPrompt, correctionSchema, correctionSystem } from './diary-prompts.ts';
const initStart = performance.now();
const service = createClient(Deno.env.get('SUPABASE_URL'), Deno.env.get('SUPABASE_SERVICE_ROLE_KEY'), {
  auth: { persistSession: false, autoRefreshToken: false },
});
const env = (name: string) => Deno.env.get(name);
const ai = createAiProvider(env, healthStore(service, env), fetch, undefined, false, async (words) => {
  // A service-role POST keeps extracted terms out of URLs. Recommendation
  // eligibility must never hide a valid dictionary reading.
  const { data, error } = await service
    .rpc('diary_readings', { p_words: words })
    .abortSignal(AbortSignal.timeout(1200));
  return !error && Array.isArray(data) ? data : [];
});

function base64UrlEncode(bytes: Uint8Array): string {
  // Uint8Array -> binary string -> base64 -> url-safe(base64url)
  let binary = '';
  for (let i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i]);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

function pemToArrayBuffer(pem: string): ArrayBuffer {
  const normalized = pem
    .replace(/-----BEGIN [^-]+-----/g, '')
    .replace(/-----END [^-]+-----/g, '')
    .replace(/\s+/g, '');

  const binary = atob(normalized);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes.buffer;
}

async function getFirebaseAccessToken(): Promise<string | null> {
  const projectId = Deno.env.get('FIREBASE_PROJECT_ID');
  const clientEmail = Deno.env.get('FIREBASE_CLIENT_EMAIL');
  const privateKeyPem = Deno.env.get('FIREBASE_PRIVATE_KEY');

  if (!projectId || !clientEmail || !privateKeyPem) return null;

  const privateKey = privateKeyPem.replace(/\\n/g, '\n');

  const header = { alg: 'RS256', typ: 'JWT' };
  const now = Math.floor(Date.now() / 1000);
  const payload = {
    iss: clientEmail,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    exp: now + 3600,
    iat: now,
  };

  const encodedHeader = base64UrlEncode(new TextEncoder().encode(JSON.stringify(header)));
  const encodedPayload = base64UrlEncode(new TextEncoder().encode(JSON.stringify(payload)));
  const signatureInput = `${encodedHeader}.${encodedPayload}`;

  const keyData = await crypto.subtle.importKey(
    'pkcs8',
    pemToArrayBuffer(privateKey),
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );

  const signature = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    keyData,
    new TextEncoder().encode(signatureInput),
  );

  const encodedSignature = base64UrlEncode(new Uint8Array(signature));
  const jwt = `${signatureInput}.${encodedSignature}`;

  const tokenRes = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: `grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=${jwt}`,
  });

  if (!tokenRes.ok) {
    console.error('FCM OAuth token fetch failed:', tokenRes.status);
    return null;
  }

  const tokenData = await tokenRes.json();
  return tokenData?.access_token ?? null;
}

async function sendDiaryFeedbackCompletedPush(
  supabase: SupabaseClient,
  userId: string,
  diaryId: string,
): Promise<boolean> {
  const projectId = Deno.env.get('FIREBASE_PROJECT_ID');
  if (!projectId) return false;

  const { data, error } = await supabase.from('users').select('fcm_token').eq('id', userId).maybeSingle();
  if (error) throw error;
  const fcmToken = data?.fcm_token;
  if (typeof fcmToken !== 'string' || !fcmToken.trim()) return false;

  const accessToken = await getFirebaseAccessToken();
  if (!accessToken) return false;
  const response = await fetch(`https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${accessToken}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(diaryFeedbackCompletionMessage(fcmToken, diaryId)),
  });
  if (!response.ok) console.error('FCM completion push failed:', response.status);
  return response.ok;
}

const initMs = performance.now() - initStart;
let first = true;
Deno.serve(async (req: Request) => {
  const serverStartedAt = Date.now();
  const started = performance.now();
  const cold = first;
  first = false;
  let trace: ReturnType<typeof newTrace> | undefined;
  const stages: Record<string, number> = {};
  let outcome = 'failed';
  let phase = 'claim';
  let persist: Promise<boolean> | undefined;
  let submissionId: string | undefined;
  const snapshot = () => {
    if (persist || !claimedDiary || !trace || !submissionId) return;
    const params = {
      p_user_id: claimedDiary.userId,
      p_diary_id: claimedDiary.id,
      p_request_id: submissionId,
      p_summary: diaryDiagnostics(trace, phase, outcome, stages, performance.now() - started),
    };
    persist = recordDiagnostics(() =>
      service.rpc('record_diary_inference', params).abortSignal(AbortSignal.timeout(1200)),
    );
  };

  if (req.method === 'OPTIONS') {
    return new Response('ok', {
      headers: {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'POST, OPTIONS',
        'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
      },
    });
  }

  if (req.method !== 'POST') return new Response('Method not allowed', { status: 405 });

  let payload: any = null;
  let claimedDiary: { id: string; userId: string; content: string } | null = null;

  try {
    try {
      payload = await req.json();
      stages.bodyReadyMs = performance.now() - started;
    } catch {
      payload = null;
    }

    const record = payload?.record;

    if (payload?.type === offlineDiaryFeedbackCompleted) {
      return await handleOfflineDiaryFeedbackPush(req, record, Deno.env.get('DIARY_WEBHOOK_SECRET'), () => {
        const supabase = createClient(
          Deno.env.get('SUPABASE_URL') ?? '',
          Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '',
        );
        return {
          async claim(event) {
            const { data, error } = await supabase.rpc('claim_offline_diary_feedback_push', {
              p_user_id: event.user_id,
              p_request_id: event.request_id,
              p_diary_id: event.diary_id,
            });
            if (error) throw error;
            return data === true;
          },
          send: (userId, diaryId) => sendDiaryFeedbackCompletedPush(supabase, userId, diaryId),
        };
      });
    }

    if (
      record?.feedback_status === 'pending' &&
      typeof record.id === 'string' &&
      typeof record.user_id === 'string'
    ) {
      const diary_id = record.id;
      const user_id = record.user_id;

      const supabaseKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
      const webhookSecret = Deno.env.get('DIARY_WEBHOOK_SECRET');
      const authorized =
        (supabaseKey && req.headers.get('authorization') === `Bearer ${supabaseKey}`) ||
        (webhookSecret && req.headers.get('x-diary-webhook-secret') === webhookSecret);
      if (!authorized) return new Response('Unauthorized', { status: 401 });
      const supabase = service;

      // The webhook carries identifiers only. Load the current row under the
      // same lock as the status transition. Accept old events during rollout.
      trace = newTrace(crypto.randomUUID(), serverStartedAt);
      ai.warmCatalogs();
      const claimStart = performance.now();
      const { data: claim, error: claimError } = await supabase.rpc('claim_diary_for_inference', {
        p_diary_id: diary_id,
        p_user_id: user_id,
        p_previous_content: typeof record.content === 'string' ? record.content : null,
      });
      if (claimError) throw claimError;
      if (!claim) {
        outcome = 'unclaimed';
        return new Response('No diary analysis claimed', { status: 200 });
      }
      stages.claimMs = performance.now() - claimStart;
      if (Number.isFinite(claim.dispatch_ms)) stages.dispatchMs = claim.dispatch_ms;
      trace = newTrace(
        /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(claim.request_id)
          ? claim.request_id
          : crypto.randomUUID(),
        serverStartedAt,
      );
      submissionId = claim.request_id;
      trace.captureTickets = true;
      phase = 'correction';
      const correctionStart = performance.now();
      const { content, language_code } = claim;
      claimedDiary = { id: diary_id, userId: user_id, content };

      const diaryModel = ai('diary');
      const prompt = correctionPrompt(content, language_code);
      const raw = await diaryModel(
        prompt,
        correctionSchema,
        correctionSystem,
        user_id,
        content,
        trace,
      ).finally(() => {
        stages.correctionMs = performance.now() - correctionStart;
      });
      phase = 'decode';
      const postStart = performance.now();
      const parsed = JSON.parse(raw);

      const correctionNotes = parsed.spelling_feedback.map((note: any) => ({
        original: note?.original || '',
        corrected: note?.corrected || '',
        reason: note?.reason || '',
      }));
      stages.edits = correctionNotes.filter(
        (n: { original: string; corrected: string }) => n.original !== n.corrected,
      ).length;
      const keys = extractRecommendationKeys(parsed.recommendations);
      stages.recommendationKeys = keys.length;
      phase = 'recommendations';
      const lookupStart = performance.now();
      stages.postMs = lookupStart - postStart;
      stages.enrichmentMs = 0;
      // Missing terms are supplemented inside complete_diary_analysis.
      // Do not spend another inference slot or hold up a validated review.
      const resolved = await resolveRecommendations(supabase, keys);

      const { wordIds, grammarIds } = await localizedRecommendations(supabase, resolved, language_code);
      // These are counts before the completion trigger supplements the list.
      stages.resolvedSuggestions = resolved.wordIds.length + resolved.grammarIds.length;
      stages.localizedSuggestions = wordIds.length + grammarIds.length;
      phase = 'save';
      const saveStart = performance.now();
      stages.recommendationMs = saveStart - lookupStart;
      const completed = await saveCorrection(
        (includeRecommendations) =>
          supabase
            .rpc('complete_diary_analysis', {
              p_diary_id: diary_id,
              p_user_id: user_id,
              p_content: content,
              p_corrected: parsed.corrected_text,
              p_original_furigana: parsed.content_furigana ?? '',
              p_corrected_furigana:
                parsed.corrected_text === content
                  ? (parsed.content_furigana ?? '')
                  : (parsed.corrected_content_furigana ?? ''),
              p_notes: correctionNotes,
              p_word_ids: includeRecommendations ? wordIds : [],
              p_grammar_ids: includeRecommendations ? grammarIds : [],
            })
            .abortSignal(AbortSignal.timeout(5000)),
        wordIds.length + grammarIds.length > 0,
        stages,
      );
      stages.saveAckMs = performance.now() - started;
      outcome = completed ? 'completed' : 'superseded';
      snapshot();
      if (!completed) return new Response('Diary is no longer processing', { status: 200 });

      try {
        await sendDiaryFeedbackCompletedPush(supabase, user_id, String(diary_id));
      } catch {
        console.error('FCM push failed');
      }

      // pg_net retains HTTP responses. Never echo the correction to the queue.
      return new Response(null, { status: 204 });
    }

    if (typeof payload?.message === 'string' && payload.message.trim()) {
      const token = req.headers.get('authorization')?.match(/^Bearer (\S+)$/i)?.[1];
      if (!token)
        return new Response('Unauthorized', { status: 401, headers: { 'Access-Control-Allow-Origin': '*' } });

      const supabase = createClient(Deno.env.get('SUPABASE_URL'), Deno.env.get('SUPABASE_ANON_KEY'));
      const { data, error } = await supabase.auth.getUser(token);
      if (error || !data.user)
        return new Response('Unauthorized', { status: 401, headers: { 'Access-Control-Allow-Origin': '*' } });

      const message = payload.message.trim();
      if (message.length > 4096) {
        return new Response(JSON.stringify({ error: 'message_too_long' }), {
          status: 413,
          headers: { 'Access-Control-Allow-Origin': '*', 'Content-Type': 'application/json' },
        });
      }
      const text = await ai('chat')(
        message,
        undefined,
        'You are a Japanese tutor. Answer concisely in the learner’s language unless asked otherwise.',
        data.user.id,
      );
      return new Response(JSON.stringify({ reply: text }), {
        headers: { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*' },
      });
    }

    return new Response('No-op: not a pending diary', { status: 200 });
  } catch (error: any) {
    console.error('Error caught in Edge Function:', providerErrorStatus(error) ?? 'request failed');
    try {
      if (claimedDiary) {
        const supabase = service;
        const { id: diaryId, userId, content } = claimedDiary;
        const { data: failed, error: failureError } = await supabase.rpc('fail_claimed_diary', {
          p_diary_id: diaryId,
          p_user_id: userId,
          p_content: content,
        });
        stages.failureRecorded = !failureError && failed ? 1 : 0;
        if (failureError) throw failureError;
        if (!failed) outcome = 'superseded';
        snapshot();
        if (!failed) return new Response('Diary is no longer processing', { status: 200 });

        // =========================================================================
        // 🚀 [복구] 분석 실패 푸시 알림 발송
        // =========================================================================
        const { data: pushUserData } = await supabase
          .from('users')
          .select('fcm_token')
          .eq('id', userId)
          .maybeSingle();

        const fcmToken = pushUserData?.fcm_token;

        if (fcmToken) {
          const projectId = Deno.env.get('FIREBASE_PROJECT_ID');
          const accessToken = await getFirebaseAccessToken();

          if (projectId && accessToken) {
            await fetch(`https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`, {
              method: 'POST',
              headers: {
                Authorization: `Bearer ${accessToken}`,
                'Content-Type': 'application/json',
              },
              body: JSON.stringify({
                message: {
                  token: fcmToken,
                  notification: {
                    title: 'AI가 피드백을 완수하지 못했어요😢',
                    body: '앱에서 재분석을 시도해 주세요. 반복되면 문의하기로 제보 부탁드려요🥹',
                  },
                  data: {
                    type: 'diary_feedback_failed',
                    diaryId: String(diaryId),
                  },
                  android: {
                    priority: 'high',
                    notification: { sound: 'default' },
                  },
                  apns: {
                    payload: { aps: { 'content-available': 1, sound: 'default' } },
                  },
                },
              }),
            });
            console.log('✅ 실패 알림 FCM 발송 완료!');
          }
        }
      }
    } catch {
      console.error('Diary failure handling failed');
    }

    return new Response(JSON.stringify({ success: false, error: 'AI request failed' }), {
      status: error?.status === 503 ? 503 : 500,
      headers: { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*' },
    });
  } finally {
    snapshot();
    const recorded = persist ? await persist : undefined;
    if (recorded === false)
      console.warn(JSON.stringify({ event: 'diary_diagnostics_unavailable', requestId: trace?.requestId }));
    if (trace)
      console.info(
        JSON.stringify({
          event: 'diary_timing',
          recorded,
          requestId: trace.requestId,
          cold,
          initMs: cold ? initMs : 0,
          outcome,
          phase,
          skipped: trace.skipped,
          routeError: trace.routeError,
          ...stages,
          discoveryMs: trace.discoveryMs,
          quotaMs: trace.quotaMs,
          accountingMs: trace.accountingMs,
          serverMs: performance.now() - started,
          attempts: trace.attempts.map(
            ({
              task,
              provider,
              model,
              status,
              failureKind,
              httpStatus,
              accountingPending,
              validation,
              providerMs,
              handoffMs,
              parseMs,
              promptMs,
              completionMs,
              input,
              output,
            }) => ({
              model,
              failureKind,
              httpStatus,
              accountingPending,
              validation,
              task,
              provider,
              status,
              providerMs,
              handoffMs,
              parseMs,
              promptMs,
              completionMs,
              input,
              output,
            }),
          ),
        }),
      );
  }
});
