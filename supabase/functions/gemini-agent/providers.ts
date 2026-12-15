// Provider configuration and credentials are read only by the Edge Function.
export type Provider = 'openrouter' | 'cloudflare' | 'groq' | 'gemini';
export type AiTask = 'diary' | 'enrichment' | 'grammar' | 'chat';
export type Environment = (name: string) => string | undefined;
export type Model = {
  id: string;
  parameters: string[];
  endpointTag?: string;
  limit: number;
  context: number;
  minuteTokens?: number;
  degraded: boolean;
  size?: 'small' | 'large';
};
export type Adapter = {
  name: Provider;
  discover(): Promise<Model[]>;
  send(body: any, signal: AbortSignal): Promise<Response>;
};
export const geminiModel = 'gemini-3.1-flash-lite';

async function catalog(url: string, key: string, fetcher: typeof fetch) {
  const response = await fetcher(url, {
    headers: { Authorization: 'Bearer ' + key },
    redirect: 'error',
    signal: AbortSignal.timeout(4500),
  });
  if (!response.ok) throw new Error('Catalog unavailable');
  return response.json();
}

// Groq /models includes the published Developer list rates even for models in
// the Free plan. Require the separate Free + ZDR attestation below as well.
// https://console.groq.com/docs/rate-limits and https://console.groq.com/docs/models
function reviewedGroqListing(id: string, pricing: Record<string, unknown> | undefined) {
  const rates =
    id === 'openai/gpt-oss-20b'
      ? ['0.00000017', '0.00000036', '0.00000009']
      : id === 'openai/gpt-oss-120b'
        ? ['0.00000033', '0.00000071', '0.00000017']
        : null;
  if (!rates) return false;
  if (pricing === undefined) return true;
  if (!pricing || typeof pricing !== 'object') return false;
  const expected: Record<string, string> = {
    prompt: rates[0],
    completion: rates[1],
    input_cache_read: rates[2],
    image: '0',
    request: '0',
  };
  return (
    Object.entries(expected).every(([field, rate]) => pricing[field] === rate) &&
    Object.keys(pricing).every((field) => Object.hasOwn(expected, field))
  );
}

// Direct catalogs list paid-plan prices or omit prices entirely. Intersect with
// reviewed free-plan entitlements. Never infer a free tier from a valid key.
export function adapters(
  env: Environment,
  fetcher: typeof fetch,
  openModels: () => Promise<Model[]>,
): Adapter[] {
  const all: Adapter[] = [];
  const compatible = (name: Provider, key: string, base: string, discover: Adapter['discover']): Adapter => ({
    name,
    discover,
    send(body, signal) {
      const { provider, ...common } = body;
      return fetcher(base + '/chat/completions', {
        method: 'POST',
        cache: 'no-store',
        redirect: 'error',
        signal,
        headers: { Authorization: 'Bearer ' + key, 'Content-Type': 'application/json' },
        body: JSON.stringify(name === 'openrouter' ? body : common),
      });
    },
  });
  const router = env('OPENROUTER_API_KEY')?.trim();
  if (router) all.push(compatible('openrouter', router, 'https://openrouter.ai/api/v1', openModels));

  const account = env('CLOUDFLARE_ACCOUNT_ID') ?? '';
  const cf = env('CLOUDFLARE_API_TOKEN')?.trim();
  if (cf && /^[a-f0-9]{32}$/i.test(account) && env('CLOUDFLARE_FREE_ZDR_VERIFIED') === 'true') {
    const base = 'https://api.cloudflare.com/client/v4/accounts/' + account + '/ai';
    all.push(
      compatible('cloudflare', cf, base + '/v1', async () => {
        const id = '@cf/openai/gpt-oss-120b';
        const data = await catalog(base + '/models/search?search=' + encodeURIComponent(id), cf, fetcher);
        if (
          !data.success ||
          !data.result?.some(
            (m: any) => m.name === id && !m.deprecated && !m.paid && !m.requires_paid_plan && !m.pricing,
          )
        )
          return [];
        return [
          {
            id,
            parameters: ['response_format'],
            context: 128000,
            limit: 4096,
            degraded: false,
            size: 'large',
          },
        ];
      }),
    );
  }

  const groq = env('GROQ_API_KEY')?.trim();
  if (groq && env('GROQ_FREE_ZDR_VERIFIED') === 'true') {
    const base = 'https://api.groq.com/openai/v1';
    all.push(
      compatible('groq', groq, base, async () => {
        const { data } = await catalog(base + '/models', groq, fetcher);
        const models: Model[] = [];
        const seen = new Set<string>();
        for (const m of data) {
          if (
            !reviewedGroqListing(m.id, m.pricing) ||
            m.active !== true ||
            m.paid ||
            m.requires_paid_plan ||
            seen.has(m.id)
          )
            continue;
          seen.add(m.id);
          models.push({
            id: m.id,
            parameters: ['structured_outputs'],
            // The free TPM ceiling governs the reservation ledger. It is not
            // the model context window and UTF-8 bytes are not billed tokens.
            context: m.context_window,
            minuteTokens: 8000,
            limit: Math.min(m.max_completion_tokens ?? 65536, 6000),
            degraded: false,
            size: m.id.endsWith('-120b') ? 'large' : 'small',
          });
        }
        return models;
      }),
    );
  }

  const google = env('GEMINI_API_KEY')?.trim();
  if (google && env('GEMINI_PAID_VERIFIED') === 'true' && env('GEMINI_ZDR_VERIFIED') === 'true') {
    all.push({
      name: 'gemini',
      async discover() {
        return [
          {
            id: geminiModel,
            parameters: ['structured_outputs'],
            context: 1048576,
            limit: 65536,
            degraded: false,
          },
        ];
      },
      send(body, signal) {
        const system = body.messages.find((m: any) => m.role === 'system')?.content;
        const schema = body.response_format?.json_schema?.schema;
        return fetcher(
          'https://generativelanguage.googleapis.com/v1beta/models/' + geminiModel + ':generateContent',
          {
            method: 'POST',
            cache: 'no-store',
            redirect: 'error',
            signal,
            headers: { 'x-goog-api-key': google, 'Content-Type': 'application/json' },
            body: JSON.stringify({
              ...(system && { systemInstruction: { parts: [{ text: system }] } }),
              contents: [{ role: 'user', parts: [{ text: body.messages.at(-1).content }] }],
              generationConfig: {
                maxOutputTokens: body.max_tokens,
                thinkingConfig: { thinkingLevel: 'minimal' },
                ...(schema && { responseMimeType: 'application/json', responseJsonSchema: schema }),
              },
            }),
          },
        );
      },
    });
  }
  return all;
}

