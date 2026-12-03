create function public.is_advanced_offline_diary_vocabulary(p_levels public.jlpt_level[])
returns boolean
language sql immutable strict set search_path = ''
as $$
  select p_levels && array['N1', 'N2', 'N3']::public.jlpt_level[]
    and not (p_levels && array['N4', 'N5']::public.jlpt_level[])
$$;

create function public.use_advanced_offline_diary_catalog_word(
  p_candidate public.dictionary_lookup_entries
)
returns bigint
language plpgsql set search_path = ''
as $$
declare
  word_id bigint;
begin
  if (p_candidate.entry->>'jlpt') is null
      or p_candidate.entry->>'jlpt' not in ('N1', 'N2', 'N3') then
    return null;
  end if;

  word_id := public.use_offline_diary_catalog_word(
    p_candidate.word, p_candidate.reading, p_candidate.pos, p_candidate.entry);

  -- A canonical vocabulary row with this spelling may already exist.
  return (
    select v.id from public.vocabulary v
    where v.id = word_id and public.is_advanced_offline_diary_vocabulary(v.level)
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
  candidate public.dictionary_lookup_entries%rowtype;
  word_id bigint;
  word_ids bigint[] := '{}'::bigint[];
begin
  for term in
    select normalize(btrim(t), NFKC) from unnest(p_terms) t
    where nullif(btrim(t), '') is not null
  loop
    select v.id into word_id from public.vocabulary v
    where v.word = term and public.is_advanced_offline_diary_vocabulary(v.level);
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
        word_id := public.use_advanced_offline_diary_catalog_word(candidate);
      end if;
    end if;
    if word_id is not null and not (word_id = any(word_ids)) then
      word_ids := array_append(word_ids, word_id);
    end if;
  end loop;

  -- Device models may return no usable suggestions. Use advanced catalog
  -- spellings from the correction only when the catalog identity is unambiguous.
  if cardinality(word_ids) = 0 then
    for candidate in
      select d.* from public.dictionary_lookup_entries d
      where d.entry->>'jlpt' in ('N1', 'N2', 'N3')
        and char_length(d.word) >= 2 and d.word ~ '[一-龯々〆]'
        and strpos(normalize(p_corrected, NFKC), d.word) > 0
        and nullif(btrim(d.entry #>> '{wiktionary,gloss}'), '') is not null
        and not exists (
          select 1 from public.dictionary_lookup_entries variant
          where variant.word = d.word
            and (variant.reading, variant.pos) <> (d.reading, d.pos)
        )
      order by char_length(d.word) desc, strpos(normalize(p_corrected, NFKC), d.word), d.word collate "C"
    loop
      word_id := public.use_advanced_offline_diary_catalog_word(candidate);
      if word_id is not null and not (word_id = any(word_ids)) then
        word_ids := array_append(word_ids, word_id);
        exit when cardinality(word_ids) = 3;
      end if;
    end loop;
  end if;
  return word_ids;
end;
$$;

revoke execute on function public.is_advanced_offline_diary_vocabulary(public.jlpt_level[]),
  public.use_advanced_offline_diary_catalog_word(public.dictionary_lookup_entries),
  public.resolve_offline_diary_words(text[],text)
from public, anon, authenticated;
