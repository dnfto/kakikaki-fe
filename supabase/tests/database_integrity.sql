-- Run only via scripts/test_database_integrity.sh in its disposable cluster.
create role anon;
create role authenticated;
create role service_role bypassrls;
create schema auth;
create table auth.users(id uuid primary key, deleted_at timestamptz, is_anonymous boolean);
create function auth.uid() returns uuid language sql stable as
$$ select current_setting('test.viewer',true)::uuid $$;
grant usage on schema auth to authenticated;
create function public.is_active_app_session() returns boolean language sql as $$ select true $$;
create function public.enforce_active_app_session() returns void language plpgsql as $$ begin end $$;
create function public.diary_character_limit(uuid) returns int language sql as $$ select 1000 $$;
create table users(id uuid primary key, role text default 'member');
create table diaries(id uuid primary key default gen_random_uuid(), user_id uuid,
  feedback_status text, content text, created_at timestamptz, language_code text,
  corrected_content text, correction_notes jsonb, content_furigana text,
  corrected_content_furigana text, is_shared boolean, share_feedback boolean);
create table folders(id uuid primary key, user_id uuid);
create table study_items(id serial primary key, user_id uuid, folder_id uuid references folders on delete cascade,
  next_review_date timestamptz);
create table user_recommendations(user_id uuid, diary_id uuid references diaries on delete cascade);
create table vocabulary(id int);
create table grammar(id int);
create table notifications(id int);
create table recommendation_reports(id int);
create table ai_recommendations(id int);
create table free_trial_history(id int);
create table early_bird_reward_history(id int);
create table account_deletion_logs(id int);
grant all on public.folders, public.study_items, public.user_recommendations, public.vocabulary,
  public.grammar, public.notifications, public.recommendation_reports, public.ai_recommendations,
  public.free_trial_history, public.early_bird_reward_history, public.account_deletion_logs
  to anon,authenticated,service_role;
alter table public.users enable row level security;
alter table public.diaries enable row level security;
alter table public.folders enable row level security;
alter table public.user_recommendations enable row level security;
grant usage on sequence study_items_id_seq to authenticated;
create policy "Allow public read access" on vocabulary for select using (true);
alter table study_items enable row level security;
create policy study_items_own on study_items for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
\ir ../migrations/20261203015000_member_points.sql
\ir ../migrations/20261204000000_admin_unlimited_points.sql
\ir ../migrations/20261217043000_client_table_access.sql
\ir ../migrations/20261217044000_owned_references.sql
set test.viewer='00000000-0000-0000-0000-000000000001';
insert into auth.users(id) values (auth.uid());
insert into users(id) values (auth.uid());
insert into vocabulary values (1);
insert into grammar values (1);
insert into folders values (gen_random_uuid(),auth.uid()),(gen_random_uuid(),gen_random_uuid());
insert into diaries(user_id) select user_id from folders;
do $$
declare
  client text;
  relation text;
begin
  foreach client in array array['anon','authenticated'] loop
    foreach relation in array array['notifications','recommendation_reports','ai_recommendations',
      'free_trial_history','early_bird_reward_history','account_deletion_logs',
      'user_point_ledger','diary_online_feedback_requests'] loop
      assert not has_table_privilege(client,relation,'select,insert,update,delete,truncate');
      assert (select relrowsecurity from pg_class where oid=relation::regclass);
    end loop;
    foreach relation in array array['grammar','vocabulary'] loop
      assert has_table_privilege(client,relation,'select');
      assert not has_table_privilege(client,relation,'insert,update,delete,truncate');
    end loop;
    assert not has_table_privilege(client,'study_items','truncate');
  end loop;
  assert has_table_privilege('service_role','notifications','insert');
  begin
    insert into study_items(user_id,folder_id) select auth.uid(),id from folders where user_id<>auth.uid();
    raise exception 'cross-owner folder allowed';
  exception when foreign_key_violation then null; end;
  begin
    insert into user_recommendations select auth.uid(),id from diaries where user_id<>auth.uid();
    raise exception 'cross-owner diary allowed';
  exception when foreign_key_violation then null; end;
end $$;
insert into study_items(user_id,folder_id) select user_id,id from folders;
insert into user_recommendations select user_id,id from diaries;
insert into user_recommendations values (auth.uid(),null);
set role anon;
do $$ begin
  assert (select count(*) from vocabulary)=1 and (select count(*) from grammar)=1;
end $$;
reset role;
set role authenticated;
insert into study_items(user_id) values (auth.uid());
do $$ begin
  assert (select count(*) from study_items)=2;
  begin
    insert into study_items(user_id) values (gen_random_uuid());
    raise exception 'foreign owner accepted';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
delete from folders;
delete from diaries;
do $$ begin
  assert (select count(*) from study_items where folder_id is null)=1;
  assert (select count(*) from study_items)=1;
  assert (select count(*) from user_recommendations)=1;
end $$;

-- Exercise the real service-role grants and diagnostics without a webhook trigger.
create table dictionary_lookup_entries(word text, reading text, pos text, entry jsonb);
alter table dictionary_lookup_entries enable row level security;
grant select on dictionary_lookup_entries to service_role;
\ir ../migrations/20261215090000_free_ai_health.sql
\ir ../migrations/20261215110000_ai_routing.sql
\ir ../migrations/20261215120000_private_diary_inference.sql
\ir ../migrations/20261215130000_diary_timing.sql
\ir ../migrations/20261216133000_diary_recovery.sql
begin;
\ir ../migrations/20261217040200_diary_inference_diagnostics.sql
commit;
\ir diary_recovery.sql
\ir diary_inference_diagnostics.sql
\ir ../checks/integrity.sql
