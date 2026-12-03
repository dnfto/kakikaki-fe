create table public.online_diary_feedback_prices (
  version bigint generated always as identity primary key,
  cost integer not null check (cost between 1 and 100000),
  changed_by uuid,
  reason text check (char_length(reason) <= 500),
  changed_at timestamptz not null default clock_timestamp()
);

alter table public.online_diary_feedback_prices enable row level security;
revoke all on public.online_diary_feedback_prices from public, anon, authenticated;
revoke all on sequence public.online_diary_feedback_prices_version_seq
  from public, anon, authenticated;

insert into public.online_diary_feedback_prices (cost)
values (public.online_diary_feedback_point_cost());

create or replace function public.online_diary_feedback_point_cost() returns integer
language sql stable set search_path = ''
as $$
  select p.cost from public.online_diary_feedback_prices p
  order by p.version desc limit 1
$$;

create function public.admin_get_diary_point_costs() returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  perform public.enforce_active_app_session();
  perform public.require_member_view_admin();
  return (
    select jsonb_build_object('online_feedback_cost', p.cost, 'version', p.version)
    from public.online_diary_feedback_prices p
    order by p.version desc limit 1
  );
end;
$$;

create function public.admin_set_online_diary_point_cost(
  p_cost integer, p_expected_version bigint, p_reason text
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  actor uuid;
  price public.online_diary_feedback_prices%rowtype;
  change_reason text := nullif(btrim(p_reason), '');
begin
  perform public.enforce_active_app_session();
  actor := public.require_member_view_admin();
  if p_cost is null or p_cost not between 1 and 100000 or p_expected_version is null
      or char_length(change_reason) > 500 then
    raise exception 'Invalid diary feedback cost' using errcode = '22023';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('kakikaki:online-diary-feedback-price', 0)
  );
  select * into strict price from public.online_diary_feedback_prices
  order by version desc limit 1;
  if price.version <> p_expected_version then
    raise exception 'point_cost_conflict' using errcode = 'P0001';
  end if;
  if price.cost <> p_cost then
    insert into public.online_diary_feedback_prices (cost, changed_by, reason)
    values (p_cost, actor, change_reason)
    returning * into price;
  end if;
  return jsonb_build_object('online_feedback_cost', price.cost, 'version', price.version);
end;
$$;

create function public.submit_online_diary_feedback_at_cost(
  p_request_id uuid, p_expected_user_id uuid, p_diary_id uuid,
  p_created_at timestamptz, p_content text, p_language_code text, p_is_shared boolean,
  p_expected_cost integer
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  member uuid := auth.uid();
begin
  perform public.enforce_active_app_session();
  if member is null or member is distinct from p_expected_user_id then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;
  if p_request_id is null or p_expected_cost is null or p_expected_cost < 1 then
    raise exception 'A request ID and diary feedback cost are required' using errcode = '22023';
  end if;

  -- Use the same request lock as the existing idempotent submission function.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    'kakikaki:online-diary:' || member::text || ':' || p_request_id::text, 0
  ));
  if not exists (
    select 1 from public.diary_online_feedback_requests r
    where r.user_id = member and r.request_id = p_request_id
  ) then
    -- Hold the price constant until the diary insertion and debit have committed.
    perform pg_catalog.pg_advisory_xact_lock_shared(
      pg_catalog.hashtextextended('kakikaki:online-diary-feedback-price', 0)
    );
    if p_expected_cost <> public.online_diary_feedback_point_cost() then
      raise exception 'diary_feedback_cost_changed' using errcode = 'P0001';
    end if;
  end if;

  return public.submit_online_diary_feedback(
    p_request_id, p_expected_user_id, p_diary_id, p_created_at,
    p_content, p_language_code, p_is_shared
  );
end;
$$;

revoke execute on function public.admin_get_diary_point_costs(),
  public.admin_set_online_diary_point_cost(integer,bigint,text),
  public.submit_online_diary_feedback_at_cost(uuid,uuid,uuid,timestamptz,text,text,boolean,integer)
from public, anon;
grant execute on function public.admin_get_diary_point_costs(),
  public.admin_set_online_diary_point_cost(integer,bigint,text),
  public.submit_online_diary_feedback_at_cost(uuid,uuid,uuid,timestamptz,text,text,boolean,integer)
to authenticated;

notify pgrst, 'reload schema';
