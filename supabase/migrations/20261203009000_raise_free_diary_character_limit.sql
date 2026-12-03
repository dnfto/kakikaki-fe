-- Keep membership checks independent of the diary character limit.
create function public.has_premium_diary_access(p_user_id uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.users
                          where id = p_user_id and role = 'admin')
    or exists (select 1 from public.subscriptions
               where user_id = p_user_id and status = 'active'
                 and source is distinct from 'launch'
                 and start_date <= now() and end_date > now())
$$;

revoke execute on function public.has_premium_diary_access(uuid) from public, anon, authenticated;

create or replace function public.diary_character_limit(p_user_id uuid) returns integer
language sql stable security definer set search_path = ''
as $$
  select case when public.has_premium_diary_access(p_user_id) then 1000 else 100 end
$$;

create or replace function public.claim_diary_analysis(p_diary_id uuid, p_user_id uuid, p_content text)
returns text
language plpgsql security definer set search_path = ''
as $$
declare
  retry_allowed boolean;
  max_chars integer;
  today date := (now() at time zone 'UTC')::date;
begin
  select d.analysis_retry_allowed into retry_allowed
  from public.diaries d
  where d.id = p_diary_id and d.user_id = p_user_id and d.content = p_content
    and d.feedback_status = 'pending'
  for update;

  if not found then
    return 'ignored';
  end if;

  max_chars := public.diary_character_limit(p_user_id);
  if char_length(p_content) > max_chars then
    update public.diaries set feedback_status = 'failed', analysis_retry_allowed = false
    where id = p_diary_id;
    return 'length';
  end if;

  if not public.has_premium_diary_access(p_user_id) and not retry_allowed then
    insert into public.user_stats (user_id) values (p_user_id)
    on conflict (user_id) do nothing;

    update public.user_stats
    set daily_write_count =
        case when (last_write_date at time zone 'UTC')::date = today
             then coalesce(daily_write_count, 0) + 1 else 1 end,
        last_write_date = now()
    where user_id = p_user_id
      and ((last_write_date at time zone 'UTC')::date is distinct from today
           or coalesce(daily_write_count, 0) < 2);
    if not found then
      update public.diaries set feedback_status = 'failed', analysis_retry_allowed = false
      where id = p_diary_id;
      return 'quota';
    end if;
  end if;

  update public.diaries set feedback_status = 'processing', analysis_retry_allowed = true
  where id = p_diary_id;
  return 'claimed';
end;
$$;

create or replace function public.save_local_diary_feedback(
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

  if not public.has_premium_diary_access(member) and not previously_charged then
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

create or replace function public.set_dictionary_bookmark(
  p_word text, p_reading text, p_pos text, p_bookmarked boolean
)
returns boolean
language plpgsql security definer set search_path = ''
as $$
declare
  member uuid := auth.uid();
  catalog_entry jsonb;
  saved_word_id bigint;
  chosen_pos public.pos_type;
  chosen_ruby text;
  dictionary_meaning text;
  dictionary_examples jsonb;
  example_pair jsonb;
  already_saved boolean;
begin
  if member is null then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;
  if p_bookmarked is null then
    raise exception 'Expected a bookmark state' using errcode = '22023';
  end if;

  select d.entry into catalog_entry from public.dictionary_lookup_entries d
  where d.word = p_word and d.reading = p_reading and d.pos = p_pos;
  if not found then
    raise exception 'Dictionary entry not found' using errcode = 'P0002';
  end if;

  -- Serialize the quota check and saves through this endpoint for the member.
  perform pg_advisory_xact_lock(hashtextextended(member::text, 48231));
  already_saved := public.dictionary_saved_choice(member, p_word, p_reading, p_pos);
  if already_saved = p_bookmarked then
    return already_saved;
  end if;

  select v.id into saved_word_id from public.vocabulary v where v.word = p_word;
  if not p_bookmarked then
    perform public.remove_vocabulary_bookmarks(array[saved_word_id], '{}'::bigint[]);
    return false;
  end if;

  if exists (select 1 from public.user_recommendations r
             where r.user_id = member and r.item_type = 'word'
               and r.word_id = saved_word_id and r.is_bookmarked) then
    raise exception 'dictionary_bookmark_variant_conflict' using errcode = 'P0001';
  end if;

  if not exists (select 1 from public.study_items s
                 where s.user_id = member and s.type = 'word' and s.word = p_word)
    and not public.has_premium_diary_access(member)
    and (select count(*) from public.study_items s where s.user_id = member) >= 50 then
    raise exception 'dictionary_bookmark_limit' using errcode = 'P0001';
  end if;

  chosen_pos := public.dictionary_vocabulary_pos(p_pos);
  chosen_ruby := case when p_word ~ '[一-龯々〆]'
                      then '[' || p_word || '](' || p_reading || ')' else p_word end;
  dictionary_meaning := catalog_entry #>> '{wiktionary,gloss}';
  example_pair := catalog_entry->'tatoeba';
  dictionary_examples := case
    when example_pair #>> '{ja,text}' is not null and example_pair #>> '{ko,text}' is not null
    then jsonb_build_array(jsonb_build_object(
      'jp', example_pair #>> '{ja,text}', 'ko', example_pair #>> '{ko,text}',
      'source', jsonb_build_object('name', 'Tatoeba') || example_pair
    ))
    else '[]'::jsonb end;

  if saved_word_id is null then
    insert into public.vocabulary(word, reading, pos, ruby, meanings, examples, level)
    values (p_word, p_reading, array[chosen_pos], chosen_ruby,
      jsonb_build_object('ko', dictionary_meaning, '_sources', jsonb_build_object(
        'jmdict', catalog_entry->'jmdict', 'wiktionary', catalog_entry->'wiktionary'
      )), dictionary_examples, array['ETC'::public.jlpt_level])
    on conflict (word) do nothing
    returning id into saved_word_id;
    if saved_word_id is null then
      select v.id into strict saved_word_id from public.vocabulary v where v.word = p_word;
    end if;
  end if;

  insert into public.study_items(
    user_id, type, word, reading, pos, meaning_translated, example_jp,
    example_translated, jlpt, step, dictionary_entry
  )
  values (member, 'word', p_word, p_reading, chosen_pos, dictionary_meaning,
          example_pair #>> '{ja,text}', example_pair #>> '{ko,text}', 'ETC', 0, catalog_entry)
  on conflict (user_id, type, word) do update
    set reading = excluded.reading, pos = excluded.pos,
        meaning_translated = excluded.meaning_translated, example_jp = excluded.example_jp,
        example_translated = excluded.example_translated,
        dictionary_entry = excluded.dictionary_entry;

  update public.user_recommendations r set is_bookmarked = true
  where r.id = (
    select existing.id from public.user_recommendations existing
    where existing.user_id = member and existing.item_type = 'word'
      and existing.word_id = saved_word_id and existing.diary_id is null
    order by existing.created_at desc, existing.id limit 1
  );
  if not found then
    insert into public.user_recommendations(user_id, diary_id, item_type, word_id, is_bookmarked)
    values (member, null, 'word', saved_word_id, true);
  end if;
  return true;
end;
$$;
