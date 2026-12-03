create table public.admin_member_activation (
  member_id uuid primary key references auth.users(id) on delete cascade,
  inactive boolean not null,
  previous_banned_until timestamptz,
  applied_banned_until timestamptz
);

alter table public.admin_member_activation enable row level security;
revoke all on public.admin_member_activation from public, anon, authenticated;

create function public.is_active_app_session() returns boolean
language sql stable security definer set search_path = ''
as $$
  select not exists (
    select 1 from public.admin_member_activation a
    where a.member_id = (select auth.uid())
      and (a.inactive or not exists (
        select 1 from auth.sessions s
        where s.user_id = a.member_id
          and s.id::text = (select auth.jwt()->>'session_id')
      ))
  )
$$;

revoke execute on function public.is_active_app_session() from public, anon;
grant execute on function public.is_active_app_session() to authenticated;

create function public.enforce_active_app_session() returns void
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.is_active_app_session() then
    raise exception 'Member account inactive or session revoked' using errcode = '42501';
  end if;
end;
$$;

revoke execute on function public.enforce_active_app_session() from public;
grant execute on function public.enforce_active_app_session() to anon, authenticated, service_role;

-- The Data API guard also covers write RPCs that bypass table RLS.
do $$
begin
  if exists (
    select 1 from pg_db_role_setting s, unnest(s.setconfig) setting
    where s.setrole = 'authenticator'::regrole
      and setting like 'pgrst.db_pre_request=%'
      and setting <> 'pgrst.db_pre_request=public.enforce_active_app_session'
  ) then
    raise exception 'An existing Data API pre-request hook must call enforce_active_app_session';
  end if;
end;
$$;
alter role authenticator set pgrst.db_pre_request to 'public.enforce_active_app_session';
notify pgrst, 'reload config';

-- Realtime is separate from the Data API pre-request hook.
create policy users_active_app_session on public.users
as restrictive for select to authenticated
using ((select public.is_active_app_session()));

create policy diaries_active_app_session on public.diaries
as restrictive for select to authenticated
using ((select public.is_active_app_session()));

create function public.admin_member_is_active(p_member uuid, p_purpose text)
returns boolean
language plpgsql security definer set search_path = ''
as $$
begin
  perform public.enforce_active_app_session();
  perform public.audit_member_read(p_member, 'member_activation', null, p_purpose);
  return not exists (
    select 1 from public.admin_member_activation a
    where a.member_id = p_member and a.inactive
  );
end;
$$;

create function public.admin_set_member_active(
  p_member uuid, p_active boolean, p_purpose text
) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  actor uuid := public.require_member_view_admin();
  current_ban timestamptz;
  previous_ban timestamptz;
  applied_ban timestamptz;
  currently_inactive boolean;
begin
  if p_active is null then
    raise exception 'An account state is required' using errcode = '22023';
  end if;
  if p_member = actor then
    raise exception 'Administrators cannot change their own account state' using errcode = '42501';
  end if;

  -- Serialize activation changes before re-checking the acting session.
  perform pg_advisory_xact_lock(hashtextextended('kakikaki:member-activation', 0));
  perform public.enforce_active_app_session();
  select u.banned_until into current_ban from auth.users u
  where u.id = p_member and u.deleted_at is null and not coalesce(u.is_anonymous, false)
  for update;
  if not found then
    raise exception 'Member not found' using errcode = 'P0002';
  end if;
  select a.inactive, a.previous_banned_until, a.applied_banned_until
  into currently_inactive, previous_ban, applied_ban
  from public.admin_member_activation a where a.member_id = p_member;
  if p_active = not coalesce(currently_inactive, false) then
    return;
  end if;

  perform public.audit_member_read(p_member,
    case when p_active then 'member_reactivated' else 'member_deactivated' end,
    null, p_purpose);
  if p_active then
    update auth.users set banned_until = previous_ban
    where id = p_member and banned_until is not distinct from applied_ban;
    update public.admin_member_activation
    set inactive = false, previous_banned_until = null, applied_banned_until = null
    where member_id = p_member;
  else
    applied_ban := greatest(current_ban, now() + interval '100 years');
    insert into public.admin_member_activation(member_id, inactive, previous_banned_until, applied_banned_until)
    values (p_member, true, current_ban, applied_ban)
    on conflict (member_id) do update
    set inactive = true, previous_banned_until = excluded.previous_banned_until,
        applied_banned_until = excluded.applied_banned_until;
    update auth.users
    set banned_until = applied_ban
    where id = p_member;
    delete from auth.sessions where user_id = p_member;
  end if;
end;
$$;

revoke execute on function public.admin_member_is_active(uuid,text),
  public.admin_set_member_active(uuid,boolean,text) from public, anon;
grant execute on function public.admin_member_is_active(uuid,text),
  public.admin_set_member_active(uuid,boolean,text) to authenticated;
