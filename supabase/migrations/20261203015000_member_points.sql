create table public.user_point_wallets (
  -- Realtime delete events can include the primary key without an RLS check.
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users(id) on delete cascade,
  balance bigint not null check (balance >= 0)
);

create table public.user_point_ledger (
  id uuid primary key default gen_random_uuid(),
  sequence bigint generated always as identity,
  user_id uuid not null references public.user_point_wallets(user_id) on delete cascade,
  kind text not null,
  amount integer not null,
  balance_after bigint not null check (balance_after >= 0),
  reason text,
  diary_id uuid,
  reversal_of uuid unique,
  actor_id uuid,
  request_id uuid,
  created_at timestamptz not null default clock_timestamp(),
  check (
    (kind = 'starter' and amount > 0)
    or (kind = 'online_feedback' and amount < 0 and diary_id is not null)
    or (kind = 'online_feedback_refund' and amount > 0
        and diary_id is not null and reversal_of is not null)
    or (kind = 'admin_grant' and amount > 0
        and actor_id is not null and request_id is not null and reason is not null)
  )
);

create index user_point_ledger_history on public.user_point_ledger(user_id, sequence desc);
create unique index user_point_ledger_admin_requests
  on public.user_point_ledger(actor_id, request_id) where kind = 'admin_grant';

create table public.diary_online_feedback_requests (
  user_id uuid not null references auth.users(id) on delete cascade,
  request_id uuid not null,
  diary_id uuid not null,
  payload_hash bytea not null,
  primary key (user_id, request_id)
);

alter table public.user_point_wallets enable row level security;
alter table public.user_point_ledger enable row level security;
alter table public.diary_online_feedback_requests enable row level security;

revoke all on public.user_point_wallets, public.user_point_ledger,
  public.diary_online_feedback_requests from public, anon, authenticated;
revoke all on sequence public.user_point_ledger_sequence_seq from public, anon, authenticated;
grant select on public.user_point_wallets to authenticated;
create policy point_wallet_read_own on public.user_point_wallets
for select to authenticated using (
  user_id = (select auth.uid()) and (select public.is_active_app_session())
);

do $$
begin
  if exists (
    select 1 from pg_catalog.pg_publication
    where pubname = 'supabase_realtime' and not puballtables
  ) then
    alter publication supabase_realtime add table public.user_point_wallets;
  end if;
end;
$$;

