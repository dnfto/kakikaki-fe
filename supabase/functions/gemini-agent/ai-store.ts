import type { HealthStore } from './ai-provider.ts';
import type { Environment } from './providers.ts';
export function healthStore(health: any, env: Environment): HealthStore {
  return {
    async load() {
      const { data, error } = await health
        .from('free_ai_health')
        .select('model, streak, last_status, last_used, retry_at')
        .abortSignal(AbortSignal.timeout(2000));
      if (error) throw error;
      return data ?? [];
    },
    async recent() {
      const { data, error } = await health
        .from('ai_recent_health')
        .select('*')
        .abortSignal(AbortSignal.timeout(2000));
      if (error) throw error;
      return data ?? [];
    },
    async groqWindow(models) {
      const { data, error } = await health
        .rpc('diary_groq_window', { p_models: models })
        .abortSignal(AbortSignal.timeout(1500));
      return !error && Array.isArray(data) ? data : [];
    },
    async reserve(provider, model, task, tokens, reason) {
      const { data, error } = await health
        .rpc('reserve_ai_attempt', {
          p_provider: provider,
          p_model: model,
          p_task: task,
          p_tokens: tokens,
          p_reason: reason,
          p_router_day: env('OPENROUTER_VERIFIED_RPD') === '1000' ? 1000 : 50,
        })
        .abortSignal(AbortSignal.timeout(2000));
      if (error) throw error;
      return data;
    },
    async release(id) {
      const { error } = await health
        .rpc('release_unused_groq', { p_id: id })
        .abortSignal(AbortSignal.timeout(2000));
      if (error) throw error;
    },
    async finish(id, result) {
      const { error } = await health
        .rpc('finish_ai_attempt', {
          p_id: id,
          p_result: result,
        })
        .abortSignal(AbortSignal.timeout(2000));
      if (error) throw error;
    },
  };
}
