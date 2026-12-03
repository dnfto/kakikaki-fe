create function public.use_offline_diary_catalog_word(
  p_word text, p_reading text, p_pos text, p_entry jsonb
) returns bigint
language plpgsql set search_path = ''
as $$
declare
  word_id bigint;
  gloss text := nullif(btrim(p_entry #>> '{wiktionary,gloss}'), '');
  pair jsonb := p_entry->'tatoeba';
  level_name text := p_entry->>'jlpt';
begin
  select v.id into word_id from public.vocabulary v where v.word = p_word;
  if found or gloss is null then
    return word_id;
  end if;

  insert into public.vocabulary(word, reading, pos, ruby, meanings, examples, level)
  values (
    p_word, p_reading, array[public.dictionary_vocabulary_pos(p_pos)],
    case when p_word ~ '[一-龯々〆]' and p_reading <> ''
      then '[' || p_word || '](' || p_reading || ')' else p_word end,
    jsonb_build_object('ko', gloss, '_sources', jsonb_build_object(
      'jmdict', p_entry->'jmdict', 'wiktionary', p_entry->'wiktionary')),
    case when pair #>> '{ja,text}' is not null and pair #>> '{ko,text}' is not null
      then jsonb_build_array(jsonb_build_object(
        'jp', pair #>> '{ja,text}', 'ko', pair #>> '{ko,text}',
        'source', jsonb_build_object('name', 'Tatoeba') || pair))
      else '[]'::jsonb end,
    array[(case when level_name in ('N1','N2','N3','N4','N5')
      then level_name else 'ETC' end)::public.jlpt_level]
  )
  on conflict (word) do nothing
  returning id into word_id;
  if not found then
    select v.id into word_id from public.vocabulary v where v.word = p_word;
  end if;
  return word_id;
end;
$$;

create function public.resolve_offline_diary_words(p_terms text[], p_corrected text)
returns bigint[]
language plpgsql set search_path = ''
as $$
declare
  term text;
  candidate public.dictionary_lookup_entries%rowtype;
  word_id bigint;
  word_ids bigint[] := '{}'::bigint[];
begin
  for term in
    select normalize(btrim(t), NFKC) from unnest(p_terms) t
    where nullif(btrim(t), '') is not null
  loop
    select v.id into word_id from public.vocabulary v where v.word = term;
    if not found then
      with candidates as (
        select d, case when d.word = term then 0 else 1 end as priority
        from public.dictionary_lookup_entries d
        where nullif(btrim(d.entry #>> '{wiktionary,gloss}'), '') is not null
          and (d.word = term
            or public.dictionary_search_key(d.reading) = public.dictionary_search_key(term)
            or public.dictionary_search_key(d.word) = public.dictionary_search_key(term))
      ), best as (
        select c.d, count(*) over () as alternatives from candidates c
        where c.priority = (select min(priority) from candidates)
      )
      select (b.d).* into candidate from best b where b.alternatives = 1;
      if found then
        word_id := public.use_offline_diary_catalog_word(
          candidate.word, candidate.reading, candidate.pos, candidate.entry);
      end if;
    end if;
    if word_id is not null and not (word_id = any(word_ids)) then
      word_ids := array_append(word_ids, word_id);
    end if;
  end loop;

  -- Some device models return no suggestions. Prefer longer, unambiguous
  -- catalog spellings with a kanji that actually occur in the correction.
  if cardinality(word_ids) = 0 then
    for candidate in
      select d.* from public.dictionary_lookup_entries d
      where char_length(d.word) >= 2 and d.word ~ '[一-龯々〆]'
        and strpos(normalize(p_corrected, NFKC), d.word) > 0
        and nullif(btrim(d.entry #>> '{wiktionary,gloss}'), '') is not null
        and not exists (
          select 1 from public.dictionary_lookup_entries variant
          where variant.word = d.word
            and (variant.reading, variant.pos) <> (d.reading, d.pos)
        )
      order by char_length(d.word) desc, strpos(normalize(p_corrected, NFKC), d.word), d.word collate "C"
      limit 3
    loop
      word_id := public.use_offline_diary_catalog_word(
        candidate.word, candidate.reading, candidate.pos, candidate.entry);
      if word_id is not null and not (word_id = any(word_ids)) then
        word_ids := array_append(word_ids, word_id);
      end if;
    end loop;
  end if;
  return word_ids;
end;
$$;

revoke execute on function public.use_offline_diary_catalog_word(text,text,text,jsonb),
  public.resolve_offline_diary_words(text[],text) from public, anon, authenticated;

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
  max_chars integer;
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
    select d.feedback_status into previous_status
    from public.diaries d
    where d.id = p_diary_id and d.user_id = member
    for update;
    if not found then
      raise exception 'Diary not found' using errcode = '42501';
    end if;
    if previous_status in ('pending', 'processing') then
      raise exception 'Feedback is already processing' using errcode = '55000';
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

  word_ids := public.resolve_offline_diary_words(p_terms, p_corrected);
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
