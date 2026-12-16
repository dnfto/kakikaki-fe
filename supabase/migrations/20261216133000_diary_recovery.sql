-- Readings must include words already in the recommendation library. Return
-- every variant for each key so the caller can reject conflicting readings.
create or replace function public.diary_readings(p_words text[])
returns table(word text, reading text)
language sql stable security invoker set search_path = '' as $$
  select distinct d.word, d.reading
  from public.dictionary_lookup_entries d
  where cardinality(p_words) between 1 and 40
    and d.word = any(p_words);
$$;

-- Only consulted after denied reservations and exhaustion of other options.
-- Wait until the whole rolling minute has cleared. No prediction of provider
-- quota or reservation here. reserve_ai_attempt remains authoritative.
create or replace function public.diary_groq_window(p_models text[])
returns table(model text, wait_ms integer)
language sql stable security invoker set search_path = '' as $$
  select a.model, greatest(0, ceil(1000 * extract(epoch from
    (max(a.started_at) + interval '1 minute' - now())))::integer)
  from public.ai_attempts a
  where a.provider = 'groq' and a.model = any(p_models)
    and a.started_at >= now() - interval '24 hours'
  group by a.model
  having count(*) < 100
    and sum(coalesce(a.input_tokens + a.output_tokens, a.reserved_tokens)) + 8000 <= 200000;
$$;

revoke all on function public.diary_readings(text[]), public.diary_groq_window(text[])
  from public, anon, authenticated;
grant execute on function public.diary_readings(text[]), public.diary_groq_window(text[])
  to service_role;
notify pgrst, 'reload schema';
