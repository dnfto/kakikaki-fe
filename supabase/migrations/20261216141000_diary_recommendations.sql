-- Keep the study library usable even on a fresh install with only the
-- English grammar seed. Never replace an existing definition or bookmark.
insert into public.grammar(title, reading, ruby, level, connection, meaning, examples)
select title, reading, ruby, grade::public.jlpt_level, form,
  jsonb_build_object('ko',ko,'ja',ja,'en',en),
  jsonb_build_array(jsonb_build_object('jp',example,'ko',example_ko,'en',example_en))
from (values
 ('〜ながら','ながら','〜ながら','N4','Vます + ながら',
  '~하면서','二つの動作を同時にする','while doing',
  '音楽を聴きながら夕飯を作った。','음악을 들으면서 저녁을 만들었다.','I made dinner while listening to music.'),
 ('〜つもりだ','つもりだ','〜つもりだ','N4','Vる / Vない + つもりだ',
  '~할 생각이다','これからの予定や意志を表す','intend to',
  '週末は少し早く起きるつもりだ。','주말에는 조금 일찍 일어날 생각이다.','I plan to get up a little earlier this weekend.'),
 ('〜たり','たり','〜たり','N5','Vた + り',
  '~하거나, ~하기도 하고','いくつかの行動を例として挙げる','do things such as',
  '休みの日は本を読んだり、散歩したりする。','쉬는 날에는 책을 읽거나 산책을 한다.','On days off I do things like read and take walks.'),
 ('〜た後で','たあとで','〜た[後](あと)で','N4','Vた + 後で',
  '~한 다음에','あることが終わってから','after doing',
  '仕事が終わった後で友達に会った。','일이 끝난 다음에 친구를 만났다.','I met a friend after work.'),
 ('〜とは違って','とはちがって','〜とは[違](ちが)って','N4','N + とは違って',
  '~와 달리','比べたものとの違いを表す','unlike',
  '昨日とは違って、今日は暖かかった。','어제와 달리 오늘은 따뜻했다.','Unlike yesterday, today was warm.'),
 ('〜みたいだ','みたいだ','〜みたいだ','N3','N / V + みたいだ',
  '~인 것 같다','様子から判断したことを表す','it seems that',
  '夜の間に雨が降ったみたいだ。','밤사이에 비가 온 것 같다.','It looks like it rained overnight.'),
 ('〜に集中する','にしゅうちゅうする','〜に[集中](しゅうちゅう)する','N3','N + に集中する',
  '~에 집중하다','一つのことに注意を向ける','focus on',
  '午前中は勉強に集中できた。','오전에는 공부에 집중할 수 있었다.','I was able to focus on studying this morning.')
) as patterns(title,reading,ruby,grade,form,ko,ja,en,example,example_ko,example_en)
on conflict (title) do nothing;

-- Apply the same translation checks as the Edge resolver, including the
-- old clients that fall back to a different translation for examples.
create or replace function public.diary_suggestion_localized(
  meanings jsonb, examples jsonb, lang text
) returns boolean language sql immutable set search_path = '' as $$
  select coalesce(jsonb_typeof(meanings->lang) = 'string'
    and nullif(btrim(meanings->>lang),'') is not null
    and (lang = 'ja' or not exists (
      select from jsonb_array_elements(case when jsonb_typeof(examples)='array'
        then examples else '[]'::jsonb end) e
      where nullif(btrim(e->>lang),'') is null and
        coalesce(nullif(btrim(e->>'ko'),''),nullif(btrim(e->>'en'),'')) is not null
    )),false)
$$;
revoke all on function public.diary_suggestion_localized(jsonb,jsonb,text) from public,anon,authenticated;

-- Both online and device corrections call complete_diary_analysis. Its
-- transaction already holds the diary lock and has reconciled bookmarks.
-- Read the corrected text only inside Postgres. Never send it to another API.
create or replace function public.complete_diary_suggestions()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  lang text := case when new.language_code in ('ja','en') then new.language_code else 'ko' end;
  corrected text := normalize(new.corrected_content,NFKC);
  used text[];
  original_used text[];
  needed integer;
  candidate record;
  wid bigint;
  patterns constant text[] := array['〜ながら','〜つもりだ','〜たり','〜た後で','〜とは違って',
    '〜みたいだ','〜に集中する','〜てから','〜ために','〜ようになる','〜と思う','〜てくれる',
    '〜というより','〜につれて','〜とはいえ','〜まま'];
