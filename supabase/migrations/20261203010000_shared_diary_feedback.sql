alter table public.diaries add column share_feedback boolean not null default false;

grant insert (share_feedback), update (share_feedback) on public.diaries to authenticated;

create function public.reset_unshared_diary_feedback() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if not new.is_shared then
    new.share_feedback := false;
  end if;
  return new;
end;
$$;

create trigger reset_unshared_diary_feedback before insert or update on public.diaries
for each row execute function public.reset_unshared_diary_feedback();

create function public.get_shared_diary_feedback(p_diary_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'diaryId', d.id, 'date', d.created_at, 'originalText', d.content,
    'correctedText', case when visibility.feedback then d.corrected_content else '' end,
    'contentFurigana', case when visibility.feedback then coalesce(d.content_furigana, '') else '' end,
    'correctedContentFurigana', case when visibility.feedback then coalesce(d.corrected_content_furigana, '') else '' end,
    'spellingFeedback', coalesce((
      select jsonb_agg(jsonb_build_object(
        'original', coalesce(note->>'original', ''),
        'corrected', coalesce(note->>'corrected', ''),
        'reason', coalesce(note->>'reason', '')
      ) order by position)
      from jsonb_array_elements(
        case when visibility.feedback and jsonb_typeof(d.correction_notes) = 'array'
          then d.correction_notes else '[]'::jsonb end
      ) with ordinality as notes(note, position)
      where jsonb_typeof(note) = 'object'
    ), '[]'::jsonb),
    'recommendations', '[]'::jsonb
  )
  from public.diaries d
  cross join lateral (
    select d.share_feedback and d.feedback_status = 'completed'
      and nullif(btrim(d.corrected_content), '') is not null as feedback
  ) visibility
  where d.id = p_diary_id and d.is_shared
    and d.user_id <> (select auth.uid())
$$;

revoke execute on function public.get_shared_diary_feedback(uuid) from public, anon;
grant execute on function public.get_shared_diary_feedback(uuid) to authenticated;

-- Explicit feedback sharing is available to clients that present the expanded opt-in.
create function public.save_local_diary_feedback(
  p_request_id uuid, p_expected_user_id uuid, p_diary_id uuid,
  p_created_at timestamptz, p_content text, p_corrected text, p_reason text,
  p_language_code text, p_is_shared boolean, p_terms text[], p_share_feedback boolean
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  member uuid := auth.uid();
  saved_id uuid;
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
  if p_share_feedback is not null then
    update public.diaries set share_feedback = p_share_feedback
    where id = saved_id and user_id = member;
  end if;
  return saved_id;
end;
$$;

revoke execute on function public.save_local_diary_feedback(uuid,uuid,uuid,timestamptz,text,text,text,text,boolean,text[],boolean) from public, anon;
grant execute on function public.save_local_diary_feedback(uuid,uuid,uuid,timestamptz,text,text,text,text,boolean,text[],boolean) to authenticated;
