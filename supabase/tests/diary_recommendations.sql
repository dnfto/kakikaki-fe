-- Isolated test database only. Use a fixture schema with the production
-- completion RPC and catalog helpers, without foreign keys to real users.
begin;
insert into public.dictionary_lookup_entries(word,reading,pos,entry)
values ('試験用語','しけんようご','noun','{"jlpt":"N2","wiktionary":{"gloss":"시험 용어"},"english":["test term"]}'),
       ('同形語','どうけいご','noun','{"jlpt":"N2","wiktionary":{"gloss":"모호한 항목"}}'),
       ('同形語','どうけいご','verb','{"jlpt":"N2","wiktionary":{"gloss":"모호한 항목"}}');
do $$
declare
  member uuid := gen_random_uuid();
  diary uuid;
  selected bigint[];
  visible integer;
  body text;
  lang text;
  source text;
  tick timestamptz := clock_timestamp();
begin
  foreach lang in array array['ko','en','ja'] loop
    foreach source in array array['online','offline'] loop
      for n in 0..6 loop
        diary := gen_random_uuid();
        body := case when n=0 then '今日は試験用語と同形語を調べながら勉強した。' else 'きょうもよくねたよ。' end;
        insert into public.diaries(id,user_id,language_code,feedback_status,feedback_source,content)
          values(diary,member,lang,'processing',source,body);
        selected := array(select id from public.grammar where title in
          ('〜たり','〜ながら','〜つもりだ','〜た後で','〜とは違って','〜みたいだ','〜に集中する')
          order by id limit n);
        if not public.complete_diary_analysis(diary,member,body,body,body,body,'[]','{}',selected||selected)
          then raise exception 'Claim failed'; end if;
        select count(distinct ltrim(coalesce(v.word,g.title),'〜')) into visible
          from public.user_recommendations r left join public.vocabulary v on r.word_id=v.id
          left join public.grammar g on r.grammar_id=g.id
          where r.diary_id=diary and r.user_id=member
            and public.diary_suggestion_localized(coalesce(v.meanings,g.meaning),coalesce(v.examples,g.examples),lang);
        if visible <> greatest(n,5) then
          raise exception 'Expected five or all selected items. Locale %, source %, input %, got %',lang,source,n,visible;
        end if;
        if n=0 and lang <> 'ja' and not exists(
          select from public.user_recommendations r join public.vocabulary v on v.id=r.word_id
            where r.diary_id=diary and v.word='試験用語'
        ) then raise exception 'Missing matching compound'; end if;
        if n=0 and not exists(
          select from public.user_recommendations r join public.grammar g on g.id=r.grammar_id
            where r.diary_id=diary and g.title='〜ながら'
        ) then raise exception 'Missing matching grammar'; end if;
        if exists (select from public.user_recommendations r join public.vocabulary v on v.id=r.word_id
          where r.diary_id=diary and v.word='同形語') then raise exception 'Ambiguous import'; end if;
        if public.complete_diary_analysis(diary,member,body,body,body,body,'[]','{}','{}') then
          raise exception 'Completed twice'; end if;
      end loop;
    end loop;
  end loop;
  raise notice '42 synthetic completions in %',clock_timestamp()-tick;
  diary := gen_random_uuid();
  insert into public.diaries(id,user_id,language_code,feedback_status,feedback_source,content)
    values(diary,member,'ko','completed','none','おやすみなさい。');
  update public.diaries set feedback_status='completed' where id=diary;
  if exists(select from public.user_recommendations r where r.diary_id=diary) then
    raise exception 'Non-completion was modified'; end if;
  if public.diary_suggestion_localized('{"en":"private"}','[]','ko')
    or public.diary_suggestion_localized('{"ko":"뜻"}','[{"jp":"例","en":"example"}]','ko') then
    raise exception 'Missing translation was counted'; end if;
  -- Both rows have the same status at read time. An explicitly requested
  -- new review must not get a cached one-note response to a long diary.
  for n in 1..2 loop
    diary := gen_random_uuid();
    body := repeat('きょうもよくねたよ。',60);
    insert into public.diaries(id,user_id,language_code,feedback_status,feedback_source,content,
      corrected_content,content_furigana,corrected_content_furigana,correction_notes)
    values (diary,member,'ko','completed','online',body,body,body,body,
      '[{"original":"きょう","corrected":"きょう","reason":"오늘이라는 뜻이에요."}]'::jsonb
      || case when n=1 then '[]'::jsonb else
        '[{"original":"よく","corrected":"よく","reason":"동사를 꾸미는 부사입니다."}]'::jsonb end);
    update public.diaries set feedback_status='pending',corrected_content=null where id=diary;
    if (select feedback_status from public.diaries where id=diary)
      is distinct from (case when n=1 then 'pending' else 'completed' end) then
      raise exception 'Incorrect cache eligibility'; end if;
  end loop;
  if has_function_privilege('authenticated','public.complete_diary_suggestions()','EXECUTE')
     or has_function_privilege('anon','public.complete_diary_suggestions()','EXECUTE') then
    raise exception 'Exposed trigger'; end if;
