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

create function public.use_graded_offline_diary_catalog_word(
  p_candidate public.dictionary_lookup_entries
)
returns bigint
language plpgsql set search_path = ''
as $$
declare
  word_id bigint;
begin
  if public.offline_diary_recommendation_rank(array[p_candidate.entry->>'jlpt']) is null then
    return null;
  end if;

  word_id := public.use_offline_diary_catalog_word(
    p_candidate.word, p_candidate.reading, p_candidate.pos, p_candidate.entry);

  -- The import may reuse a canonical vocabulary row with the same spelling.
  return (
    select v.id from public.vocabulary v
    where v.id = word_id
      and public.offline_diary_recommendation_rank(v.level::text[]) is not null
      and public.dictionary_search_key(v.reading)
        = public.dictionary_search_key(p_candidate.reading)
  );
end;
$$;

create or replace function public.resolve_offline_diary_words(p_terms text[], p_corrected text)
returns bigint[]
language plpgsql set search_path = ''
as $$
declare
  term text;
  corrected text := normalize(p_corrected, NFKC);
  candidate public.dictionary_lookup_entries%rowtype;
  choice record;
  word_id bigint;
  model_ids bigint[] := '{}'::bigint[];
  word_ids bigint[] := '{}'::bigint[];
begin
  for term in
    select normalize(btrim(t), NFKC) from unnest(p_terms) with ordinality terms(t, position)
    where nullif(btrim(t), '') is not null
    order by position
  loop
    select v.id into word_id from public.vocabulary v
    where v.word = term and public.offline_diary_recommendation_rank(v.level::text[]) is not null;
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
        word_id := public.use_graded_offline_diary_catalog_word(candidate);
      end if;
    end if;
    if word_id is not null and not (word_id = any(model_ids)) then
      model_ids := array_append(model_ids, word_id);
    end if;
  end loop;

  -- Rank supplied words and unambiguous spellings from the correction together.
  -- Ties favor the model's order, followed by the first occurrence in the text.
  for choice in
    with candidates as (
      select v.id, null::public.dictionary_lookup_entries as catalog,
        public.offline_diary_recommendation_rank(v.level::text[]) as rank,
        0 as source_order, model.position, 0 as word_length, v.word
      from unnest(model_ids) with ordinality model(id, position)
      join public.vocabulary v on v.id = model.id
      union all
      select null::bigint, d, coalesce(
          public.offline_diary_recommendation_rank(v.level::text[]),
          public.offline_diary_recommendation_rank(array[d.entry->>'jlpt'])
        ), 1, strpos(corrected, d.word), char_length(d.word), d.word
      from public.dictionary_lookup_entries d
      left join public.vocabulary v on v.word = d.word
      where d.entry->>'jlpt' in ('N1', 'N2', 'N3', 'N4', 'N5')
        and char_length(d.word) >= 2 and d.word ~ '[一-龯々〆]'
        and strpos(corrected, d.word) > 0
        and nullif(btrim(d.entry #>> '{wiktionary,gloss}'), '') is not null
        and (v.id is null or (
          public.offline_diary_recommendation_rank(v.level::text[]) is not null
          and public.dictionary_search_key(v.reading) = public.dictionary_search_key(d.reading)
          and not (v.id = any(model_ids))
        ))
        and not exists (
          select 1 from public.dictionary_lookup_entries variant
          where variant.word = d.word
            and (variant.reading, variant.pos) <> (d.reading, d.pos)
        )
    )
    select id, catalog from candidates
    where rank is not null
    order by rank, source_order, position, word_length desc, word collate pg_catalog."C"
  loop
    word_id := coalesce(choice.id, public.use_graded_offline_diary_catalog_word(choice.catalog));
    if word_id is not null and not (word_id = any(word_ids)) then
      word_ids := array_append(word_ids, word_id);
      exit when cardinality(word_ids) = 3;
    end if;
  end loop;
  return word_ids;
end;
$$;

create function public.fill_my_missing_offline_diary_recommendations(p_diary_id uuid)
returns boolean
language plpgsql security definer set search_path = ''
as $$
declare
  member uuid := auth.uid();
  corrected text;
  inserted integer;
begin
  perform public.enforce_active_app_session();
  if member is null then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;

  select d.corrected_content into corrected
  from public.diaries d
  where d.id = p_diary_id and d.user_id = member
    and d.feedback_status = 'completed' and d.feedback_source = 'offline'
    and nullif(btrim(d.corrected_content), '') is not null
  for update;
  if not found then
    return false;
  end if;

  -- A concurrent view may already have repaired the recommendations.
  if exists (
    select 1 from public.user_recommendations r
    left join public.vocabulary v on v.id = r.word_id
    left join public.grammar g on g.id = r.grammar_id
    where r.diary_id = p_diary_id and r.user_id = member
      and (public.offline_diary_recommendation_rank(v.level::text[]) is not null
        or public.offline_diary_recommendation_rank(array[g.level::text]) is not null)
  ) then
    return true;
  end if;

  insert into public.user_recommendations(user_id, diary_id, item_type, word_id)
  select member, p_diary_id, 'word', suggestion.id
  from unnest(public.resolve_offline_diary_words('{}'::text[], corrected)) suggestion(id)
  where not exists (
    select 1 from public.user_recommendations r
    where r.diary_id = p_diary_id and r.user_id = member and r.word_id = suggestion.id
  );
  get diagnostics inserted = row_count;
  return inserted > 0;
end;
$$;

revoke execute on function public.offline_diary_recommendation_rank(text[]),
  public.use_graded_offline_diary_catalog_word(public.dictionary_lookup_entries),
  public.resolve_offline_diary_words(text[],text)
from public, anon, authenticated;
revoke execute on function public.fill_my_missing_offline_diary_recommendations(uuid)
from public, anon;
grant execute on function public.fill_my_missing_offline_diary_recommendations(uuid)
to authenticated;

notify pgrst, 'reload schema';
