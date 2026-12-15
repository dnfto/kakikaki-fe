-- Disposable PostgreSQL test with minimal stubs for Vault and pg_net.
begin;
create schema vault;
create schema net;
create table vault.decrypted_secrets(name text, decrypted_secret text);
insert into vault.decrypted_secrets values ('kakikaki_diary_webhook_url','https://invalid.test'),
 ('kakikaki_diary_webhook_secret','test');
create table net.requests(payload jsonb);
create function net.http_post(url text, headers jsonb, body jsonb, timeout_milliseconds int)
returns void language sql as $$ insert into net.requests values (body); $$;
create table public.diaries(id uuid primary key, user_id uuid, content text, language_code text, feedback_status text);
grant select, update on public.diaries to service_role;
create function public.claim_diary_analysis(uuid, uuid, text) returns text language plpgsql as $$
begin
  update public.diaries set feedback_status='processing'
    where id=$1 and user_id=$2 and content=$3 and feedback_status='pending';
  return case when found then 'claimed' else 'ignored' end;
end;
$$;
\ir ../supabase/migrations/20261215120000_private_diary_inference.sql
\ir ../supabase/migrations/20261215121000_diary_webhook_ids.sql
create table public.diary_online_feedback_requests(user_id uuid, diary_id uuid, request_id uuid);
\ir ../supabase/migrations/20261215130000_diary_timing.sql
insert into public.diary_online_feedback_requests(user_id,diary_id,request_id) values
 ('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000001','00000000-0000-4000-8000-000000000003');
create trigger diary_ai_trigger after insert or update on public.diaries
  for each row execute function public.enqueue_diary_analysis();
insert into public.diaries values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','private diary','ko','pending');
do $$
begin
  if (select count(*) from net.requests)<>1 or exists(select from net.requests where
    payload::text like '%private diary%' or payload->'record' ? 'content') then
    raise exception 'webhook leaked data'; end if;
  if has_function_privilege('anon','public.claim_diary_for_inference(uuid,uuid,text)','execute')
    or has_function_privilege('authenticated','public.fail_claimed_diary(uuid,uuid,text)','execute')
    then raise exception 'permission leak'; end if;
end $$;
set local role service_role;
do $$
declare
  claim jsonb;
  d uuid := '00000000-0000-0000-0000-000000000001';
  u uuid := '00000000-0000-0000-0000-000000000002';
begin
  if public.claim_diary_for_inference(d,d,null) is not null or
     public.claim_diary_for_inference(d,u,'stale') is not null then raise exception 'wrong claim'; end if;
  claim := public.claim_diary_for_inference(d,u,null);
  if claim->>'request_id' is distinct from '00000000-0000-4000-8000-000000000003'
    or (claim->>'dispatch_ms')::int < 0 or not (claim ? 'dispatch_ms')
    or claim - 'request_id' - 'dispatch_ms' is distinct from '{"content":"private diary","language_code":"ko"}'::jsonb
    then raise exception 'claim failed'; end if;
  if public.claim_diary_for_inference(d,u,null) is not null then raise exception 'duplicate claim'; end if;
  if public.fail_claimed_diary(d,u,'stale') then raise exception 'stale failure'; end if;
  if not public.fail_claimed_diary(d,u,'private diary') then raise exception 'failed transition'; end if;
end $$;
rollback;

begin;
create table public.vocabulary(id bigint, word text);
create table public.grammar(id bigint, title text);
create table public.dictionary_lookup_entries(word text, reading text, pos text, entry jsonb);
grant select on public.vocabulary, public.grammar, public.dictionary_lookup_entries to service_role;
insert into public.vocabulary values (1,'雨');
insert into public.grammar values (2,'〜そう');
insert into public.dictionary_lookup_entries values
 ('雨','あめ','noun','{}'), ('家','いえ','noun','{}'), ('家','うち','noun','{}');
\ir ../supabase/migrations/20261215131000_diary_library_lookup.sql
set local role service_role;
do $$
declare
  r jsonb := public.diary_library_lookup(array['雨','家'],array['〜そう']);
begin
  if (r->'vocabulary'->0->>'id') is distinct from '1'
    or (r->'grammar'->0->>'id') is distinct from '2'
    or jsonb_array_length(r->'curated') is distinct from 2
    or r->'curated' @> '[{"word":"雨"}]'
    or public.diary_library_lookup('{}','{}') <> '{"vocabulary":[],"grammar":[],"curated":[]}'::jsonb
    or has_function_privilege('authenticated','public.diary_library_lookup(text[],text[])','execute')
    then raise exception 'lookup mismatch'; end if;
end $$;
rollback;
