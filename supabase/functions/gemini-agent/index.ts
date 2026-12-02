// @ts-ignore
declare const Deno: any;

// @ts-ignore
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3"
// @ts-ignore
import {
  GoogleGenerativeAI,
} from "https://esm.sh/@google/generative-ai@0.19.0"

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
    console.error("FCM OAuth token fetch failed:", tokenRes.status, await tokenRes.text());
    return null;
  }

  const tokenData = await tokenRes.json();
  return tokenData?.access_token ?? null;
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

    // ===== JSON 스키마 정의 (교정 + 추천 통합) =====
    const combinedSchema = {
      type: "object",
      properties: {
        corrected_text: { type: "string" },
        content_furigana: { type: "string" },
        corrected_content_furigana: { type: "string" },
        spelling_feedback: {
          type: "array",
          items: {
            type: "object",
            properties: {
              original: { type: "string" },
              corrected: { type: "string" },
              reason: { type: "string" },
            },
            required: ["original", "corrected", "reason"],
          },
        },
        recommendations: {
          type: "array",
          minItems: 5,
          items: {
            type: "object",
            properties: {
              type: { type: "string" },
              word: { type: "string" },
              reading: { type: "string" },
              pos: { type: "string" },
              meaning_translated: {
                type: "object",
                properties: {
                  ko: { type: "string" },
                  en: { type: "string" },
                  ja: { type: "string" },
                },
                required: ["ko", "en", "ja"],
              },
              connection: { type: "string" },
              example_jp: { type: "string" },
              example_translated: { type: "string" },
              example_en: { type: "string" },
              level: { type: "string" },
              ruby: { type: "string" },
            },
            required: [
              "type",
              "word",
              "reading",
              "ruby",
              "pos",
              "meaning_translated",
              "connection",
              "example_jp",
              "example_translated",
              "example_en",
              "level",
            ],
          },
        },
      },
      required: [
        "corrected_text",
        "content_furigana",
        "corrected_content_furigana",
        "spelling_feedback",
        "recommendations",
      ],
    };

    // 시스템 지시어: 피드백 = 추천 1순위 강제 + 무조건 5개 이상 보장
    const diarySystemInstruction = `You are a professional Japanese tutor. 
    1. [FEEDBACK = RECOMMENDATIONS]: This is the most critical rule. If you correct ANY word or grammar in "spelling_feedback", you MUST include that corrected word/grammar as an item in "recommendations". 
    2. [QUANTITY]: You MUST recommend AT LEAST 5 items. If you only have 1 or 2 corrections, you MUST creatively brainstorm and include contextually related vocabulary/grammar (synonyms, thematic words) to reach 5+ items. NEVER return 1~4 items.
    3. [JLPT LEVEL PRIORITY]: Prioritize mid/advanced expressions at JLPT N4, N3, N2, N1.
    4. [WORD / READING / RUBY]: For each recommendation, provide exactly:
       - "word": plain Japanese (e.g., 食べる). No ruby markup.
       - "reading": pure Hiragana only (e.g., たべる). No Kanji, no brackets.
       - "ruby": display form with [Kanji](reading) for every Kanji; do NOT wrap Kana in brackets (e.g., [食](た)べる). Pure Kana words: use the word as-is for "ruby".
    5. [FURIGANA]: Use [Kanji](reading) for EVERY Kanji in ALL Japanese fields: example_jp, meaning_translated.ja, and "ruby".
    6. [MEANING JSON]: "meaning_translated" MUST be exactly {"ko": "...", "en": "...", "ja": "..."}. The "ja" value MUST include furigana using [Kanji](reading).
    7. [GRAMMAR CONNECTIONS]: If type is "grammar", the "connection" field MUST use JLPT-style part-of-speech notation. If type is "word", the "connection" field MUST be empty ("").
    8. [EXAMPLE RULE]: EVERY recommendation MUST include exactly ONE highly natural example sentence in 'example_jp' (with furigana), and translations in 'example_translated' (Korean) and 'example_en' (English).
    9. [GRAMMAR FORMAT RULE]: If type is "grammar", the "word" and "ruby" MUST start with a tilde "〜".
    10. [STRICT LANGUAGE ISOLATION]: The fields "word", "reading", "ruby", and "example_jp" MUST consist of 100% pure Japanese characters ONLY (Kanji, Hiragana, Katakana, and standard Japanese punctuation). ABSOLUTELY NO non-Japanese characters (such as Korean Hangul, English alphabets, etc.) are allowed in these fields. (e.g., NEVER output a mixed word like "魅力적な", it MUST be strictly "魅力的な").`;

    const record = payload?.record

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

      const diaryModel = new GoogleGenerativeAI(geminiApiKey).getGenerativeModel({
        model: Deno.env.get('DIARY_GEMINI_MODEL') ?? 'gemini-flash-latest',
        systemInstruction: diarySystemInstruction,
        generationConfig: {
          responseMimeType: 'application/json',
          responseSchema: combinedSchema,
        },
      })

      let correctionLanguage = '한국어';
      if (language_code === 'ja') correctionLanguage = '日本語';
      if (language_code === 'en') correctionLanguage = 'English';

      // 💡 여기서도 "피드백을 무조건 추천에 넣어라"고 강하게 압박합니다.
      const combinedPrompt = `
Analyze this diary: "${content}" for a Japanese learner and return ONE JSON object matching the schema.

1. Correct errors into 100% natural Japanese ("corrected_text"). Explain corrections in ${correctionLanguage} ("spelling_feedback").
2. Provide "content_furigana" and "corrected_content_furigana" with correct [Kanji](reading) formatting.
   CRITICAL RULE FOR content_furigana: DO NOT translate Korean/English words into Japanese. Keep the original text EXACTLY as it is. ONLY add furigana to the Japanese Kanji that already exist in the original text.
3. CRITICAL: If you add any items to "spelling_feedback", you MUST also add those exact corrected words/grammar points into "recommendations".
4. You MUST provide AT LEAST 5 recommendations. If the corrections are fewer than 5, brainstorm related synonyms, higher-level rephrasings, and native collocations based on the diary theme to reach 5+ items.
5. Prioritize JLPT N3/N2/N1 expressions.
6. STRICT LANGUAGE ISOLATION in "recommendations": The "word", "reading", "ruby", and "example_jp" fields MUST contain ONLY valid Japanese characters (Kanji, Hiragana, Katakana). NEVER mix in Korean (Hangul), English, or any other languages. (e.g., Mixing languages like "魅力적な" is strictly FORBIDDEN).
`;

