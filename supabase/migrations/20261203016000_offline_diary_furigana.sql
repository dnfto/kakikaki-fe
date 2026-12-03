create function public.validated_offline_diary_furigana(p_text text, p_markup text)
returns text
language sql immutable strict set search_path = ''
as $$
  select case
    when char_length(p_markup) <= 16000
      and p_markup collate pg_catalog."C" ~ $pattern$\[([^\]]+)\]\(([^)]+)\)$pattern$
      and regexp_replace(p_markup, $pattern$\[([^\]]+)\]\(([^)]+)\)$pattern$,
        E'\\1', 'g') = p_text
      and not exists (
        select 1
        from regexp_matches(p_markup, $pattern$\[([^\]]+)\]\(([^)]+)\)$pattern$, 'g') as marker(parts)
        where parts[2] collate pg_catalog."C" !~ '^[ぁ-ゖァ-ヺー]+$'
      )
    then p_markup
  end
$$;

revoke execute on function public.validated_offline_diary_furigana(text,text)
from public, anon, authenticated;

-- Keep the original ten-argument RPC. The sharing argument stays required,
-- allowing existing callers to resolve their RPC without ambiguity.
drop function public.save_local_diary_feedback(uuid,uuid,uuid,timestamptz,text,text,text,text,boolean,text[],boolean);

create function public.save_local_diary_feedback(
  p_request_id uuid, p_expected_user_id uuid, p_diary_id uuid,
  p_created_at timestamptz, p_content text, p_corrected text, p_reason text,
  p_language_code text, p_is_shared boolean, p_terms text[], p_share_feedback boolean,
  p_original_furigana text default null, p_corrected_furigana text default null
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  member uuid := auth.uid();
  saved_id uuid;
  original_ruby text;
  corrected_ruby text;
begin
  if member is null or member is distinct from p_expected_user_id then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(member::text || ':' || p_request_id::text, 0)
  );
  select r.diary_id into saved_id from public.diary_local_feedback_requests r
  where r.user_id = member and r.request_id = p_request_id;
  if found then
    return saved_id;
  end if;

  saved_id := public.save_local_diary_feedback(
    p_request_id, p_expected_user_id, p_diary_id, p_created_at,
    p_content, p_corrected, p_reason, p_language_code, p_is_shared, p_terms
  );
  original_ruby := public.validated_offline_diary_furigana(p_content, p_original_furigana);
  corrected_ruby := public.validated_offline_diary_furigana(p_corrected, p_corrected_furigana);
  if p_share_feedback is not null or original_ruby is not null or corrected_ruby is not null then
    update public.diaries
    set share_feedback = coalesce(p_share_feedback, share_feedback),
        content_furigana = coalesce(original_ruby, content_furigana),
        corrected_content_furigana = coalesce(corrected_ruby, corrected_content_furigana)
    where id = saved_id and user_id = member;
  end if;
  return saved_id;
end;
$$;

revoke execute on function public.save_local_diary_feedback(uuid,uuid,uuid,timestamptz,text,text,text,text,boolean,text[],boolean,text,text) from public, anon;
grant execute on function public.save_local_diary_feedback(uuid,uuid,uuid,timestamptz,text,text,text,text,boolean,text[],boolean,text,text) to authenticated;

notify pgrst, 'reload schema';
