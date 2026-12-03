create function public.validated_offline_diary_spelling_feedback(
  p_content text, p_corrected text, p_notes jsonb
) returns jsonb
language sql immutable strict set search_path = ''
as $$
  with submitted as (
    select position, p_notes->position as note
    from generate_series(0, case when jsonb_typeof(p_notes) = 'array'
      then least(jsonb_array_length(p_notes), 10) - 1 else -1 end) as i(position)
  ), fragments as (
    select position, note->>'original' as original, note->>'corrected' as corrected,
      btrim(note->>'reason', E' \t\r\n') as reason
    from submitted
    where jsonb_typeof(note->'original') = 'string'
      and jsonb_typeof(note->'corrected') = 'string'
      and jsonb_typeof(note->'reason') = 'string'
  ), valid as (
    select distinct on (original, corrected) position, original, corrected, reason
    from fragments
    where p_content <> p_corrected
      and char_length(original) <= 1000 and char_length(corrected) <= 1000
      and char_length(reason) between 1 and 1000 and original <> corrected
      and (original = '' or strpos(p_content, original) > 0)
      and (corrected = '' or strpos(p_corrected, corrected) > 0)
    order by original, corrected, position
  )
  select case
    when jsonb_typeof(p_notes) = 'array' and p_content = p_corrected then '[]'::jsonb
    else jsonb_agg(jsonb_build_object(
      'original', original, 'corrected', corrected, 'reason', reason
    ) order by position)
  end
  from (select * from valid order by position limit 5) accepted
$$;

-- This migration may be applied before or after the legacy resolver upgrade.
create or replace function public.offline_diary_recommendation_rank(p_levels text[])
returns integer
language sql immutable strict set search_path = ''
as $$
  select case
    when 'N2' = any(p_levels) then 1
    when 'N3' = any(p_levels) then 2
    when 'N1' = any(p_levels) then 3
    when 'N4' = any(p_levels) then 4
    when 'N5' = any(p_levels) then 5
  end
$$;

create function public.resolve_offline_diary_recommendations(
  p_recommendations jsonb, out word_ids bigint[], out grammar_ids bigint[]
)
language plpgsql set search_path = ''
as $$
declare
  item jsonb;
  word_key text;
  reading_key text;
  pos_key text;
  item_id bigint;
  candidate public.dictionary_lookup_entries%rowtype;
