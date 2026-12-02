create function public.diary_character_limit(p_user_id uuid) returns integer
language sql stable security definer set search_path = ''
as $$
  select case when exists (select 1 from public.users
                          where id = p_user_id and role = 'admin')
    or exists (select 1 from public.subscriptions
               where user_id = p_user_id and status = 'active'
                 and source is distinct from 'launch'
                 and start_date <= now() and end_date > now())
    then 1000 else 50 end
$$;

revoke execute on function public.diary_character_limit(uuid) from public, anon, authenticated;
grant execute on function public.diary_character_limit(uuid) to service_role;

create function public.enforce_diary_length() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  is_submission boolean;
  max_chars integer;
begin
  is_submission := tg_op = 'INSERT';
  if tg_op = 'UPDATE' then
    is_submission := new.content is distinct from old.content
      or (new.feedback_status = 'pending' and old.feedback_status is distinct from 'pending')
      or new.user_id is distinct from old.user_id;
  end if;
  if is_submission then
    new.char_count := char_length(new.content);
    max_chars := public.diary_character_limit(new.user_id);
    if new.char_count > max_chars then
      raise exception 'Diary exceeds the % character limit', max_chars using errcode = '23514';
    end if;
  end if;
  return new;
end;
$$;

create trigger enforce_diary_length before insert or update on public.diaries
for each row execute function public.enforce_diary_length();

-- Existing clients can create or requeue an analysis. Only the server writes results.
create function public.protect_diary_feedback() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if current_user = 'authenticated' then
    if new.feedback_status is distinct from 'pending' then
      raise exception 'Only the server can set diary feedback results' using errcode = '42501';
    end if;
    if tg_op = 'UPDATE' and old.feedback_status in ('pending', 'processing') then
      raise exception 'Feedback is already processing' using errcode = '55000';
    end if;
    new.corrected_content := null;
    new.correction_notes := null;
    new.content_furigana := null;
    new.corrected_content_furigana := null;
  end if;
  return new;
end;
$$;

create trigger protect_diary_feedback before insert or update on public.diaries
for each row execute function public.protect_diary_feedback();

alter table public.diaries enable row level security;
create policy diaries_own_entries on public.diaries for all to authenticated
using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
revoke all on public.diaries from anon, authenticated;
grant select, delete on public.diaries to authenticated;
grant insert (user_id, content, char_count, created_at, feedback_status, language_code)
on public.diaries to authenticated;
grant update (content, char_count, feedback_status, language_code, corrected_content,
              correction_notes, content_furigana, corrected_content_furigana)
on public.diaries to authenticated;

alter table public.user_stats enable row level security;
create policy user_stats_read_own on public.user_stats for select to authenticated
using (user_id = (select auth.uid()));
create policy user_stats_update_own on public.user_stats for update to authenticated
using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
revoke all on public.user_stats from anon, authenticated;
grant select on public.user_stats to authenticated;
grant update (total_diaries_count) on public.user_stats to authenticated;
