create table public.local_ai_diagnostic_notes (
  id bigint generated always as identity primary key,
  diagnostic_id bigint not null references public.local_ai_diagnostics(id) on delete cascade,
  admin_id uuid not null,
  request_id uuid not null,
  likely_cause text not null check (char_length(likely_cause) between 1 and 2000),
  recommended_fix text not null check (char_length(recommended_fix) between 1 and 2000),
  created_at timestamptz not null default now(),
  unique (admin_id, request_id)
);

alter table public.local_ai_diagnostic_notes enable row level security;
revoke all on public.local_ai_diagnostic_notes from public, anon, authenticated;
revoke all on sequence public.local_ai_diagnostic_notes_id_seq from public, anon, authenticated;

create index local_ai_diagnostic_notes_by_log
  on public.local_ai_diagnostic_notes (diagnostic_id, id desc);

create function public.admin_list_local_ai_diagnostic_notes(
  p_diagnostic_id bigint,
  p_before_id bigint default null
)
returns table (
  id bigint,
  likely_cause text,
  recommended_fix text,
  created_at timestamptz
)
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.enforce_active_app_session();
  perform public.require_member_view_admin();
  return query
    select n.id, n.likely_cause, n.recommended_fix, n.created_at
    from public.local_ai_diagnostic_notes n
    join public.local_ai_diagnostics d on d.id = n.diagnostic_id
    where n.diagnostic_id = p_diagnostic_id
      and d.recorded_at >= now() - interval '30 days'
      and (p_before_id is null or n.id < p_before_id)
    order by n.id desc
    limit 30;
end;
$$;

create function public.admin_add_local_ai_diagnostic_note(
  p_diagnostic_id bigint,
  p_likely_cause text,
  p_recommended_fix text,
  p_request_id uuid
)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  actor uuid;
  cause text := regexp_replace(p_likely_cause, '(^[[:space:]]+|[[:space:]]+$)', '', 'g');
  fix text := regexp_replace(p_recommended_fix, '(^[[:space:]]+|[[:space:]]+$)', '', 'g');
  saved public.local_ai_diagnostic_notes%rowtype;
begin
  perform public.enforce_active_app_session();
  actor := public.require_member_view_admin();
  if p_request_id is null
    or not coalesce(char_length(cause) between 1 and 2000, false)
    or not coalesce(char_length(fix) between 1 and 2000, false)
  then
    raise exception 'A request ID and two nonblank note fields within 2000 characters are required'
      using errcode = '22023';
  end if;

  insert into public.local_ai_diagnostic_notes (
    diagnostic_id, admin_id, request_id, likely_cause, recommended_fix
  )
  select d.id, actor, p_request_id, cause, fix
  from public.local_ai_diagnostics d
  where d.id = p_diagnostic_id
    and d.recorded_at >= now() - interval '30 days'
  on conflict (admin_id, request_id) do nothing
  returning * into saved;

  if not found then
    select n.* into saved
    from public.local_ai_diagnostic_notes n
    join public.local_ai_diagnostics d on d.id = n.diagnostic_id
    where n.admin_id = actor
      and n.request_id = p_request_id
      and d.recorded_at >= now() - interval '30 days';

    if not found then
      raise exception 'Diagnostic not found' using errcode = 'P0002';
    end if;
    if saved.diagnostic_id is distinct from p_diagnostic_id
      or saved.likely_cause is distinct from cause
      or saved.recommended_fix is distinct from fix
    then
      raise exception 'Request ID already used for a different note' using errcode = '22023';
    end if;
  end if;

  return jsonb_build_object(
    'id', saved.id,
    'likely_cause', saved.likely_cause,
    'recommended_fix', saved.recommended_fix,
    'created_at', saved.created_at
  );
end;
$$;

revoke execute on function public.admin_list_local_ai_diagnostic_notes(bigint, bigint),
  public.admin_add_local_ai_diagnostic_note(bigint, text, text, uuid)
  from public, anon;
grant execute on function public.admin_list_local_ai_diagnostic_notes(bigint, bigint),
  public.admin_add_local_ai_diagnostic_note(bigint, text, text, uuid)
  to authenticated;

notify pgrst, 'reload schema';