begin
  select coalesce(array_agg(distinct ltrim(normalize(coalesce(v.word,g.title),NFKC),'〜～~')), '{}')
    into used
  from public.user_recommendations r
  left join public.vocabulary v on r.item_type='word' and v.id=r.word_id
  left join public.grammar g on r.item_type='grammar' and g.id=r.grammar_id
  where r.user_id=new.user_id and r.diary_id=new.id
    and nullif(btrim(coalesce(v.word,g.title)),'') is not null
    and public.diary_suggestion_localized(coalesce(v.meanings,g.meaning),coalesce(v.examples,g.examples),lang);
  needed := 5 - cardinality(used);
  if needed <= 0 then return new; end if;

  original_used := used;
  -- Prefer actual grammar and vocabulary in the correction. For the large
  -- dictionary use only whole compounds with one reading/part of speech.
  -- An optional import error must not undo the correction or its bookmarks.
  begin
    for candidate in
      with compounds as (
        select distinct m[1] as word from regexp_matches(corrected collate "C",'[一-鿿々〆ヶ0-9]+','g') m
        where m[1] collate "C" ~ '^[一-鿿々]{2,6}$'
      ), matches as (
        select g.id gid, null::bigint vid, ltrim(normalize(g.title,NFKC),'〜～~') term,
          null::public.dictionary_lookup_entries entry, 0 priority
        from public.grammar g
        where g.level::text in ('N1','N2','N3','N4','N5')
          and char_length(ltrim(g.title,'〜～~')) >= 3
          and strpos(corrected,ltrim(normalize(g.title,NFKC),'〜～~')) > 0
          and public.diary_suggestion_localized(g.meaning,g.examples,lang)
        union all
        select null,v.id,v.word,null,1
        from public.vocabulary v
        where char_length(v.word)>=2 and strpos(corrected,v.word)>0
          and public.offline_diary_recommendation_rank(v.level::text[]) is not null
          and public.diary_suggestion_localized(v.meanings,v.examples,lang)
          and (v.word collate "C" !~ '^[一-鿿々]+$' or v.word in (select word from compounds))
        union all
        select null,null,d.word,d,2
        from compounds c join public.dictionary_lookup_entries d on d.word=c.word
        where lang in ('ko','en') and d.entry->>'jlpt' in ('N1','N2','N3','N4','N5')
          and not exists(select from public.vocabulary v where v.word=d.word)
          and not exists(select from public.dictionary_lookup_entries other
            where other.word=d.word and (other.reading,other.pos)<>(d.reading,d.pos))
          and nullif(public.dictionary_entry_gloss(d.entry),'') is not null
      )
      select * from matches where not (term=any(used))
      order by priority, char_length(term) desc, strpos(corrected,term), term collate "C"
    loop
      continue when candidate.term = any(used);
      wid := candidate.vid;
      if candidate.entry is distinct from null then
        wid := public.use_graded_offline_diary_catalog_word(candidate.entry);
        continue when not exists (select from public.vocabulary v where v.id=wid
          and public.diary_suggestion_localized(v.meanings,v.examples,lang));
      end if;
      insert into public.user_recommendations(user_id,diary_id,item_type,word_id,grammar_id)
        values(new.user_id,new.id,case when wid is null then 'grammar' else 'word' end,wid,candidate.gid);
      used := array_append(used,candidate.term);
      needed := needed - 1;
      exit when needed=0;
    end loop;
  exception when others then
    -- PL/pgSQL rolls back inserts in this block but retains local variables.
    -- Recount from the original set below.
    raise warning 'Optional diary dictionary match unavailable';
    used := original_used;
    needed := 5 - cardinality(used);
  end;
  if needed <= 0 then return new; end if;

  -- Very short entries may contain fewer than five teachable terms.
  -- Prefer diary-writing patterns with a localized example, stable per diary.
  insert into public.user_recommendations(user_id,diary_id,item_type,grammar_id)
  select new.user_id,new.id,'grammar',g.id from public.grammar g
  where g.title=any(patterns)
    and not (ltrim(normalize(g.title,NFKC),'〜～~')=any(used))
    and g.level::text in ('N1','N2','N3','N4','N5')
    and public.diary_suggestion_localized(g.meaning,g.examples,lang)
    and nullif(btrim(g.examples#>>'{0,jp}'),'') is not null
    and (lang='ja' or nullif(btrim(g.examples->0->>lang),'') is not null)
  order by md5(new.id::text || g.title) limit needed;
  return new;
end;
$$;
revoke all on function public.complete_diary_suggestions() from public,anon,authenticated;

-- No historical updates, reads, sharing changes or save-without-feedback events.
create or replace trigger complete_diary_suggestions
after update of feedback_status on public.diaries for each row
when (old.feedback_status='processing' and new.feedback_status='completed'
      and nullif(btrim(new.corrected_content),'') is not null)
execute function public.complete_diary_suggestions();

-- Only a new, explicit submission may replace a thin unchanged long review.
-- Reading an existing entry neither changes its result nor requests inference.
create or replace trigger recover_identical_diary_feedback
before update of feedback_status on public.diaries for each row
when (old.feedback_status='completed' and new.feedback_status='pending'
  and (char_length(old.content)<=500 or old.content is distinct from old.corrected_content
    or case when jsonb_typeof(old.correction_notes)='array'
      then jsonb_array_length(old.correction_notes)>=2 else false end))
execute function public.recover_identical_diary_feedback();