-- Starting points are initialized once per account, including members created
-- before this migration and social members without a public profile row.
create function public.ensure_point_wallet(p_member uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  starter_points constant integer := 100;
begin
  insert into public.user_point_wallets(user_id, balance)
  values (p_member, starter_points)
  on conflict (user_id) do nothing;
  if found then
    insert into public.user_point_ledger(user_id, kind, amount, balance_after)
    values (p_member, 'starter', starter_points, starter_points);
  end if;
end;
$$;

create function public.initialize_member_point_wallet() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.deleted_at is null and not coalesce(new.is_anonymous, false) then
    perform public.ensure_point_wallet(new.id);
  end if;
  return new;
end;
$$;

create trigger initialize_member_point_wallet
after insert or update of is_anonymous on auth.users
for each row execute function public.initialize_member_point_wallet();

do $$
declare
  initialized_members bigint;
begin
  perform public.ensure_point_wallet(u.id)
  from auth.users u
  where u.deleted_at is null and not coalesce(u.is_anonymous, false);
  get diagnostics initialized_members = row_count;
  raise notice 'Initialized 100-point starter wallets for % members', initialized_members;
end;
$$;

create function public.online_diary_feedback_point_cost() returns integer
language sql immutable set search_path = ''
as $$ select 1 $$;

create function public.reserve_online_diary_points(p_member uuid, p_diary uuid)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  point_cost integer := public.online_diary_feedback_point_cost();
  remaining bigint;
  charge uuid;
begin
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

create function public.refund_online_diary_points(p_charge uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  charge public.user_point_ledger%rowtype;
  remaining bigint;
begin
  select * into charge from public.user_point_ledger
  where id = p_charge and kind = 'online_feedback' for update;
  if not found or exists (select 1 from public.user_point_ledger where reversal_of = p_charge) then
    return;
  end if;

  update public.user_point_wallets w set balance = w.balance - charge.amount
  where w.user_id = charge.user_id returning w.balance into remaining;
  insert into public.user_point_ledger(
    user_id, kind, amount, balance_after, diary_id, reversal_of
  ) values (
    charge.user_id, 'online_feedback_refund', -charge.amount, remaining, charge.diary_id, p_charge
  );
end;
$$;

alter table public.diaries add column analysis_point_charge_id uuid;
create index diaries_active_point_charge on public.diaries(user_id)
where analysis_point_charge_id is not null;

create function public.manage_diary_point_reservation() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    if old.analysis_point_charge_id is not null and auth.uid() = old.user_id then
      if old.feedback_status = 'processing' then
        raise exception 'Feedback is already processing' using errcode = '55000';
      end if;
      perform public.refund_online_diary_points(old.analysis_point_charge_id);
    end if;
    return old;
  end if;

  if new.feedback_status = 'pending'
      and (tg_op = 'INSERT' or old.feedback_status is distinct from 'pending') then
    new.analysis_point_charge_id := public.reserve_online_diary_points(new.user_id, new.id);
  elsif tg_op = 'UPDATE' and old.analysis_point_charge_id is not null
      and coalesce(new.feedback_status, '') not in ('pending', 'processing') then
    if new.feedback_status is distinct from 'completed' then
      perform public.refund_online_diary_points(old.analysis_point_charge_id);
    end if;
    new.analysis_point_charge_id := null;
  end if;
  return new;
end;
$$;

create trigger reserve_or_release_diary_points
before insert or update of feedback_status or delete on public.diaries
for each row execute function public.manage_diary_point_reservation();

-- The deployed worker can keep its existing RPC. New pending rows already
-- have a reservation; requests pending before migration keep their old charge.
create or replace function public.claim_diary_analysis(p_diary_id uuid, p_user_id uuid, p_content text)
returns text
language plpgsql security definer set search_path = ''
as $$
begin
  perform 1 from public.diaries d
  where d.id = p_diary_id and d.user_id = p_user_id and d.content = p_content
    and d.feedback_status = 'pending' for update;
  if not found then
    return 'ignored';
  end if;

  if char_length(p_content) > public.diary_character_limit(p_user_id) then
    update public.diaries set feedback_status = 'failed' where id = p_diary_id;
    return 'length';
  end if;

  update public.diaries set feedback_status = 'processing' where id = p_diary_id;
  return 'claimed';
end;
$$;

create function public.submit_online_diary_feedback(
  p_request_id uuid, p_expected_user_id uuid, p_diary_id uuid,
  p_created_at timestamptz, p_content text, p_language_code text, p_is_shared boolean
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  member uuid := auth.uid();
  previous public.diary_online_feedback_requests%rowtype;
  fingerprint bytea;
  saved_id uuid;
  previous_status text;
  previous_content text;
begin
  perform public.enforce_active_app_session();
  if member is null or member is distinct from p_expected_user_id then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;
  if p_request_id is null or p_content is null or char_length(btrim(p_content)) = 0
      or char_length(p_content) > 1000 or p_created_at is null or not isfinite(p_created_at)
      or p_language_code is null or p_language_code not in ('ko', 'ja', 'en') then
    raise exception 'Invalid online diary feedback request' using errcode = '22023';
  end if;

  fingerprint := sha256(convert_to(jsonb_build_array(
    p_diary_id, p_created_at at time zone 'UTC', p_content, p_language_code, p_is_shared
  )::text, 'UTF8'));
  perform pg_advisory_xact_lock(hashtextextended(
    'kakikaki:online-diary:' || member::text || ':' || p_request_id::text, 0
  ));
  select * into previous from public.diary_online_feedback_requests r
  where r.user_id = member and r.request_id = p_request_id;
  if found then
    if previous.payload_hash <> fingerprint then
      raise exception 'Request ID was already used' using errcode = '22023';
    end if;
    return previous.diary_id;
  end if;

  if p_diary_id is null then
    if char_length(btrim(p_content)) < 10 then
      raise exception 'Invalid online diary feedback request' using errcode = '22023';
    end if;
    insert into public.diaries(
      user_id, created_at, content, language_code, feedback_status, is_shared, share_feedback
    ) values (
      member, p_created_at, p_content, p_language_code, 'pending',
      coalesce(p_is_shared, false), coalesce(p_is_shared, false)
    ) returning id into saved_id;
  else
    select d.feedback_status, d.content into previous_status, previous_content
    from public.diaries d
    where d.id = p_diary_id and d.user_id = member for update;
    if not found then
      raise exception 'Diary not found' using errcode = '42501';
    end if;
    if previous_status in ('pending', 'processing') then
      raise exception 'Feedback is already processing' using errcode = '55000';
    end if;
    if char_length(btrim(p_content)) < 10
        and (previous_status is distinct from 'failed' or previous_content is distinct from p_content) then
      raise exception 'Invalid online diary feedback request' using errcode = '22023';
    end if;
    update public.diaries
    set content = p_content, language_code = p_language_code, feedback_status = 'pending',
        corrected_content = null, correction_notes = null,
        content_furigana = null, corrected_content_furigana = null,
        is_shared = coalesce(p_is_shared, is_shared),
        share_feedback = coalesce(p_is_shared, share_feedback)
    where id = p_diary_id returning id into saved_id;
  end if;

  insert into public.diary_online_feedback_requests(user_id, request_id, diary_id, payload_hash)
  values (member, p_request_id, saved_id, fingerprint);
  return saved_id;
end;
$$;

create function public.get_my_points() returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  member uuid := auth.uid();
begin
  perform public.enforce_active_app_session();
  if member is null then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;

  -- A worker that terminated before reporting a result must not hold points
  -- indefinitely. A later balance refresh releases abandoned reservations.
  with expired as (
    select d.id from public.diaries d join public.user_point_ledger l
      on l.id = d.analysis_point_charge_id
    where d.user_id = member and d.feedback_status in ('pending', 'processing')
      and l.created_at < now() - interval '30 minutes'
    for update of d skip locked
  )
  update public.diaries d set feedback_status = 'failed'
  from expired e where d.id = e.id;

  perform public.ensure_point_wallet(member);
  return (select jsonb_build_object(
    'balance', w.balance, 'online_feedback_cost', public.online_diary_feedback_point_cost()
  ) from public.user_point_wallets w where w.user_id = member);
end;
$$;

create function public.list_my_point_history(p_limit integer default 50, p_offset integer default 0)
returns table(id uuid, amount integer, balance_after bigint, kind text, reason text, created_at timestamptz)
language plpgsql security definer set search_path = ''
as $$
declare
  member uuid := auth.uid();
begin
  perform public.enforce_active_app_session();
  if member is null then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;
  perform public.ensure_point_wallet(member);
  return query
    select l.id, l.amount, l.balance_after, l.kind,
           case when l.kind <> 'admin_grant' then l.reason end, l.created_at
    from public.user_point_ledger l where l.user_id = member
    order by l.sequence desc
    limit greatest(1, least(coalesce(p_limit, 50), 100)) offset greatest(0, coalesce(p_offset, 0));
end;
$$;

create function public.admin_get_member_points(p_member uuid, p_purpose text) returns bigint
language plpgsql security definer set search_path = ''
as $$
begin
  perform public.enforce_active_app_session();
  perform public.audit_member_read(p_member, 'points', null, p_purpose);
  perform public.ensure_point_wallet(p_member);
  return (select w.balance from public.user_point_wallets w where w.user_id = p_member);
end;
$$;

create function public.admin_grant_member_points(
  p_member uuid, p_amount integer, p_reason text, p_request_id uuid
) returns bigint
language plpgsql security definer set search_path = ''
as $$
declare
  actor uuid := public.require_member_view_admin();
  grant_reason text := btrim(p_reason);
  previous public.user_point_ledger%rowtype;
  remaining bigint;
begin
  perform public.enforce_active_app_session();
  if p_amount is null or p_amount not between 1 and 1000000 or p_request_id is null
      or grant_reason is null or char_length(grant_reason) not between 1 and 500 then
    raise exception 'Invalid point grant' using errcode = '22023';
  end if;
  if not exists (select 1 from auth.users u where u.id = p_member
      and u.deleted_at is null and not coalesce(u.is_anonymous, false)) then
    raise exception 'Member not found' using errcode = 'P0002';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(
    'kakikaki:admin-point-grant:' || actor::text || ':' || p_request_id::text, 0
  ));
  select * into previous from public.user_point_ledger l
  where l.actor_id = actor and l.request_id = p_request_id and l.kind = 'admin_grant';
  if found then
    if previous.user_id <> p_member or previous.amount <> p_amount or previous.reason <> grant_reason then
      raise exception 'Request ID was already used' using errcode = '22023';
    end if;
    return (select w.balance from public.user_point_wallets w where w.user_id = p_member);
  end if;

  perform public.ensure_point_wallet(p_member);
  update public.user_point_wallets w set balance = w.balance + p_amount
  where w.user_id = p_member returning w.balance into remaining;
  insert into public.user_point_ledger(
    user_id, kind, amount, balance_after, reason, actor_id, request_id
  ) values (p_member, 'admin_grant', p_amount, remaining, grant_reason, actor, p_request_id);
  return remaining;
end;
$$;

revoke execute on function public.ensure_point_wallet(uuid), public.initialize_member_point_wallet(),
  public.online_diary_feedback_point_cost(),
  public.reserve_online_diary_points(uuid,uuid), public.refund_online_diary_points(uuid),
  public.manage_diary_point_reservation() from public, anon, authenticated;
revoke execute on function public.get_my_points(), public.list_my_point_history(integer,integer),
  public.admin_get_member_points(uuid,text), public.admin_grant_member_points(uuid,integer,text,uuid),
  public.submit_online_diary_feedback(uuid,uuid,uuid,timestamptz,text,text,boolean) from public, anon;
grant execute on function public.get_my_points(), public.list_my_point_history(integer,integer),
  public.admin_get_member_points(uuid,text), public.admin_grant_member_points(uuid,integer,text,uuid),
  public.submit_online_diary_feedback(uuid,uuid,uuid,timestamptz,text,text,boolean) to authenticated;

notify pgrst, 'reload schema';