function count(n: unknown): number | null {
  return typeof n === 'number' && Number.isSafeInteger(n) && n >= 0 ? n : null;
}
function duration(s: string | null) {
  if (!s || !/^(?:\d+(?:\.\d+)?(?:ms|s|m|h|d))+$/.test(s)) return null;
  const units: Record<string, number> = { ms: 1, s: 1000, m: 60000, h: 3600000, d: 86400000 };
  return Math.ceil(
    [...s.matchAll(/(\d+(?:\.\d+)?)(ms|s|m|h|d)/g)].reduce(
      (total, m) => total + Number(m[1]) * units[m[2]],
      0,
    ) / 1000,
  );
}

export function normalize(name: Provider, data: any, response: Response) {
  const paid = name === 'gemini';
  const c = data?.choices?.[0];
  const candidate = data?.candidates?.[0];
  const error = data?.error ?? c?.error ?? data?.errors?.[0];
  const message = String(error?.message ?? '');
  // Map to constants only. A provider error can echo the full prompt or failed output.
  const code = String(error?.code ?? '');
  const rejected = name === 'groq' && response.status === 400;
  const policy =
    rejected &&
    (/content_filter|content_policy|safety|moderation/i.test(code) ||
      /blocked by (?:the )?(?:content|safety)|violates? (?:the )?content policy/i.test(message));
  const rejection = !rejected
    ? null
    : code === 'json_validate_failed' || /json.*(?:schema|validat)|schema.*json/i.test(message)
      ? 'groq_json'
      : code === 'context_length_exceeded' ||
          /context length|token limit|too many tokens|maximum context/i.test(message)
        ? 'groq_context'
        : code === 'invalid_request_error'
          ? 'groq_request'
          : 'groq_400';
  const providerCode = Number(error?.code);
  const status = !response.ok
    ? response.status
    : error
      ? Number.isInteger(providerCode) && providerCode >= 400 && providerCode <= 599
        ? providerCode
        : 502
      : 200;
  const usage = data?.usageMetadata;
  const input = count(paid ? usage?.promptTokenCount : data?.usage?.prompt_tokens);
  const thoughts = count(usage?.thoughtsTokenCount) ?? 0;
  const generated = count(paid ? usage?.candidatesTokenCount : data?.usage?.completion_tokens);
  const output = generated === null ? null : generated + thoughts;
  const cached = count(usage?.cachedContentTokenCount) ?? 0;
  // Metered standard text cost, distinct from a reconciled billing amount.
  const metered =
    paid && input !== null && output !== null && cached <= input
      ? ((input - cached) * 0.25 + cached * 0.025 + output * 1.5) / 1e6
      : null;
  const hdr = (field: string) => response.headers.get('x-ratelimit-' + field);
  const remaining = (field: string) => (hdr(field) === null ? null : count(Number(hdr(field))));
  const requests = name === 'groq' ? remaining('remaining-requests') : null;
  const tokens = name === 'groq' ? remaining('remaining-tokens') : null;
  const cfReset = Math.ceil((86400000 - (Date.now() % 86400000)) / 1000);
  const requestReset =
    name === 'groq' ? duration(hdr('reset-requests')) : name === 'cloudflare' ? cfReset : null;
  const tokenReset = name === 'groq' ? duration(hdr('reset-tokens')) : null;
  const daily = /per.day|daily|\b[rt]pd\b|day.limit|neuron.*(limit|exceed)/i.test(message) || requests === 0;
  const account =
    status === 401 ||
    status === 402 ||
    (status === 429 &&
      (name === 'cloudflare' ||
        name === 'gemini' ||
        /account.limit|free-models-per-min/i.test(message) ||
        (name === 'openrouter' && daily)));
  const reset = daily ? requestReset : tokenReset;
  return {
    status,
    rejection,
    daily,
    account,
    reset,
    requests,
    tokens,
    requestReset,
    tokenReset,
    input,
    output,
    cached,
    metered,
    cost: paid ? null : Number(data?.usage?.cost ?? 0),
    blocked: !!(
      policy ||
      c?.message?.refusal ||
      c?.finish_reason === 'content_filter' ||
      data?.promptFeedback?.blockReason ||
      ['SAFETY', 'BLOCKLIST', 'PROHIBITED_CONTENT', 'RECITATION'].includes(candidate?.finishReason)
    ),
    lengthLimited: paid ? candidate?.finishReason === 'MAX_TOKENS' : c?.finish_reason === 'length',
    complete: paid ? candidate?.finishReason === 'STOP' : !c?.finish_reason || c.finish_reason === 'stop',
    content: paid
      ? candidate?.content?.parts
          ?.filter((p: any) => !p.thought)
          .map((p: any) => p.text)
          .join('')
      : (c?.message?.content ?? data?.result?.response),
  };
}
