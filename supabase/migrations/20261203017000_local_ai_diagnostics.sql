create table public.local_ai_diagnostics (
  id bigint generated always as identity primary key,
  reporter_id uuid not null references auth.users(id) on delete cascade,
  event_id uuid not null,
  recorded_at timestamptz not null default now(),
  platform text not null check (platform in ('ios', 'ios_simulator', 'android', 'macos', 'other')),
  phase text not null check (phase in ('availability', 'download', 'correction', 'save')),
  code text not null check (code in (
    'available', 'unavailable', 'disabled', 'downloadable', 'downloading',
    'model_not_ready', 'unsupported_device', 'unsupported_language',
    'simulator_unavailable', 'input_too_long', 'busy', 'device_limit', 'rejected',
    'invalid_response', 'failed', 'timeout', 'missing_bridge', 'success'
  )),
  sdk_code integer check (sdk_code between -1000000 and 1000000),
  underlying_code integer check (underlying_code between -1000000 and 1000000),
  os_major integer check (os_major between 0 and 999),
  os_minor integer check (os_minor between 0 and 999),
  app_build integer check (app_build between 1 and 2100000000),
  elapsed_ms integer check (elapsed_ms between 0 and 900000),
  unique (reporter_id, event_id)
);

alter table public.local_ai_diagnostics enable row level security;
revoke all on public.local_ai_diagnostics from public, anon, authenticated;
revoke all on sequence public.local_ai_diagnostics_id_seq from public, anon, authenticated;

create index local_ai_diagnostics_by_reporter
  on public.local_ai_diagnostics (reporter_id, recorded_at desc);
create index local_ai_diagnostics_by_age
  on public.local_ai_diagnostics (recorded_at);

create function public.report_local_ai_diagnostic(
  p_event_id uuid,
  p_platform text,
  p_phase text,
  p_code text,
  p_sdk_code integer default null,
  p_underlying_code integer default null,
  p_os_major integer default null,
  p_os_minor integer default null,
  p_app_build integer default null,
  p_elapsed_ms integer default null
)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  reporter uuid := auth.uid();
begin
  perform public.enforce_active_app_session();
  if not exists (
    select 1 from auth.users u
    where u.id = reporter and u.deleted_at is null and not coalesce(u.is_anonymous, false)
  ) then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('kakikaki:local-ai:' || reporter::text, 0));
  if (select count(*) from public.local_ai_diagnostics d
      where d.reporter_id = reporter and d.recorded_at > now() - interval '24 hours') >= 120 then
    return;
  end if;

  insert into public.local_ai_diagnostics (
    reporter_id, event_id, platform, phase, code, sdk_code, underlying_code,
    os_major, os_minor, app_build, elapsed_ms
  ) values (
    reporter, p_event_id, p_platform, p_phase, p_code, p_sdk_code, p_underlying_code,
    p_os_major, p_os_minor, p_app_build, p_elapsed_ms
  )
  on conflict (reporter_id, event_id) do nothing;

  -- Also prune during normal use on deployments without pg_cron.
  delete from public.local_ai_diagnostics d
  using (
    select expired.id from public.local_ai_diagnostics expired
    where expired.recorded_at < now() - interval '30 days'
    order by expired.recorded_at
    limit 500
    for update skip locked
  ) expired
  where d.id = expired.id;
end;
$$;

create function public.admin_list_local_ai_diagnostics(p_before_id bigint default null)
returns table (
  id bigint,
  recorded_at timestamptz,
  platform text,
  phase text,
  code text,
  sdk_code integer,
  underlying_code integer,
  os_major integer,
  os_minor integer,
  app_build integer,
  elapsed_ms integer
)
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.enforce_active_app_session();
  perform public.require_member_view_admin();
  return query
    select d.id, d.recorded_at, d.platform, d.phase, d.code, d.sdk_code,
           d.underlying_code, d.os_major, d.os_minor, d.app_build, d.elapsed_ms
    from public.local_ai_diagnostics d
    where d.recorded_at >= now() - interval '30 days'
      and d.id < coalesce(p_before_id, 9223372036854775807::bigint)
    order by d.id desc
    limit 50;
end;
$$;

revoke execute on function public.report_local_ai_diagnostic(
  uuid, text, text, text, integer, integer, integer, integer, integer, integer
), public.admin_list_local_ai_diagnostics(bigint) from public, anon;
grant execute on function public.report_local_ai_diagnostic(
  uuid, text, text, text, integer, integer, integer, integer, integer, integer
), public.admin_list_local_ai_diagnostics(bigint) to authenticated;

do $$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is not null then
    perform cron.schedule(
      'kakikaki-local-ai-retention',
      '15 3 * * *',
      'delete from public.local_ai_diagnostics where recorded_at < now() - interval ''30 days'''
    );
  end if;
end;
$$;

notify pgrst, 'reload schema';
