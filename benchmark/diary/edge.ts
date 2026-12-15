// Copied into a disposable function by run.mjs. No arbitrary prompt or model input.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.39.3';
import { createAiProvider, newTrace } from './ai-provider.ts';
import { healthStore } from './ai-store.ts';
import {
  correctionPrompt,
  correctionSchema,
  correctionSystem,
  enrichmentSchema,
  enrichmentPrompt,
} from './diary-prompts.ts';
import {
  diaryEnrichmentBudgetMs,
  extractRecommendationKeys,
  resolveRecommendations,
} from './diary-recommendations.ts';
import { legacyTimeouts, trial, cases, targets, proof, expires, workflow } from './plan.ts';

const init = performance.now();
const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
  auth: { persistSession: false, autoRefreshToken: false },
});
const env = (k: string) => (k.startsWith('GEMINI') ? undefined : Deno.env.get(k));
const store = healthStore(db, env);
// The pre-handoff store had no ability to return an unused reservation.
if (legacyTimeouts) delete store.release;
// Benchmark-only experiment. Production uses the original reasoning settings.
const transport: typeof fetch = (url, options) => {
  if (trial && options?.method === 'POST' && String(url).startsWith('https://api.groq.com/')) {
    const body = JSON.parse(String(options.body));
    if (body.response_format?.json_schema?.name === 'diary') body.reasoning_effort = 'low';
    return fetch(url, { ...options, body: JSON.stringify(body) });
  }
  return fetch(url, options);
};
const routes = new Map(
  targets.map((t) => [t.key, createAiProvider(env, store, transport, t.selection, legacyTimeouts)]),
);
const initMs = performance.now() - init;
let cold = true;
Deno.serve(async (req) => {
  const start = performance.now();
  if (req.method !== 'POST' || Date.now() > expires) return new Response(null, { status: 403 });
  const token = new TextEncoder().encode(req.headers.get('x-check') ?? '');
  const digest = Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', token))).join('.');
  if (digest !== proof) return new Response(null, { status: 403 });
  const { id, target, requestId, reverse } = await req.json();
  const item = cases.find((c) => c.id === id);
  const ai = routes.get(target);
  if (!item || !ai || !/^[-a-f0-9]{36}$/.test(requestId)) return new Response(null, { status: 400 });
  const first = cold;
  cold = false;
  if (target === 'lookup') {
    // Impossible synthetic headwords. Do not read a diary, invoke a provider or return rows.
    const keys = [crypto.randomUUID()];
    const legacy = async () => {
      const t = performance.now();
      const results = await Promise.all([
        db.from('vocabulary').select('id,word').in('word', keys),
        db.from('grammar').select('id,title').in('title', keys),
      ]);
      results.push(
        await db.from('dictionary_lookup_entries').select('word,reading,pos,entry').in('word', keys),
      );
      if (results.some((r) => r.error || r.data?.length !== 0)) throw Error();
      return performance.now() - t;
    };
    const combined = async () => {
      const t = performance.now();
      const { data, error } = await db.rpc('diary_library_lookup', { p_words: keys, p_titles: keys });
      if (error || ['vocabulary', 'grammar', 'curated'].some((k) => data?.[k]?.length !== 0)) throw Error();
      return performance.now() - t;
    };
    try {
      const [legacyMs, combinedMs] = reverse
        ? [await combined(), await legacy()].reverse()
        : [await legacy(), await combined()];
      return Response.json({
        requestId,
        ok: true,
        legacyMs,
        combinedMs,
        reverse,
        serverMs: performance.now() - start,
      });
    } catch {
      return Response.json({ requestId, ok: false, error: 'lookup_failed' });
    }
  }
  const trace = newTrace(requestId);
  let result,
    ok = false,
    postMs: number | null = null,
    correctionMs = 0,
    recommendationMs = 0,
    missingCount = 0,
    enriched = false;
  const begin = performance.now();
  try {
    const text = await ai('diary')(
      correctionPrompt(item.text, 'ko'),
      correctionSchema,
      correctionSystem,
      undefined,
      item.text,
      trace,
    );
    correctionMs = performance.now() - begin;
    const post = performance.now();
    result = JSON.parse(text);
    const keys = extractRecommendationKeys(result.recommendations);
    postMs = performance.now() - post;
    if (workflow) {
      // Synthetic empty library. Never read or mutate a user's diary or learning data.
      const fixture = {
        from: () => ({
          select: () => ({ in: async () => ({ data: [], error: null }) }),
          upsert: (rows: any[]) => ({
            select: async () => ({ data: rows.map((row, i) => ({ ...row, id: i + 1 })), error: null }),
          }),
        }),
      };
      const lookup = performance.now();
      const saved = await resolveRecommendations(fixture, keys, async (missing) => {
        missingCount = missing.length;
        const task = missing.some((x) => x.type === 'grammar') ? 'grammar' : 'enrichment';
        const details = JSON.parse(
          await ai(task)(
            enrichmentPrompt(missing),
            enrichmentSchema,
            undefined,
            undefined,
            undefined,
            trace,
            legacyTimeouts ? undefined : diaryEnrichmentBudgetMs,
          ),
        );

        return details;
      });
      enriched = missingCount > 0 && saved.wordIds.length + saved.grammarIds.length === missingCount;
      recommendationMs = performance.now() - lookup;
    }
    ok = true;
  } catch {
    if (!correctionMs) correctionMs = performance.now() - begin;
  }
  return Response.json(
    {
      requestId,
      ok,
      trace,
      first,
      initMs: first ? initMs : 0,
      serverMs: performance.now() - start,
      postMs,
      correctionMs,
      recommendationMs,
      missingCount,
      enriched,
      result,
    },
    { headers: { 'Cache-Control': 'no-store' } },
  );
});