const delay = (ms: number) => new Promise(res => setTimeout(res, ms));
const stripCodeFence = (text: string) => text
  .replace(/^```(?:json)?/mi, '')
  .replace(/```$/m, '')
  .trim();
  const toLevel = (value: any) => String(value ?? 'N3').toUpperCase();
  const isAdvancedLevel = (value: any) => ['N3', 'N2', 'N1'].includes(toLevel(value));
  const isValidRec = (item: any) =>
    item &&
    typeof item === 'object' &&
    String(item.word ?? '').trim() !== '';
  const uniqueByTypeWord = (items: any[]) => {
    const seen = new Set<string>();
    const out: any[] = [];
    for (const item of items) {
      if (!isValidRec(item)) continue;
      const rawType = String(item.type ?? 'word').toLowerCase().trim();
      const type = rawType.includes('grammar') || rawType.includes('文法') ||
        rawType.includes('문형') ? 'grammar' : 'word';
      const word = String(item.word ?? '').toLowerCase().trim();
      if (!word) continue;
      const key = `${type}:${word}`;
      if (seen.has(key)) continue;
      seen.add(key);
      out.push({ ...item, type, word: String(item.word).trim() });
    }
    return out;
  };
  
  let parsed: any = null;
  let attempts = 0;
  const maxAttempts = 3;

  while (attempts < maxAttempts) {
    try {
      attempts++;
      console.log(`[Attempt ${attempts}] API 호출 중...`);
      
      const combinedResult = await diaryModel.generateContent(combinedPrompt);
      const combinedText = stripCodeFence(combinedResult.response.text().trim());
      parsed = JSON.parse(combinedText);
      if (typeof parsed.corrected_text !== 'string' || !parsed.corrected_text.trim() ||
          !Array.isArray(parsed.spelling_feedback)) {
        throw new Error('Invalid diary correction response');
      }
      break; // 성공 시 while 루프 정상 탈출
    } catch (error) {
      const status = typeof error === 'object' && error !== null &&
          'status' in error && typeof error.status === 'number'
        ? error.status
        : null;
      const shouldRetry = status === null || status === 408 || status === 429 || status >= 500;
      const failure = status === null
        ? 'Gemini response was unavailable or invalid'
        : `Gemini diary analysis failed (HTTP ${status})`;
      console.warn(`[Attempt ${attempts}] ${failure}`);
      if (!shouldRetry || attempts >= maxAttempts) throw new Error(failure);
      const backoff = 1000 * Math.pow(2, attempts - 1);
      await delay(backoff);
    }
  }

  const correctionNotes = parsed.spelling_feedback?.map((e: any) => ({
    original: e.original || '',
    corrected: e.corrected || '',
    reason: e.reason || '',
  })) ?? []

  let recommendations = uniqueByTypeWord(
    Array.isArray(parsed.recommendations) ? parsed.recommendations : [],
  );

  let fallbackAttempts = 0;
  while (recommendations.length < 5 && fallbackAttempts < 1) {
    fallbackAttempts++;
    const need = 5 - recommendations.length;
    const existingWords = recommendations.map((r) => String(r.word ?? '').trim()).filter((w) => w);

    const dynamicFallbackPrompt = `
You generated fewer than 5 recommendations. 
The user's original diary content was: ${JSON.stringify(content)}.
Based on the **theme or context** of this diary, brainstorm and generate EXACTLY ${need} additional advanced Japanese expressions (JLPT N4/N3/N2/N1) related to what the user wrote about.
Do NOT use these words: ${JSON.stringify(existingWords)}.
Return ONLY a pure JSON array matching this exact structure:
[
{
"type": "word",
"word": "plain japanese",
"reading": "hiragana",
"pos": "part of speech",
"meaning_translated": {"ko": "...", "en": "...", "ja": "..."},
"connection": "",
"example_jp": "...",
"example_translated": "...",
"example_en": "...",
"level": "N3",
"ruby": "..."
}
]
`;
    try {
      console.log(`[Dynamic Fallback ${fallbackAttempts}] 일기 문맥 기반 추가 추천 단어 ${need}개 생성 요청 중...`);
      const fallbackResult = await chatModel.generateContent(dynamicFallbackPrompt);
      const fallbackText = stripCodeFence(fallbackResult.response.text().trim());
      const fallbackParsed = JSON.parse(fallbackText);
      const fallbackList = Array.isArray(fallbackParsed) ? fallbackParsed : (fallbackParsed.recommendations || []);

      recommendations = uniqueByTypeWord([...recommendations, ...fallbackList]);
    } catch (e) {
      console.error("Dynamic fallback failed:", e);
    }
  }

  parsed.recommendations = recommendations;

  const vocabularyList: any[] = [];
  const grammarList: any[] = [];

  // 💡 품사/레벨 변환기 (생략 없이 기존 코드 유지)
  // 💡 품사 변환기 (소문자 영단어 강제 및 DB Enum 호환)
  const mapPos = (rawPos: string): string => {
    if (!rawPos) return 'etc';
    const p = String(rawPos).toLowerCase();
    if (p.includes('代名詞') || p.includes('pronoun') || p.includes('대명사')) return 'pronoun';
    if (p.includes('形容動詞') || p.includes('na-adjective')) return 'adjective';
    if (p.includes('形容詞') || p.includes('adjective') || p.includes('형용사')) return 'adjective';
    if (p.includes('感動詞') || p.includes('interjection') || p.includes('감탄사')) return 'interjection';
    if (p.includes('動詞') || p.includes('verb') || p.includes('동사')) return 'verb';
    if (p.includes('名詞') || p.includes('noun') || p.includes('명사')) return 'noun';
    if (p.includes('副詞') || p.includes('adverb') || p.includes('부사')) return 'adverb';
    if (p.includes('助詞') || p.includes('particle') || p.includes('조사')) return 'particle';
    if (p.includes('接続詞') || p.includes('conjunction') || p.includes('접속사')) return 'conjunction';
    return 'etc';
  };

  // 💡 JLPT 레벨 변환기 (대문자 강제)
  const mapLevel = (rawLevel: any): string => {
    if (!rawLevel) return 'ETC';
    const l = String(rawLevel).toUpperCase();
    if (l.includes('N1')) return 'N1';
    if (l.includes('N2')) return 'N2';
    if (l.includes('N3')) return 'N3';
    if (l.includes('N4')) return 'N4';
    if (l.includes('N5')) return 'N5';
    return 'ETC';
  };
  for (const item of parsed.recommendations) {
    const isGrammar = item.type === 'grammar';
    
    const newExample = {
      jp: item.example_jp || '',
      ko: item.example_translated || '',
      ...(item.example_en ? { en: item.example_en } : {}),
    };

    if (!isGrammar) {
      vocabularyList.push({
        word: item.word,
        reading: item.reading || null,
        ruby: (item.ruby != null && String(item.ruby).trim() !== '') ? String(item.ruby).trim() : '',
        pos: [mapPos(item.pos)],
        meanings: item.meaning_translated ?? {},
        examples: [newExample], // 일단 단일 배열로 세팅
        level: [mapLevel(item.level)],
        updated_at: new Date().toISOString(),
      });
    } else {
      grammarList.push({
        title: item.word,
        reading: item.reading || null,
        ruby: (item.ruby != null && String(item.ruby).trim() !== '') ? String(item.ruby).trim() : '',
        level: mapLevel(item.level),
        meaning: item.meaning_translated ?? {},
        connection: item.connection ? item.connection.toString() : '',
        examples: [newExample], // 일단 단일 배열로 세팅
        updated_at: new Date().toISOString(),
      });
    }
  }

  const newWords = vocabularyList.map(v => v.word);
  const newTitles = grammarList.map(g => g.title);
  const [vocab, grammar, pilot] = await Promise.all([
    newWords.length ? supabase.from('vocabulary')
      .select('word, reading, ruby, pos, meanings, examples, level').in('word', newWords) : { data: [] },
    newTitles.length ? supabase.from('grammar')
      .select('title, reading, ruby, meaning, examples, connection, level').in('title', newTitles) : { data: [] },
    newWords.length ? supabase.from('dictionary_lookup_entries')
      .select('word, reading, pos, entry').in('word', newWords) : { data: [] },
  ]);
  if (vocab.error || grammar.error || pilot.error) {
    throw vocab.error ?? grammar.error ?? pilot.error;
  }

  const wordsByName = new Map((vocab.data ?? []).map((row: any) => [row.word, row]));
  const grammarByTitle = new Map((grammar.data ?? []).map((row: any) => [row.title, row]));

  const hiragana = (reading: string) => reading?.normalize('NFKC')
    .replace(/[ァ-ヶ]/g, char => String.fromCharCode(char.charCodeAt(0) - 0x60));
  const examples = (...lists: any[][]) => {
    const entries = new Map();
    for (const example of lists.flat()) {
      if (example?.jp && !entries.has(example.jp)) entries.set(example.jp, example);
    }
    return [...entries.values()];
  };
  const meanings = (existing: any, fallback: any) => {
    if (Array.isArray(existing) && existing.length) return existing;
    return {
      ...fallback,
      ...Object.fromEntries(Object.entries(existing ?? {}).filter(([, value]) => Boolean(value))),
    };
  };

  const mergedWords = vocabularyList.map(candidate => {
    const existing: any = wordsByName.get(candidate.word);
    const reading = existing?.reading || candidate.reading;
    const curated = (pilot.data ?? []).find((row: any) =>
      row.word === candidate.word && row.reading === hiragana(reading) &&
      (existing?.pos?.length ? existing.pos : candidate.pos).includes(row.pos)
    )?.entry;
    const pair = curated?.tatoeba;
    const curatedExamples = pair ? [{
      jp: pair.ja.text, ko: pair.ko.text, source: { name: 'Tatoeba', ...pair },
    }] : [];
    return {
      ...candidate,
      reading,
      ruby: existing?.ruby || candidate.ruby,
      pos: existing?.pos?.length ? existing.pos : candidate.pos,
      level: existing?.level?.length ? existing.level : candidate.level,
      meanings: meanings(existing?.meanings, {
        ...candidate.meanings,
        ...(curated ? { ko: curated.wiktionary.gloss } : {}),
      }),
      examples: examples(existing?.examples ?? [], curatedExamples, candidate.examples),
    };
  });

  const mergedGrammar = grammarList.map(candidate => {
    const existing: any = grammarByTitle.get(candidate.title);
    return {
      ...candidate,
      reading: existing?.reading || candidate.reading,
      ruby: existing?.ruby || candidate.ruby,
      level: existing?.level || candidate.level,
      meaning: meanings(existing?.meaning, candidate.meaning),
      connection: existing?.connection || candidate.connection,
      examples: examples(existing?.examples ?? [], candidate.examples),
    };
  });

  const [wordSave, grammarSave] = await Promise.all([
    mergedWords.length ? supabase.from('vocabulary')
      .upsert(mergedWords, { onConflict: 'word' }).select('id') : { data: [] },
    mergedGrammar.length ? supabase.from('grammar')
      .upsert(mergedGrammar, { onConflict: 'title' }).select('id') : { data: [] },
  ]);
  if (wordSave.error || grammarSave.error) throw wordSave.error ?? grammarSave.error;

  const { data: completed, error: completionError } = await supabase.rpc(
    'complete_diary_analysis', {
      p_diary_id: diary_id,
      p_user_id: user_id,
      p_content: content,
      p_corrected: parsed.corrected_text,
      p_original_furigana: parsed.content_furigana ?? '',
      p_corrected_furigana: parsed.corrected_content_furigana ?? '',
      p_notes: correctionNotes,
      p_word_ids: (wordSave.data ?? []).map((row: any) => row.id),
      p_grammar_ids: (grammarSave.data ?? []).map((row: any) => row.id),
    },
  );
  if (completionError) throw completionError;
  if (!completed) return new Response('Diary is no longer processing', { status: 200 });

  // =========================================================================
  // 분석 완료 푸시 알림 발송 (FCM HTTP v1)
  // =========================================================================
  try {
    const { data: pushUserData } = await supabase
      .from("users")
      .select("fcm_token")
      .eq("id", user_id)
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
                title: "✨AI 피드백이 완료되었어요✨",
                body: "어떤 표현을 추천했을까요? 지금 확인해 보세요!",
              },
              data: {
                type: "diary_feedback_completed",
                diaryId: String(diary_id),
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
      }
    }
  } catch (pushError) {
    console.error("FCM push failed (ignored):", pushError);
  }

  return new Response(JSON.stringify({ success: true, result: parsed }), { headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" } })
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
