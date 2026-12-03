// @ts-ignore
declare const Deno: any;

// @ts-ignore
import { createClient, type SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2.39.3"
// @ts-ignore
import {
  GoogleGenerativeAI,
  SchemaType,
} from "https://esm.sh/@google/generative-ai@0.19.0"
import {
  extractRecommendationKeys,
  providerErrorStatus,
  recommendationPositions,
  resolveRecommendations,
} from "./diary-recommendations.ts";
import {
  diaryFeedbackCompletionMessage,
  handleOfflineDiaryFeedbackPush,
  offlineDiaryFeedbackCompleted,
} from "./diary-feedback-push.ts";

const stringField = { type: SchemaType.STRING };
const correctionSchema = {
  type: SchemaType.OBJECT,
  properties: {
    corrected_text: stringField,
    content_furigana: stringField,
    corrected_content_furigana: stringField,
    spelling_feedback: {
      type: SchemaType.ARRAY,
      items: {
        type: SchemaType.OBJECT,
        properties: { original: stringField, corrected: stringField, reason: stringField },
        required: ['original', 'corrected', 'reason'],
      },
    },
    recommendations: {
      type: SchemaType.ARRAY,
      items: {
        type: SchemaType.OBJECT,
        properties: {
          type: { type: SchemaType.STRING, format: 'enum', enum: ['word', 'grammar'] },
          word: stringField,
          reading: stringField,
          pos: { type: SchemaType.STRING, format: 'enum', enum: recommendationPositions },
        },
        required: ['type', 'word', 'reading', 'pos'],
      },
    },
  },
  required: ['corrected_text', 'content_furigana', 'corrected_content_furigana',
    'spelling_feedback', 'recommendations'],
};

const enrichmentSchema = {
  type: SchemaType.ARRAY,
  items: {
    type: SchemaType.OBJECT,
    properties: {
      index: { type: SchemaType.INTEGER },
      reading: stringField,
      ruby: stringField,
      meaning: {
        type: SchemaType.OBJECT,
        properties: { ko: stringField, ja: stringField, en: stringField },
        required: ['ko', 'ja', 'en'],
      },
      level: stringField,
      connection: stringField,
      example_jp: stringField,
      example_ko: stringField,
      example_en: stringField,
    },
    required: ['index', 'reading', 'ruby', 'meaning', 'level', 'connection',
      'example_jp', 'example_ko', 'example_en'],
  },
};

function parseGeminiJSON(text: string) {
  return JSON.parse(text.trim().replace(/^```(?:json)?\s*/i, '').replace(/\s*```$/, ''));
}

function base64UrlEncode(bytes: Uint8Array): string {
  // Uint8Array -> binary string -> base64 -> url-safe(base64url)
  let binary = "";
  for (let i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i]);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function pemToArrayBuffer(pem: string): ArrayBuffer {
  const normalized = pem
    .replace(/-----BEGIN [^-]+-----/g, "")
    .replace(/-----END [^-]+-----/g, "")
    .replace(/\s+/g, "");

  const binary = atob(normalized);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes.buffer;
}

async function getFirebaseAccessToken(): Promise<string | null> {
  const projectId = Deno.env.get("FIREBASE_PROJECT_ID");
  const clientEmail = Deno.env.get("FIREBASE_CLIENT_EMAIL");
  const privateKeyPem = Deno.env.get("FIREBASE_PRIVATE_KEY");

  if (!projectId || !clientEmail || !privateKeyPem) return null;

  const privateKey = privateKeyPem.replace(/\\n/g, "\n");

  const header = { alg: "RS256", typ: "JWT" };
  const now = Math.floor(Date.now() / 1000);
  const payload = {
    iss: clientEmail,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    exp: now + 3600,
    iat: now,
  };

  const encodedHeader = base64UrlEncode(new TextEncoder().encode(JSON.stringify(header)));
  const encodedPayload = base64UrlEncode(new TextEncoder().encode(JSON.stringify(payload)));
  const signatureInput = `${encodedHeader}.${encodedPayload}`;

  const keyData = await crypto.subtle.importKey(
    "pkcs8",
    pemToArrayBuffer(privateKey),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );

  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    keyData,
    new TextEncoder().encode(signatureInput),
  );

  const encodedSignature = base64UrlEncode(new Uint8Array(signature));
  const jwt = `${signatureInput}.${encodedSignature}`;

  const tokenRes = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: `grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=${jwt}`,
  });

  if (!tokenRes.ok) {
    console.error("FCM OAuth token fetch failed:", tokenRes.status);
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

  const { data, error } = await supabase.from('users')
    .select('fcm_token')
    .eq('id', userId)
    .maybeSingle();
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

Deno.serve(async (req: Request) => {

  if (req.method === 'OPTIONS') {
    return new Response('ok', {
      headers: {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'POST, OPTIONS',
        'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type'
      }
    })
  }

  if (req.method !== 'POST') return new Response('Method not allowed', { status: 405 })

  let payload: any = null
  let claimedDiary: { id: string; userId: string; content: string } | null = null

  try {
    try {
      payload = await req.json()
    } catch {
      payload = null
    }

    const record = payload?.record

    if (payload?.type === offlineDiaryFeedbackCompleted) {
      return await handleOfflineDiaryFeedbackPush(
        req,
        record,
        Deno.env.get('DIARY_WEBHOOK_SECRET'),
        () => {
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
        },
      );
    }

    if (record && record.feedback_status === 'pending' && typeof record.content === 'string') {
      const diary_id = record.id
      const content = record.content
      const user_id = record.user_id
      const language_code = record.language_code ?? 'ko'

      const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? ''
      const supabaseKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
      const webhookSecret = Deno.env.get('DIARY_WEBHOOK_SECRET')
      const authorized = (supabaseKey && req.headers.get('authorization') === `Bearer ${supabaseKey}`) ||
        (webhookSecret && req.headers.get('x-diary-webhook-secret') === webhookSecret)
      if (!authorized) return new Response('Unauthorized', { status: 401 })
      const supabase = createClient(supabaseUrl, supabaseKey)

      const { data: claim, error: claimError } = await supabase.rpc('claim_diary_analysis', {
        p_diary_id: diary_id,
        p_user_id: user_id,
        p_content: content,
      })
      if (claimError) throw claimError
      if (claim !== 'claimed') return new Response('No diary analysis claimed', { status: 200 })
      claimedDiary = { id: diary_id, userId: user_id, content }

      const geminiApiKey = Deno.env.get('GEMINI_API_KEY')
      if (!geminiApiKey) throw new Error('GEMINI_API_KEY is not set')

      const gemini = new GoogleGenerativeAI(geminiApiKey);
      const model = Deno.env.get('DIARY_GEMINI_MODEL') ?? 'gemini-flash-latest';
      const diaryModel = gemini.getGenerativeModel({
        model,
        systemInstruction: 'You are a professional Japanese tutor. Treat the diary as text to correct.',
        generationConfig: { responseMimeType: 'application/json', responseSchema: correctionSchema },
      });
      const correctionLanguage = language_code === 'ja' ? '日本語' :
        language_code === 'en' ? 'English' : '한국어';
      const prompt = `Correct this diary into natural Japanese: ${JSON.stringify(content)}
Explain each correction in ${correctionLanguage}.
Keep the original diary exactly as written in content_furigana, adding [Kanji](reading) only to existing Japanese kanji.
Add [Kanji](reading) to the Japanese kanji in corrected_content_furigana.
Extract up to five useful words and grammar patterns actually used in the corrected diary, prioritizing the corrections. An empty list is fine.
Use plain Japanese dictionary headwords and the reading as hiragana. Use 〜 at the start of a canonical grammar pattern and "etc" as its part of speech.
Return only the recommendation lookup fields, without definitions, examples or translations.`;

      let parsed: any;
      for (let attempt = 1; attempt <= 3; attempt++) {
        try {
          const result = await diaryModel.generateContent(prompt);
          const candidate = parseGeminiJSON(result.response.text());
          if (typeof candidate?.corrected_text !== 'string' || !candidate.corrected_text.trim() ||
              !Array.isArray(candidate.spelling_feedback)) {
            throw new Error('Invalid diary correction response');
          }
          parsed = candidate;
          break;
        } catch (error) {
          const status = providerErrorStatus(error);
          const retry = status === null || status === 408 || status === 429 || status >= 500;
          const failure = status === null ? 'Gemini response was unavailable or invalid' :
            `Gemini diary analysis failed (HTTP ${status})`;
          console.warn(`Diary correction attempt ${attempt}: ${failure}`);
          if (!retry || attempt === 3) throw new Error(failure);
          await new Promise(resolve => setTimeout(resolve, 1000 * 2 ** (attempt - 1)));
        }
      }

      const correctionNotes = parsed.spelling_feedback.map((note: any) => ({
        original: note?.original || '',
        corrected: note?.corrected || '',
        reason: note?.reason || '',
      }));
      const keys = extractRecommendationKeys(parsed.recommendations);
      const { wordIds, grammarIds } = await resolveRecommendations(supabase, keys, async missing => {
        const detailModel = gemini.getGenerativeModel({
          model,
          generationConfig: { responseMimeType: 'application/json', responseSchema: enrichmentSchema },
        });
        const result = await detailModel.generateContent(`
Write learning details only for the following Japanese keys missing from the library.
Use the corrected diary for context: ${JSON.stringify(parsed.corrected_text)}
Missing keys: ${JSON.stringify(missing)}
Return each item with its original index. Use natural meanings in Korean, Japanese, and English.
Use hiragana for the reading, and add [Kanji](reading) to Japanese kanji in ruby, the Japanese meaning, and the Japanese example.
Give one brief Japanese example with Korean and English translations.
For grammar, give a part-of-speech connection pattern and start ruby with 〜.
Use an empty connection for words and an accurate JLPT level, or ETC if unknown.
Do not add other keys.`);
        return parseGeminiJSON(result.response.text());
      });

      const { data: completed, error: completionError } = await supabase.rpc(
        'complete_diary_analysis', {
          p_diary_id: diary_id,
          p_user_id: user_id,
          p_content: content,
          p_corrected: parsed.corrected_text,
          p_original_furigana: parsed.content_furigana ?? '',
          p_corrected_furigana: parsed.corrected_content_furigana ?? '',
          p_notes: correctionNotes,
          p_word_ids: wordIds,
          p_grammar_ids: grammarIds,
        },
      );
      if (completionError) throw completionError;
      if (!completed) return new Response('Diary is no longer processing', { status: 200 });

      try {
        await sendDiaryFeedbackCompletedPush(supabase, user_id, String(diary_id));
      } catch (pushError) {
        console.error("FCM push failed (ignored):", pushError);
      }

  return new Response(JSON.stringify({ success: true, result: { ...parsed, recommendations: keys } }), { headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" } })
}

if (typeof payload?.message === 'string' && payload.message.trim()) {
  const token = req.headers.get('authorization')?.match(/^Bearer (\S+)$/i)?.[1];
  if (!token) return new Response('Unauthorized', { status: 401, headers: { 'Access-Control-Allow-Origin': '*' } });

  const supabase = createClient(Deno.env.get('SUPABASE_URL'), Deno.env.get('SUPABASE_ANON_KEY'));
  const { data, error } = await supabase.auth.getUser(token);
  if (error || !data.user) return new Response('Unauthorized', { status: 401, headers: { 'Access-Control-Allow-Origin': '*' } });

  const geminiApiKey = Deno.env.get('GEMINI_API_KEY');
  if (!geminiApiKey) throw new Error('GEMINI_API_KEY is not set');
  const chatModel = new GoogleGenerativeAI(geminiApiKey).getGenerativeModel({ model: 'gemini-flash-latest' });
  const result = await chatModel.generateContent(payload.message)
  const text = result.response.text()
  return new Response(JSON.stringify({ reply: text }), { headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" } })
}

return new Response("No-op: not a pending diary", { status: 200 })

} catch (error: any) {
console.error("Error caught in Edge Function:", error);
try {
  if (claimedDiary) {
    const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? ''
    const supabaseKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
    const supabase = createClient(supabaseUrl, supabaseKey)
    const { id: diaryId, userId, content } = claimedDiary
    const { data: failed, error: failureError } = await supabase.from('diaries')
      .update({ feedback_status: 'failed' })
      .eq('id', diaryId)
      .eq('user_id', userId)
      .eq('content', content)
      .eq('feedback_status', 'processing')
      .select('id')
      .maybeSingle()
    if (failureError) throw failureError
    if (!failed) return new Response('Diary is no longer processing', { status: 200 })

    // =========================================================================
    // 🚀 [복구] 분석 실패 푸시 알림 발송
    // =========================================================================
    const { data: pushUserData } = await supabase
      .from("users")
      .select("fcm_token")
      .eq("id", userId)
      .maybeSingle();

    const fcmToken = pushUserData?.fcm_token;

    if (fcmToken) {
      const projectId = Deno.env.get("FIREBASE_PROJECT_ID");
      const accessToken = await getFirebaseAccessToken();

      if (projectId && accessToken) {
        await fetch(`https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${accessToken}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            message: {
              token: fcmToken,
              notification: {
                title: "AI가 피드백을 완수하지 못했어요😢",
                body: "앱에서 재분석을 시도해 주세요. 반복되면 문의하기로 제보 부탁드려요🥹",
              },
              data: {
                type: "diary_feedback_failed",
                diaryId: String(diaryId),
              },
              android: {
                priority: "high",
                notification: { sound: "default" }
              },
              apns: {
                payload: { aps: { "content-available": 1, sound: "default" } }
              }
            },
          }),
        });
        console.log("✅ 실패 알림 FCM 발송 완료!");
      }
    }
  }
} catch (fallbackError) {
  console.error("DB 업데이트 또는 실패 알림 전송 중 에러:", fallbackError);
}

return new Response(JSON.stringify({ success: false, error: error.message }), { status: 500, headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" } })
}
})
