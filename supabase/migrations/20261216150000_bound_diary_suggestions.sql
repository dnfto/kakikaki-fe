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
      -- Use C only for the Unicode ranges. Propagating that collation
      -- into the join prevents use of the default-collation primary key.
      with compounds as materialized (
        select distinct m[1] collate "default" as word
        from regexp_matches(corrected collate "C",'[一-鿿々〆ヶ0-9]+','g') m
        where m[1] collate "C" ~ '^[一-鿿々]{2,6}$'
      ), lookup_keys as (
        select word from compounds
        order by char_length(word) desc, strpos(corrected,word), word collate "C" limit 40
      ), hits as materialized (
        -- At most two hits per key. Test ambiguity BEFORE filtering by
        -- grade or translation. Never evaluate glosses across the catalog.
        select c.word, d.item, count(*) over (partition by c.word) as variants
        from lookup_keys c
        cross join lateral (
          select e as item from public.dictionary_lookup_entries e
          where e.word = c.word limit 2
        ) d
        where lang in ('ko','en')
          and not exists(select from public.vocabulary v where v.word=c.word)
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
        select null,null,h.word,h.item,2 from hits h
        where h.variants=1 and (h.item).entry->>'jlpt' in ('N1','N2','N3','N4','N5')
          and nullif(public.dictionary_entry_gloss((h.item).entry),'') is not null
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
