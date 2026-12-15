-- Run in the isolated learning catalog fixture, not production.
begin;
alter table public.study_items add column if not exists connection text,
  add column if not exists state integer, add column if not exists next_review_date timestamptz,
  add column if not exists stability double precision, add column if not exists difficulty double precision,
  add column if not exists elapsed_days integer, add column if not exists scheduled_days integer,
  add column if not exists lapses integer, add column if not exists repetitions integer;
create table if not exists public.diaries(id uuid primary key,user_id uuid,is_shared boolean,share_feedback boolean,feedback_status text,corrected_content text);
create or replace function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create or replace function public.has_premium_diary_access(uuid) returns boolean language sql as $$select false$$;
create or replace function public.remove_vocabulary_bookmarks(p_word_ids bigint[],p_grammar_ids bigint[]) returns void language plpgsql security invoker set search_path = '' as $$
begin
update public.user_recommendations set is_bookmarked=false where user_id=auth.uid() and (word_id=any(p_word_ids) or grammar_id=any(p_grammar_ids));
delete from public.study_items s where s.user_id=auth.uid() and ((s.type='word' and exists(select 1 from public.vocabulary v where v.word=s.word and v.id=any(p_word_ids))) or (s.type='grammar' and exists(select 1 from public.grammar g where g.title=s.word and g.id=any(p_grammar_ids))));
end;
$$;
\ir ../supabase/migrations/20261210100000_shared_diary_bookmarks.sql
insert into public.diaries values ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001',true,true,'completed','公開');
insert into public.vocabulary(word,reading,pos,meanings,examples,level) values('fixture-bookmark-word','fixture',array['noun']::public.pos_type[],'{"ko":"뜻"}','[{"jp":"例文","ko":"예문"}]',array['N5']::public.jlpt_level[]);
insert into public.grammar(title,reading,meaning,level,connection,examples) values('fixture-bookmark-grammar','fixture','{"ko":"문법"}','N3','接続','[{"jp":"例文","en":"example"}]');
insert into public.user_recommendations(user_id,diary_id,item_type,word_id,is_bookmarked)
select '20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','word',id,true from public.vocabulary where word='fixture-bookmark-word';
insert into public.user_recommendations(user_id,diary_id,item_type,grammar_id,is_bookmarked)
select '20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','grammar',id,false from public.grammar where title='fixture-bookmark-grammar';
select set_config('request.jwt.claim.sub','30000000-0000-0000-0000-000000000001',true);
do $$
declare d uuid := '10000000-0000-0000-0000-000000000001';
begin
  if not public.set_shared_diary_bookmark(d,'word','fixture-bookmark-word',true) then raise exception 'word save failed'; end if;
  if not public.set_shared_diary_bookmark(d,'grammar','fixture-bookmark-grammar',true) then raise exception 'grammar save failed'; end if;
  perform public.set_shared_diary_bookmark(d,'word','fixture-bookmark-word',true);
  if (select count(*) from public.study_items where user_id=auth.uid())<>2 then raise exception 'study count mismatch'; end if;
  if (select count(*) from public.user_recommendations where user_id=auth.uid() and diary_id is null and is_bookmarked)<>2 then raise exception 'bookmark count mismatch'; end if;
  perform public.set_shared_diary_bookmark(d,'word','fixture-bookmark-word',false);
  if exists (select 1 from public.study_items where user_id=auth.uid() and type='word') then raise exception 'unsave failed'; end if;
  if not exists (select 1 from public.user_recommendations where diary_id=d and item_type='word' and is_bookmarked) then raise exception 'author bookmark modified'; end if;
  perform public.set_shared_diary_bookmark(d,'word','fixture-bookmark-word',true);
  insert into public.study_items(user_id,type,word)
    select auth.uid(),'word','fixture-quota-' || i from generate_series(1,48) i;
  perform public.set_shared_diary_bookmark(d,'word','fixture-bookmark-word',false);
  insert into public.study_items(user_id,type,word) values(auth.uid(),'word','fixture-quota-last');
  begin
    perform public.set_shared_diary_bookmark(d,'word','fixture-bookmark-word',true);
    raise exception 'quota exceeded';
  exception when raise_exception then
    if sqlerrm <> 'dictionary_bookmark_limit' then raise; end if;
  end;
  update public.diaries set share_feedback=false where id=d;
  begin
    perform public.set_shared_diary_bookmark(d,'word','fixture-bookmark-word',true);
    raise exception 'private diary accepted';
  exception when insufficient_privilege then null;
  end;
  if not exists (select 1 from public.user_recommendations where user_id=auth.uid() and diary_id is null and is_bookmarked) then raise exception 'saved item lost'; end if;
end;
$$;
rollback;
