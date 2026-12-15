-- Only public model IDs and aggregate results, shared by all Edge workers.
create table public.free_ai_health (
  model text primary key check (model = '@account' or right(model, 5) = ':free'),
  successes bigint not null default 0,
  failures bigint not null default 0,
  streak integer not null default 0,
  last_status integer not null,
  last_used timestamptz not null default now(),
  retry_at timestamptz not null default now()
);
alter table public.free_ai_health enable row level security;
revoke all on public.free_ai_health from public, anon, authenticated;
grant select, insert, update on public.free_ai_health to service_role;

create function public.record_free_ai_result(p_model text, p_status integer, p_wait integer)
returns void language sql security invoker set search_path = '' as $$
  insert into public.free_ai_health as h
    (model, successes, failures, streak, last_status, retry_at)
  values (p_model, (p_status = 200)::int, (p_status <> 200)::int,
    (p_status <> 200)::int, p_status, now() + make_interval(secs => p_wait))
  on conflict (model) do update set
    successes = h.successes + excluded.successes,
    failures = h.failures + excluded.failures,
    streak = case when p_status = 200 then 0 else least(10, h.streak + 1) end,
    last_status = p_status, last_used = now(),
    retry_at = greatest(h.retry_at, excluded.retry_at);
$$;
revoke all on function public.record_free_ai_result(text,integer,integer) from public, anon, authenticated;
grant execute on function public.record_free_ai_result(text,integer,integer) to service_role;
