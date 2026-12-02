-- Match historical grants by both their recorded timestamp and benefit duration.
alter table public.subscriptions add column source text;

update public.subscriptions s
set source = 'launch'
from public.users u
join public.early_bird_reward_history h on h.email = u.email
where s.user_id = u.id and s.start_date = h.granted_at
  and s.end_date >= s.start_date + interval '60 days'
  and s.end_date < s.start_date + interval '61 days';

update public.subscriptions s
set source = 'trial'
from public.users u
join public.free_trial_history h on h.email = u.email
where s.user_id = u.id and s.start_date = h.granted_at
  and s.end_date = s.start_date + interval '7 days'
  and s.source is null;

update public.subscriptions
set status = 'inactive', end_date = least(end_date, now()), updated_at = now()
where source = 'launch' and status = 'active';

-- Historical premium roles written by those grants have no independent lifetime entitlement.
update public.users u set role = 'free'
where u.role = 'premium'
  and exists (select 1 from public.subscriptions s
              where s.user_id = u.id and s.source in ('launch', 'trial'))
  and not exists (select 1 from public.subscriptions s
                  where s.user_id = u.id and (s.source is null or s.source = 'paid')
                    and s.status = 'active' and s.start_date <= now() and s.end_date > now());

-- Legacy app versions use this onboarding flag to decide whether to show the launch offer.
alter table public.users alter column onboarding_home_done set default true;
update public.users set onboarding_home_done = true where onboarding_home_done is distinct from true;

alter table public.users enable row level security;
create policy users_read_own_profile on public.users for select to authenticated
using (id = (select auth.uid()));
create policy users_update_own_profile on public.users for update to authenticated
using (id = (select auth.uid())) with check (id = (select auth.uid()));
revoke all on public.users from anon, authenticated;
grant select on public.users to authenticated;
grant update (nickname, device_id, fcm_token, onboarding_home_done,
              onboarding_vocabulary_done, onboarding_study_done, role)
on public.users to authenticated;

alter table public.subscriptions enable row level security;
create policy subscriptions_read_own on public.subscriptions for select to authenticated
using (user_id = (select auth.uid()));
revoke all on public.subscriptions from anon, authenticated;
grant select on public.subscriptions to authenticated;
revoke all on public.free_trial_history, public.early_bird_reward_history from anon, authenticated;

create function public.protect_user_entitlements() returns trigger
language plpgsql set search_path = ''
as $$
begin
  new.onboarding_home_done := true;
  if current_user = 'authenticated' and new.role is distinct from old.role then
    -- Old clients mirror the trial RPC's result by setting premium afterward.
    if new.role = 'premium' and exists (
      select 1 from public.subscriptions s
      where s.user_id = old.id and s.source = 'trial' and s.status = 'active'
        and s.start_date <= now() and s.end_date > now()
    ) then
      new.role := old.role;
    else
      raise exception 'User roles are assigned by the server' using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;

create trigger protect_user_entitlements
before update on public.users for each row execute function public.protect_user_entitlements();

create function public.initialize_member_profile() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.user_stats (user_id, total_diaries_count, daily_write_count)
  values (new.id, 0, 0) on conflict (user_id) do nothing;

  if exists (select 1 from public.early_bird_reward_history where email = new.email)
     or exists (select 1 from public.free_trial_history where email = new.email) then
    update public.users set trial_used = true where id = new.id;
  end if;
  return new;
end;
$$;

drop trigger on_user_created_give_early_bird on public.users;
drop function public.handle_early_bird_signup();
create trigger initialize_member_profile after insert on public.users
for each row execute function public.initialize_member_profile();

create or replace function public.start_free_trial(p_user_id uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  member_email text;
  already_used boolean;
begin
  if auth.uid() is null or auth.uid() is distinct from p_user_id then
    raise exception 'A member can start only their own trial' using errcode = '42501';
  end if;

  select email, trial_used into strict member_email, already_used
  from public.users where id = p_user_id for update;

  if already_used then
    return jsonb_build_object('success', false, 'message', '이미 무료 체험을 사용하셨습니다.');
  end if;

  if exists (select 1 from public.free_trial_history where email = member_email)
     or exists (select 1 from public.early_bird_reward_history where email = member_email) then
    update public.users set trial_used = true where id = p_user_id;
    return jsonb_build_object('success', false, 'message', '이전에 무료 체험 혜택을 받은 이메일입니다.');
  end if;

  if exists (select 1 from public.subscriptions where user_id = p_user_id
             and status = 'active' and start_date <= now() and end_date > now()) then
    return jsonb_build_object('success', false, 'message', '이미 이용 중인 혜택이 있습니다.');
  end if;

  insert into public.subscriptions (user_id, status, start_date, end_date, source)
  values (p_user_id, 'active', now(), now() + interval '7 days', 'trial');
  update public.users set trial_used = true where id = p_user_id;
  if member_email is not null then
    insert into public.free_trial_history (email) values (member_email);
  end if;
  return jsonb_build_object('success', true, 'message', '7일 무료 체험이 시작되었습니다!');
end;
$$;

revoke execute on function public.start_free_trial(uuid) from public, anon;
grant execute on function public.start_free_trial(uuid) to authenticated;
revoke execute on function public.initialize_member_profile() from public, anon, authenticated;
