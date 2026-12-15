-- Service-only bookkeeping. No content, client identifiers, hashes or API keys.
alter table public.free_ai_health drop constraint free_ai_health_model_check;
alter table public.free_ai_health add constraint free_ai_health_model_check
  check (length(model) between 1 and 240);

create table public.ai_attempts (
  id uuid primary key default gen_random_uuid(),
  started_at timestamptz not null default now(),
  provider text not null check (provider in ('openrouter','cloudflare','groq','gemini')),
  model text not null, task text not null check (task in ('diary','enrichment','grammar','chat')),
  paid boolean generated always as (provider='gemini') stored,
  fallback_reason text, status integer, latency_ms integer,
  input_tokens integer, output_tokens integer, cached_tokens integer,
  reserved_tokens integer not null,
  metered_usd numeric, billed_usd numeric,
  remaining_requests integer, remaining_tokens integer,
  request_reset_at timestamptz, token_reset_at timestamptz,
  cooldown_until timestamptz, failure_kind text,
  check ((provider='gemini') = (fallback_reason is not null))
);
create index ai_attempts_time on public.ai_attempts(provider, started_at desc);
alter table public.ai_attempts enable row level security;
revoke all on public.ai_attempts from public, anon, authenticated;
grant select, insert, update on public.ai_attempts to service_role;

-- Reserve before inference so parallel workers cannot all spend the same last slot.
-- Free plans still enforce their own limits, including usage outside Kakikaki.
create function public.reserve_ai_attempt(p_provider text, p_model text, p_task text,
  p_tokens integer, p_reason text, p_router_day integer)
returns uuid language plpgsql security invoker set search_path='' as $$
declare
  v_id uuid;
  v_rpm int;
  v_day int;
  v_tpm bigint;
  v_tpd bigint;
begin
  perform pg_advisory_xact_lock(hashtext('kakikaki.ai.' || p_provider));
  select count(*) filter (where started_at > now()-interval '1 minute'),
    count(*) filter (where p_provider<>'openrouter' or started_at>=date_trunc('day',now(),'UTC')),
    coalesce(sum(coalesce(input_tokens+output_tokens,reserved_tokens)) filter (where started_at > now()-interval '1 minute'),0),
    coalesce(sum(coalesce(input_tokens+output_tokens,reserved_tokens)),0)
    into v_rpm,v_day,v_tpm,v_tpd from public.ai_attempts
    where provider=p_provider and started_at >= case when p_provider='openrouter'
      then least(date_trunc('day',now(),'UTC'),now()-interval '1 minute') else now()-interval '24 hours' end
      and (p_provider <> 'groq' or model=p_model);
  if (p_provider='openrouter' and (v_rpm >= 20 or v_day >= case when p_router_day=1000 then 1000 else 50 end))
    or (p_provider='cloudflare' and v_rpm >= 300)
    or (p_provider='groq' and (v_rpm>=10 or v_day>=100 or v_tpm+p_tokens>8000 or v_tpd+p_tokens>200000))
  then return null; end if;
  insert into public.ai_attempts(provider,model,task,reserved_tokens,fallback_reason)
    values (p_provider,p_model,p_task,p_tokens,p_reason) returning id into v_id;
  return v_id;
end;
$$;

create function public.finish_ai_attempt(p_id uuid, p_result jsonb)
returns void language plpgsql security invoker set search_path='' as $$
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
  where id=p_id and status is null;
  if found and p_result->>'target' is not null then
    perform public.record_free_ai_result(p_result->>'target',(p_result->>'status')::int,(p_result->>'seconds')::int);
  end if;
end;
$$;

create view public.ai_recent_health with (security_invoker=true) as
select provider,model,task,count(*) as attempts,avg((status=200)::int) as success_rate,
  avg(latency_ms) as latency_ms
from public.ai_attempts where started_at >= now()-interval '1 hour' and status is not null
group by provider,model,task;

create view public.ai_daily_usage with (security_invoker=true) as
select (started_at at time zone 'UTC')::date as day,provider,model,task,paid,
  count(*) as attempts,count(*) filter(where status=200) as successes,
  count(*) filter(where status<>200) as failures,count(*) filter(where status=429) as rate_limits,
  count(*) filter(where status is null) as unconfirmed,
  count(fallback_reason) as paid_fallbacks,avg(latency_ms) as average_ms,
  sum(input_tokens) as input_tokens,sum(output_tokens) as output_tokens,
  sum(metered_usd) as metered_usd,sum(billed_usd) as billed_usd,
  count(*) filter(where billed_usd is null) as unreconciled,
  count(*) filter(where started_at>now()-interval '1 minute') as last_minute
from public.ai_attempts group by 1,2,3,4,5;

revoke all on public.ai_daily_usage, public.ai_recent_health from public,anon,authenticated;
grant select on public.ai_daily_usage, public.ai_recent_health to service_role;
revoke all on function public.reserve_ai_attempt(text,text,text,integer,text,integer),
  public.finish_ai_attempt(uuid,jsonb) from public,anon,authenticated;
grant execute on function public.reserve_ai_attempt(text,text,text,integer,text,integer),
  public.finish_ai_attempt(uuid,jsonb) to service_role;

-- Invoice exports aggregate charges. Keep those totals separate from per-call
-- list-rate usage, so credits and discounts are never assigned to invented calls.
create table public.ai_gemini_billing (
  usage_day date primary key,
  billed_usd numeric not null,
  reconciled_at timestamptz not null default now()
);
alter table public.ai_gemini_billing enable row level security;
revoke all on public.ai_gemini_billing from public,anon,authenticated;
grant select,insert,update on public.ai_gemini_billing to service_role;

create view public.ai_daily_mix with (security_invoker=true) as
select u.day,sum(attempts) filter(where not paid) as free_attempts,
  sum(paid_fallbacks) as paid_attempts,
  round(100.0*sum(paid_fallbacks)/sum(attempts),2) as paid_percent,
  sum(metered_usd) as gemini_metered_usd,b.billed_usd as gemini_billed_usd
from public.ai_daily_usage u left join public.ai_gemini_billing b on b.usage_day=u.day
group by u.day,b.billed_usd;
revoke all on public.ai_daily_mix from public,anon,authenticated;
grant select on public.ai_daily_mix to service_role;