begin
  word_ids := '{}'::bigint[];
  grammar_ids := '{}'::bigint[];
  if jsonb_typeof(p_recommendations) is distinct from 'array' then
    return;
  end if;

  for item in
    select p_recommendations->i
    from generate_series(0, least(jsonb_array_length(p_recommendations), 5) - 1) as entries(i)
  loop
    if jsonb_typeof(item->'word') is distinct from 'string'
        or jsonb_typeof(item->'reading') is distinct from 'string'
        or jsonb_typeof(item->'pos') is distinct from 'string'
        or char_length(item->>'word') not between 1 and 100
        or char_length(item->>'reading') > 100
        or char_length(item->>'pos') > 20 then
      continue;
    end if;

    word_key := ltrim(replace(normalize(btrim(item->>'word'), NFKC), '~', '〜'), '〜');
    if word_key = '' then
      continue;
    end if;

    case item->>'type'
      when 'word' then
        -- The existing vocabulary has one canonical row per spelling.
        reading_key := public.dictionary_search_key(normalize(btrim(item->>'reading'), NFKC));
        select v.id into item_id from public.vocabulary v
        where v.word = word_key and public.offline_diary_recommendation_rank(v.level::text[]) is not null
          and (reading_key = '' or public.dictionary_search_key(v.reading) = reading_key);
        if not found then
          pos_key := lower(btrim(item->>'pos'));
          select d.* into candidate
          from public.dictionary_lookup_entries d
          where d.word = word_key and d.pos = pos_key and reading_key <> ''
            and public.dictionary_search_key(d.reading) = reading_key
            and d.entry->>'jlpt' in ('N1', 'N2', 'N3', 'N4', 'N5')
            and nullif(btrim(d.entry #>> '{wiktionary,gloss}'), '') is not null
          order by (d.reading = reading_key) desc, d.reading collate pg_catalog."C"
          limit 1;
          if found then
            item_id := public.use_offline_diary_catalog_word(
              candidate.word, candidate.reading, candidate.pos, candidate.entry);
            select v.id into item_id from public.vocabulary v
            where v.id = item_id
              and public.offline_diary_recommendation_rank(v.level::text[]) is not null
              and public.dictionary_search_key(v.reading) = reading_key;
          end if;
        end if;
        if item_id is not null and not (item_id = any(word_ids)) then
          word_ids := array_append(word_ids, item_id);
        end if;
      when 'grammar' then
        -- The online recommendation resolver stores these titles with a wave dash.
        select g.id into item_id from public.grammar g
        where g.title = '〜' || word_key
          and public.offline_diary_recommendation_rank(array[g.level::text]) is not null;
        if item_id is not null and not (item_id = any(grammar_ids)) then
          grammar_ids := array_append(grammar_ids, item_id);
        end if;
      else
        continue;
    end case;
  end loop;

  word_ids := array(
    select v.id
    from unnest(word_ids) with ordinality suggestions(id, position)
    join public.vocabulary v on v.id = suggestions.id
    order by public.offline_diary_recommendation_rank(v.level::text[]), suggestions.position
  );
  grammar_ids := array(
    select g.id
    from unnest(grammar_ids) with ordinality suggestions(id, position)
    join public.grammar g on g.id = suggestions.id
    order by public.offline_diary_recommendation_rank(array[g.level::text]), suggestions.position
  );
end;
$$;

create function public.persist_offline_diary_feedback(
  p_request_id uuid, p_expected_user_id uuid, p_diary_id uuid,
  p_created_at timestamptz, p_content text, p_corrected text, p_reason text,
  p_language_code text, p_is_shared boolean, p_terms text[], p_share_feedback boolean,
  p_original_furigana text, p_corrected_furigana text,
  p_spelling_feedback jsonb, p_recommendations jsonb
) returns uuid
language plpgsql set search_path = ''
as $$
declare
  member uuid := auth.uid();
  saved_id uuid;
  previous_status text;
  max_chars integer;
  notes jsonb;
  word_ids bigint[];
  grammar_ids bigint[];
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

  select r.word_ids, r.grammar_ids into word_ids, grammar_ids
  from public.resolve_offline_diary_recommendations(p_recommendations) r;
  if cardinality(word_ids) + cardinality(grammar_ids) = 0 then
    word_ids := public.resolve_offline_diary_words(p_terms, p_corrected);
  end if;
  notes := coalesce(
    public.validated_offline_diary_spelling_feedback(p_content, p_corrected, p_spelling_feedback),
    jsonb_build_array(jsonb_build_object('original', p_content, 'corrected', p_corrected, 'reason', p_reason))
  );
  if not public.complete_diary_analysis(
    saved_id, member, p_content, p_corrected,
    coalesce(public.validated_offline_diary_furigana(p_content, p_original_furigana), ''),
    coalesce(public.validated_offline_diary_furigana(p_corrected, p_corrected_furigana), ''),
    notes, word_ids, grammar_ids
  ) then
    raise exception 'Unable to complete local diary feedback';
  end if;

  insert into public.diary_local_feedback_requests (user_id, request_id, diary_id)
  values (member, p_request_id, saved_id);
  if p_share_feedback is not null then
    update public.diaries set share_feedback = p_share_feedback
    where id = saved_id and user_id = member;
  end if;
  return saved_id;
end;
$$;

revoke execute on function public.validated_offline_diary_spelling_feedback(text,text,jsonb),
  public.offline_diary_recommendation_rank(text[]),
  public.resolve_offline_diary_recommendations(jsonb),
  public.persist_offline_diary_feedback(uuid,uuid,uuid,timestamptz,text,text,text,text,boolean,text[],boolean,text,text,jsonb,jsonb)
from public, anon, authenticated;

create or replace function public.save_local_diary_feedback(
  p_request_id uuid, p_expected_user_id uuid, p_diary_id uuid,
  p_created_at timestamptz, p_content text, p_corrected text, p_reason text,
  p_language_code text, p_is_shared boolean, p_terms text[]
) returns uuid
language sql security definer set search_path = ''
as $$
  select public.persist_offline_diary_feedback(
    p_request_id, p_expected_user_id, p_diary_id, p_created_at,
    p_content, p_corrected, p_reason, p_language_code, p_is_shared, p_terms,
    null, null, null, null, null
  )
$$;

-- Keep the required sharing argument so the ten-argument overload stays distinct.
drop function public.save_local_diary_feedback(uuid,uuid,uuid,timestamptz,text,text,text,text,boolean,text[],boolean,text,text);

create function public.save_local_diary_feedback(
  p_request_id uuid, p_expected_user_id uuid, p_diary_id uuid,
  p_created_at timestamptz, p_content text, p_corrected text, p_reason text,
  p_language_code text, p_is_shared boolean, p_terms text[], p_share_feedback boolean,
  p_original_furigana text default null, p_corrected_furigana text default null,
  p_spelling_feedback jsonb default null, p_recommendations jsonb default null
) returns uuid
language sql security definer set search_path = ''
as $$
  select public.persist_offline_diary_feedback(
    p_request_id, p_expected_user_id, p_diary_id, p_created_at,
    p_content, p_corrected, p_reason, p_language_code, p_is_shared, p_terms,
    p_share_feedback, p_original_furigana, p_corrected_furigana, p_spelling_feedback, p_recommendations
  )
$$;

revoke execute on function public.save_local_diary_feedback(uuid,uuid,uuid,timestamptz,text,text,text,text,boolean,text[],boolean,text,text,jsonb,jsonb)
from public, anon;
grant execute on function public.save_local_diary_feedback(uuid,uuid,uuid,timestamptz,text,text,text,text,boolean,text[],boolean,text,text,jsonb,jsonb)
to authenticated;

notify pgrst, 'reload schema';