end;
$$;
-- Only one slot remains. A matching N2 word must outrank matching N4 grammar.
do $$
declare
  member uuid := gen_random_uuid();
  diary uuid := gen_random_uuid();
  body text := '試験用語を調べながら歩いた。';
  selected bigint[];
  shared jsonb;
  other uuid := gen_random_uuid();
  wid bigint;
begin
  if public.offline_diary_recommendation_rank(array['N5','N2']) is distinct from 5
    or public.offline_diary_recommendation_rank(array['ETC','N2']) is not null
    or public.offline_diary_recommendation_rank('{}') is not null
    or (select array_agg(grade order by public.offline_diary_recommendation_rank(array[grade]))
      from unnest(array['N1','N2','N3','N4','N5']) as g(grade)) <> array['N2','N3','N1','N4','N5']
    then raise exception 'Inconsistent primary grade rank'; end if;
  insert into public.diaries(id,user_id,language_code,feedback_status,feedback_source,content)
    values(diary,member,'ko','processing','online',body);
  selected := array(select id from public.grammar where title in
    ('〜たり','〜つもりだ','〜た後で','〜とは違って'));
  if cardinality(selected) <> 4 or not public.complete_diary_analysis(diary,member,body,body,body,body,'[]','{}',selected)
    then raise exception 'Priority fixture failed'; end if;
  if not exists(select from public.user_recommendations r join public.vocabulary v on v.id=r.word_id
                where r.diary_id=diary and v.word='試験用語')
    then raise exception 'Matching N2 word lost to lower-grade grammar'; end if;

  update public.vocabulary set level=array['N5','N2']::public.jlpt_level[] where word='試験用語' returning id into wid;
  -- The secondary N2 can no longer outrank the N4 grammar.
  insert into public.diaries(id,user_id,language_code,feedback_status,feedback_source,content)
    values(other,member,'ko','processing','offline',body);
  if not public.complete_diary_analysis(other,member,body,body,body,body,'[]','{}',selected)
    or exists(select from public.user_recommendations where diary_id=other and word_id=wid)
    then raise exception 'Secondary grade affected selection'; end if;
  if not exists(select from public.user_recommendations r join public.grammar g on g.id=r.grammar_id
    where r.diary_id=other and g.title='〜ながら')
    then raise exception 'Expected matching N4 grammar'; end if;
  perform set_config('test.viewer',gen_random_uuid()::text,true);
  if public.get_shared_diary_feedback(diary) is not null then raise exception 'Private diary visible'; end if;
  update public.diaries set is_shared=true, share_feedback=true,
    correction_notes='[{"original":"試験","corrected":"試験"},{"original":"調べ","corrected":"調べた"}]' where id=diary;
  shared := public.get_shared_diary_feedback(diary);
  if shared#>>'{recommendations,0,level}' is distinct from 'N4'
     or not (shared->'recommendations' @> '[{"word":"試験用語","level":"N5"}]'::jsonb)
     or jsonb_array_length(shared->'spellingFeedback') <> 1
     or shared#>>'{spellingFeedback,0,original}' is distinct from '調べ'
    then raise exception 'Incorrect shared result'; end if;
  perform set_config('test.viewer',member::text,true);
  if public.get_shared_diary_feedback(diary) is not null then raise exception 'Unexpected owner access'; end if;
  perform set_config('test.viewer','',true);
  if public.get_shared_diary_feedback(diary) is not null then raise exception 'Unexpected anonymous access'; end if;

  begin
    insert into public.user_recommendations(user_id,diary_id,item_type,word_id) values(member,diary,'word',wid);
    raise exception 'Duplicate word accepted';
  exception when unique_violation then null; end;
  begin
    insert into public.user_recommendations(user_id,diary_id,item_type,grammar_id) values(member,diary,'grammar',selected[1]);
    raise exception 'Duplicate grammar accepted';
  exception when unique_violation then null; end;
  begin
    insert into public.user_recommendations(user_id,diary_id,item_type,word_id,grammar_id) values(member,diary,'word',wid,selected[1]);
    raise exception 'Mixed item accepted';
  exception when check_violation then null; end;
  insert into public.user_recommendations(user_id,diary_id,item_type,word_id,is_bookmarked)
    values(member,null,'word',wid,true),(member,null,'word',wid,true);
end;
$$;
rollback;
