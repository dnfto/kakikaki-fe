-- Free use of personal app features derives from the server-assigned role.
create function public.member_has_unlimited_points(p_member uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.users u where u.id = p_member and u.role = 'admin'
  )
$$;

revoke execute on function public.member_has_unlimited_points(uuid)
from public, anon, authenticated;

create or replace function public.reserve_online_diary_points(p_member uuid, p_diary uuid)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  point_cost integer;
  remaining bigint;
  charge uuid;
begin
  if public.member_has_unlimited_points(p_member) then
    return null;
  end if;

  point_cost := public.online_diary_feedback_point_cost();
  perform public.ensure_point_wallet(p_member);
  update public.user_point_wallets w set balance = w.balance - point_cost
  where w.user_id = p_member and w.balance >= point_cost
  returning w.balance into remaining;
  if not found then
    raise exception 'insufficient_diary_points' using errcode = 'P0001';
  end if;

  insert into public.user_point_ledger(user_id, kind, amount, balance_after, diary_id)
  values (p_member, 'online_feedback', -point_cost, remaining, p_diary)
  returning id into charge;
  return charge;
end;
$$;

-- Without a ledger entry, an unmetered request still needs a recovery time
-- and the same protection against deletion while the worker is processing.
alter table public.diaries add column analysis_unmetered_started_at timestamptz;

create or replace function public.manage_diary_point_reservation() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    if auth.uid() = old.user_id and (
      old.analysis_point_charge_id is not null or old.analysis_unmetered_started_at is not null
    ) then
      if old.feedback_status = 'processing' then
        raise exception 'Feedback is already processing' using errcode = '55000';
      end if;
      if old.analysis_point_charge_id is not null then
        perform public.refund_online_diary_points(old.analysis_point_charge_id);
      end if;
    end if;
    return old;
  end if;

  if new.feedback_status = 'pending'
      and (tg_op = 'INSERT' or old.feedback_status is distinct from 'pending') then
    new.analysis_point_charge_id := public.reserve_online_diary_points(new.user_id, new.id);
    new.analysis_unmetered_started_at := case
      when new.analysis_point_charge_id is null then clock_timestamp()
    end;
  elsif tg_op = 'UPDATE'
      and coalesce(new.feedback_status, '') not in ('pending', 'processing') then
    if old.analysis_point_charge_id is not null and new.feedback_status is distinct from 'completed' then
      perform public.refund_online_diary_points(old.analysis_point_charge_id);
    end if;
    new.analysis_point_charge_id := null;
    new.analysis_unmetered_started_at := null;
  end if;
  return new;
end;
$$;

create or replace function public.get_my_points() returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  member uuid := auth.uid();
  unlimited boolean;
begin
  perform public.enforce_active_app_session();
  if member is null then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;
  unlimited := public.member_has_unlimited_points(member);

  with expired as (
    select d.id from public.diaries d left join public.user_point_ledger l
      on l.id = d.analysis_point_charge_id
    where d.user_id = member and d.feedback_status in ('pending', 'processing')
      and coalesce(l.created_at, d.analysis_unmetered_started_at) < now() - interval '30 minutes'
    for update of d skip locked
  )
  update public.diaries d set feedback_status = 'failed'
  from expired e where d.id = e.id;

  perform public.ensure_point_wallet(member);
  return (select jsonb_build_object(
    'balance', w.balance,
    'online_feedback_cost', case when unlimited then 0 else public.online_diary_feedback_point_cost() end,
    'has_unlimited_points', unlimited
  ) from public.user_point_wallets w where w.user_id = member);
end;
$$;

create or replace function public.submit_online_diary_feedback_at_cost(
  p_request_id uuid, p_expected_user_id uuid, p_diary_id uuid,
  p_created_at timestamptz, p_content text, p_language_code text, p_is_shared boolean,
  p_expected_cost integer
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  member uuid := auth.uid();
  unlimited boolean;
begin
  perform public.enforce_active_app_session();
  if member is null or member is distinct from p_expected_user_id then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;
  -- Hold a qualifying role through the reservation trigger if it is being revoked.
  perform 1 from public.users u where u.id = member and u.role = 'admin' for share;
  unlimited := found;
  if p_request_id is null
      or (not unlimited and (p_expected_cost is null or p_expected_cost < 1)) then
    raise exception 'A request ID and diary feedback cost are required' using errcode = '22023';
  end if;

  if not unlimited then
    -- Use the same request lock as the existing idempotent submission function.
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
      'kakikaki:online-diary:' || member::text || ':' || p_request_id::text, 0
    ));
    if not exists (
      select 1 from public.diary_online_feedback_requests r
      where r.user_id = member and r.request_id = p_request_id
    ) then
      perform pg_catalog.pg_advisory_xact_lock_shared(
        pg_catalog.hashtextextended('kakikaki:online-diary-feedback-price', 0)
      );
      if p_expected_cost <> public.online_diary_feedback_point_cost() then
        raise exception 'diary_feedback_cost_changed' using errcode = 'P0001';
      end if;
    end if;
  end if;

  return public.submit_online_diary_feedback(
    p_request_id, p_expected_user_id, p_diary_id, p_created_at,
    p_content, p_language_code, p_is_shared
  );
end;
$$;

notify pgrst, 'reload schema';
