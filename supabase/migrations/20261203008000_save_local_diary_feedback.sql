create table public.diary_local_feedback_requests (
  user_id uuid not null references auth.users(id) on delete cascade,
  request_id uuid not null,
  diary_id uuid not null,
  primary key (user_id, request_id)
);

alter table public.diary_local_feedback_requests enable row level security;
revoke all on public.diary_local_feedback_requests from public, anon, authenticated;

create function public.save_local_diary_feedback(
  p_request_id uuid, p_expected_user_id uuid, p_diary_id uuid,
  p_created_at timestamptz, p_content text, p_corrected text, p_reason text,
  p_language_code text, p_is_shared boolean, p_terms text[]
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  member uuid := auth.uid();
  saved_id uuid;
  previous_status text;
  previously_charged boolean := false;
  max_chars integer;
  today date := (now() at time zone 'UTC')::date;
  word_ids bigint[];
begin
  if member is null or member is distinct from p_expected_user_id then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;
  if p_request_id is null then
    raise exception 'A request ID is required' using errcode = '22023';
  end if;

  -- The same request may be retried after a connection dropped during commit.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(member::text || ':' || p_request_id::text, 0)
  );
  select r.diary_id into saved_id
  from public.diary_local_feedback_requests r
  where r.user_id = member and r.request_id = p_request_id;
  if found then
    return saved_id;
  end if;

  max_chars := public.diary_character_limit(member);
  if p_content is null or char_length(btrim(p_content)) < 10
      or char_length(p_content) > max_chars
      or nullif(btrim(p_corrected), '') is null or char_length(p_corrected) > 4000
      or nullif(btrim(p_reason), '') is null or char_length(p_reason) > 4000
      or p_created_at is null or not isfinite(p_created_at)
      or p_language_code is null or p_language_code not in ('ko', 'ja', 'en')
      or coalesce(cardinality(p_terms), 0) > 3
      or exists (select 1 from unnest(p_terms) term where char_length(term) > 100) then
    raise exception 'Invalid local diary feedback' using errcode = '22023';
  end if;

  if p_diary_id is not null then
    select d.feedback_status, d.analysis_retry_allowed
    into previous_status, previously_charged
    from public.diaries d
    where d.id = p_diary_id and d.user_id = member
    for update;
    if not found then
      raise exception 'Diary not found' using errcode = '42501';
    end if;
    if previous_status in ('pending', 'processing') then
      raise exception 'Feedback is already processing' using errcode = '55000';
    end if;
    previously_charged := previous_status is not distinct from 'failed' and previously_charged;
  end if;

  if max_chars = 50 and not previously_charged then
    insert into public.user_stats (user_id) values (member) on conflict (user_id) do nothing;
    update public.user_stats
    set daily_write_count =
        case when (last_write_date at time zone 'UTC')::date = today
             then coalesce(daily_write_count, 0) + 1 else 1 end,
        last_write_date = now()
    where user_id = member
      and ((last_write_date at time zone 'UTC')::date is distinct from today
           or coalesce(daily_write_count, 0) < 2);
    if not found then
      raise exception 'Daily diary limit reached' using errcode = 'P0001';
    end if;
  end if;

  -- The webhook only accepts pending rows. Complete the result in this transaction.
  if p_diary_id is null then
    insert into public.diaries (user_id, created_at, content, language_code, feedback_status, is_shared)
    values (member, p_created_at, p_content, p_language_code, 'processing', coalesce(p_is_shared, false))
    returning id into saved_id;
  else
    update public.diaries
    set content = p_content, language_code = p_language_code,
        feedback_status = 'processing', analysis_retry_allowed = false,
        is_shared = coalesce(p_is_shared, is_shared)
    where id = p_diary_id
    returning id into saved_id;
  end if;

  select coalesce(array_agg(v.id order by v.id), '{}'::bigint[])
  into word_ids from public.vocabulary v where v.word = any(p_terms);
  if not public.complete_diary_analysis(
    saved_id, member, p_content, p_corrected, '', '',
    jsonb_build_array(jsonb_build_object(
      'original', p_content, 'corrected', p_corrected, 'reason', p_reason
    )),
    word_ids, '{}'::bigint[]
  ) then
    raise exception 'Unable to complete local diary feedback';
  end if;

  insert into public.diary_local_feedback_requests (user_id, request_id, diary_id)
  values (member, p_request_id, saved_id);
  return saved_id;
end;
$$;

revoke all on function public.save_local_diary_feedback(uuid,uuid,uuid,timestamptz,text,text,text,text,boolean,text[]) from public, anon;
grant execute on function public.save_local_diary_feedback(uuid,uuid,uuid,timestamptz,text,text,text,text,boolean,text[]) to authenticated;
