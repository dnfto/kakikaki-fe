create or replace function public.finish_ai_attempt(p_id uuid, p_result jsonb)
returns void language plpgsql security invoker set search_path='' as $$
declare
  task_key text;
begin
  update public.ai_attempts set
    status=(p_result->>'status')::int, latency_ms=(p_result->>'ms')::int,
    input_tokens=(p_result->>'input')::int, output_tokens=(p_result->>'output')::int,
    cached_tokens=(p_result->>'cached')::int, metered_usd=(p_result->>'metered')::numeric,
    billed_usd=(p_result->>'cost')::numeric, remaining_requests=(p_result->>'requests')::int,
    remaining_tokens=(p_result->>'tokens')::int,
    request_reset_at=now()+make_interval(secs=>(p_result->>'requestReset')::int),
    token_reset_at=now()+make_interval(secs=>(p_result->>'tokenReset')::int),
    cooldown_until=now()+make_interval(secs=>nullif((p_result->>'seconds')::int,0)),
    failure_kind=p_result->>'kind'
  where id=p_id and status is null
  returning task || '@' || (p_result->>'target') into task_key;
  if found and p_result->>'target' is not null then
    perform public.record_free_ai_result(p_result->>'target',(p_result->>'status')::int,(p_result->>'seconds')::int);
    -- A success records the model's result. Clear its task-specific format
    -- streak too, without shortening concurrent cooldowns or changing totals.
    if (p_result->>'status')::int = 200 then
      update public.free_ai_health
      set streak=0, last_status=200, last_used=now()
      where model=task_key and streak>0 and retry_at<=now() and last_used<=now();
    end if;
  end if;
end;
$$;

