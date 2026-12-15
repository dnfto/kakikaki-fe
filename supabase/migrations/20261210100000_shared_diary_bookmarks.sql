-- Save shared expressions independently of the author's diary lifecycle.
create function public.set_shared_diary_bookmark(
  p_diary_id uuid, p_type text, p_word text, p_bookmarked boolean
) returns boolean
language plpgsql security definer set search_path = ''
as $$
declare
  member uuid := auth.uid();
  word_row public.vocabulary%rowtype;
  grammar_row public.grammar%rowtype;
  chosen_id bigint;
  already_saved boolean;
begin
  if member is null then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;
  if p_type is null or p_type not in ('word','grammar') or p_bookmarked is null then
    raise exception 'Invalid bookmark' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(member::text, 48231));
  if p_type = 'word' then
    select v.* into word_row from public.vocabulary v where v.word = p_word;
    chosen_id := word_row.id;
  else
    select g.* into grammar_row from public.grammar g where g.title = p_word;
    chosen_id := grammar_row.id;
  end if;

  if chosen_id is null or not exists (
    select 1 from public.diaries d
    join public.user_recommendations r on r.diary_id = d.id and r.user_id = d.user_id
    where d.id = p_diary_id and d.user_id <> member
      and d.is_shared and d.share_feedback and d.feedback_status = 'completed'
      and nullif(btrim(d.corrected_content),'') is not null
      and r.item_type::text = p_type
      and ((p_type = 'word' and r.word_id = chosen_id)
        or (p_type = 'grammar' and r.grammar_id = chosen_id))
  ) then
    raise exception 'Shared recommendation unavailable' using errcode = '42501';
  end if;

  select exists (
    select 1 from public.user_recommendations r
    where r.user_id = member and r.item_type::text = p_type and r.is_bookmarked
      and ((p_type = 'word' and r.word_id = chosen_id)
        or (p_type = 'grammar' and r.grammar_id = chosen_id))
  ) into already_saved;
  if already_saved = p_bookmarked then return already_saved; end if;

  if not p_bookmarked then
    perform public.remove_vocabulary_bookmarks(
      case when p_type = 'word' then array[chosen_id] else '{}'::bigint[] end,
      case when p_type = 'grammar' then array[chosen_id] else '{}'::bigint[] end);
    return false;
  end if;

  if not exists (select 1 from public.study_items s
    where s.user_id = member and s.type::text = p_type and s.word = p_word)
    and not public.has_premium_diary_access(member)
    and (select count(*) from public.study_items s where s.user_id = member) >= 50 then
    raise exception 'dictionary_bookmark_limit' using errcode = 'P0001';
  end if;

  if p_type = 'word' then
    insert into public.study_items(user_id,type,word,reading,pos,meaning_translated,
      example_jp,example_translated,jlpt,step,state,next_review_date,stability,difficulty,elapsed_days,scheduled_days,lapses,repetitions)
    values(member,'word',word_row.word,word_row.reading,word_row.pos[1],
      coalesce(nullif(word_row.meanings->>'ko',''),word_row.meanings->>'en',word_row.meanings->>'ja',word_row.meanings->>0, ''),
      word_row.examples #>> '{0,jp}',coalesce(nullif(word_row.examples #>> '{0,ko}',''),word_row.examples #>> '{0,en}'),
      coalesce(word_row.level[1],'ETC'),0,1,now(),0,0,0,0,0,0)
    on conflict(user_id,type,word) do nothing;
    update public.user_recommendations r set is_bookmarked = true
      where r.id = (select id from public.user_recommendations
        where user_id = member and diary_id is null and item_type = 'word' and word_id = chosen_id
        order by created_at desc, id limit 1);
    if not found then
      insert into public.user_recommendations(user_id,diary_id,item_type,word_id,is_bookmarked)
      values(member,null,'word',chosen_id,true);
    end if;
  else
    insert into public.study_items(user_id,type,word,reading,meaning_translated,
      example_jp,example_translated,jlpt,step,connection,state,next_review_date,stability,difficulty,elapsed_days,scheduled_days,lapses,repetitions)
    values(member,'grammar',grammar_row.title,grammar_row.reading,
      coalesce(nullif(grammar_row.meaning->>'ko',''),grammar_row.meaning->>'en',grammar_row.meaning->>'ja',grammar_row.meaning #>> '{}',''),
      grammar_row.examples #>> '{0,jp}',coalesce(nullif(grammar_row.examples #>> '{0,ko}',''),grammar_row.examples #>> '{0,en}'),
      coalesce(grammar_row.level,'ETC'),0,grammar_row.connection,1,now(),0,0,0,0,0,0)
    on conflict(user_id,type,word) do nothing;
    update public.user_recommendations r set is_bookmarked = true
      where r.id = (select id from public.user_recommendations
        where user_id = member and diary_id is null and item_type = 'grammar' and grammar_id = chosen_id
        order by created_at desc, id limit 1);
    if not found then
      insert into public.user_recommendations(user_id,diary_id,item_type,grammar_id,is_bookmarked)
      values(member,null,'grammar',chosen_id,true);
    end if;
  end if;
  return true;
end;
$$;
revoke execute on function public.set_shared_diary_bookmark(uuid,text,text,boolean) from public, anon;
grant execute on function public.set_shared_diary_bookmark(uuid,text,text,boolean) to authenticated;
