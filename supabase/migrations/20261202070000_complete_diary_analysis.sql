create function public.complete_diary_analysis(
  p_diary_id uuid, p_user_id uuid, p_content text,
  p_corrected text, p_original_furigana text, p_corrected_furigana text,
  p_notes jsonb, p_word_ids bigint[], p_grammar_ids bigint[]
) returns boolean
language plpgsql security definer set search_path = ''
as $$
begin
  perform 1 from public.diaries
  where id = p_diary_id and user_id = p_user_id and content = p_content
    and feedback_status = 'processing' for update;
  if not found then
    return false;
  end if;

  update public.user_recommendations
  set diary_id = null
  where diary_id = p_diary_id and user_id = p_user_id and is_bookmarked
    and not (coalesce(word_id = any(p_word_ids),false)
             or coalesce(grammar_id = any(p_grammar_ids),false));

  delete from public.user_recommendations
  where diary_id = p_diary_id and user_id = p_user_id and not coalesce(is_bookmarked,false)
    and not (coalesce(word_id = any(p_word_ids),false)
             or coalesce(grammar_id = any(p_grammar_ids),false));

  insert into public.user_recommendations(user_id, diary_id, item_type, word_id, grammar_id)
  select p_user_id, p_diary_id, item_type, word_id, grammar_id
  from (
    select distinct 'word' as item_type, id as word_id, null::bigint as grammar_id
    from unnest(p_word_ids) as id
    union all
    select distinct 'grammar', null::bigint, id from unnest(p_grammar_ids) as id
  ) incoming
  where not exists (
    select 1 from public.user_recommendations r
    where r.user_id = p_user_id and r.diary_id = p_diary_id
      and r.item_type = incoming.item_type
      and r.word_id is not distinct from incoming.word_id
      and r.grammar_id is not distinct from incoming.grammar_id
  );

  update public.diaries
  set corrected_content = p_corrected, content_furigana = p_original_furigana,
      corrected_content_furigana = p_corrected_furigana, correction_notes = p_notes,
      feedback_status = 'completed'
  where id = p_diary_id;
  return true;
end;
$$;

revoke execute on function public.complete_diary_analysis(uuid,uuid,text,text,text,text,jsonb,bigint[],bigint[])
from public, anon, authenticated;
grant execute on function public.complete_diary_analysis(uuid,uuid,text,text,text,text,jsonb,bigint[],bigint[])
to service_role;
