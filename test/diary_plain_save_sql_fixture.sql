-- Run on an isolated PostgreSQL database only, never against production.
create role authenticated;
create role anon;
create schema auth;
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('test.member', true), '')::uuid
$$;
create function public.enforce_active_app_session() returns void language sql as $$select$$;
create function public.diary_character_limit(uuid) returns int language sql as $$select 100$$;
create table public.users(id uuid primary key, nickname text);
create table public.diaries(
  id uuid primary key default gen_random_uuid(), user_id uuid references public.users,
  created_at timestamptz, content text, language_code text, feedback_status text,
  feedback_source text check(feedback_source in ('online','offline')),
  is_shared boolean default false, share_feedback boolean default false,
  corrected_content text, correction_notes jsonb, content_furigana text,
  corrected_content_furigana text, analysis_retry_allowed boolean default false
);
create table public.user_recommendations(
  id bigint generated always as identity primary key, user_id uuid, diary_id uuid,
  is_bookmarked boolean, item_type text, word_id bigint, grammar_id bigint,
  created_at timestamptz default now()
);
create table public.vocabulary(id bigint primary key, word text, reading text, ruby text,
  pos text[], level text[], meanings jsonb, examples jsonb);
create table public.grammar(id bigint primary key, title text, reading text, ruby text,
  level text, meaning jsonb, connection text, examples jsonb);
create table public.ai_requests(diary_id uuid);
create function public.test_enqueue() returns trigger language plpgsql as $$
begin
  if new.feedback_status = 'pending' then insert into public.ai_requests values(new.id); end if;
  return new;
end $$;
create trigger test_enqueue after insert or update on public.diaries
for each row execute function public.test_enqueue();
\ir ../supabase/migrations/20261210103000_save_diary_without_feedback.sql

do $$
declare
  owner_id uuid := gen_random_uuid();
  reader_id uuid := gen_random_uuid();
  request_id uuid := gen_random_uuid();
  saved uuid;
  retry uuid;
  day timestamptz := '2026-12-10 00:00:00+00';
  shared jsonb;
begin
  insert into public.users values(owner_id,'Owner'),(reader_id,'Reader');
  perform set_config('test.member',owner_id::text,true);
  saved := public.save_diary_without_feedback(request_id,owner_id,null,day,'日記','ko',true);
  retry := public.save_diary_without_feedback(request_id,owner_id,null,day,'日記','ko',true);
  assert saved = retry;
  assert (select count(*) from public.diaries) = 1;
  assert (select feedback_source='none' and feedback_status='completed'
    and corrected_content is null from public.diaries where id=saved);
  perform set_config('test.member',reader_id::text,true);
  shared := public.get_shared_diary_feedback(saved);
  assert shared->>'originalText' = '日記' and (shared->>'feedbackSkipped')::boolean;
  assert (select count(*) from public.list_shared_diaries()) = 1;
  begin
    perform public.save_diary_without_feedback(gen_random_uuid(),reader_id,saved,day,'他人','ko',false);
    raise exception 'Non-owner edit permitted';
  exception when insufficient_privilege then null; end;
  perform set_config('test.member',owner_id::text,true);
  update public.diaries set feedback_source='online', corrected_content='日記です。',
    correction_notes='[]', content_furigana='日記', share_feedback=true where id=saved;
  insert into public.user_recommendations(user_id,diary_id,is_bookmarked)
    values(owner_id,saved,true),(owner_id,saved,false);
  perform public.save_diary_without_feedback(gen_random_uuid(),owner_id,saved,day,'日記','ko',null);
  assert (select corrected_content='日記です。' from public.diaries where id=saved);
  assert (select count(*) from public.user_recommendations where diary_id=saved)=2;
  perform public.save_diary_without_feedback(gen_random_uuid(),owner_id,saved,day,'新しい日記','ko',false);
  assert (select feedback_source='none' and corrected_content is null
    and correction_notes is null and content_furigana is null and not is_shared
    from public.diaries where id=saved);
  assert (select count(*) from public.user_recommendations where diary_id is null and is_bookmarked)=1;
  assert (select count(*) from public.user_recommendations)=1;
  assert (select count(*) from public.ai_requests)=0;
  perform set_config('test.member',reader_id::text,true);
  assert public.get_shared_diary_feedback(saved) is null;
  assert (select count(*) from public.list_shared_diaries())=0;
end $$;
