alter table public.study_items add column dictionary_entry jsonb;

create function public.dictionary_vocabulary_pos(p_pos text)
returns public.pos_type
language sql immutable set search_path = ''
as $$
  select (case p_pos
    when 'noun' then 'noun'
    when 'name' then 'noun'
    when 'num' then 'noun'
    when 'verb' then 'verb'
    when 'adj' then 'adjective'
    when 'adv' then 'adverb'
    when 'pron' then 'pronoun'
    when 'particle' then 'particle'
    when 'phrase' then 'expression'
    else 'etc'
  end)::public.pos_type
$$;

-- Each native vocabulary and study row has one spelling key. Use the exact
-- catalog identity for a direct save and resolve legacy diary saves only
-- when their reading and part of speech identify a catalog row.
create function public.dictionary_saved_choice(
  p_member uuid, p_word text, p_reading text, p_pos text
)
returns boolean
language sql stable set search_path = ''
as $$
  select exists (
    select 1
    from public.vocabulary v
    join public.user_recommendations r
      on r.user_id = p_member and r.word_id = v.id
      and r.item_type = 'word' and r.is_bookmarked
    left join public.study_items s
      on s.user_id = p_member and s.type = 'word' and s.word = v.word
    cross join lateral (
      select translate(
        normalize(btrim(coalesce(nullif(s.reading, ''), v.reading, '')), NFKC),
        'ァアィイゥウェエォオカガキギクグケゲコゴサザシジスズセゼソゾタダチヂッツヅテデトドナニヌネノハバパヒビピフブプヘベペホボポマミムメモャヤュユョヨラリルレロヮワヰヱヲンヴヵヶ',
        'ぁあぃいぅうぇえぉおかがきぎくぐけげこごさざしじすずせぜそぞただちぢっつづてでとどなにぬねのはばぱひびぴふぶぷへべぺほぼぽまみむめもゃやゅゆょよらりるれろゎわゐゑをんゔゕゖ'
      ) as reading,
      coalesce(s.pos, v.pos[1]) as pos
    ) as saved
    where v.word = p_word and (
      case
        when s.dictionary_entry is not null then
          s.dictionary_entry #>> '{jmdict,reading}' = p_reading
          and s.dictionary_entry #>> '{jmdict,pos}' = p_pos
        when saved.reading = '' then
          not exists (
            select 1 from public.dictionary_lookup_entries d where d.word = p_word
              and (d.reading, d.pos) <> (p_reading, p_pos)
          )
        when saved.reading = p_reading then
          not exists (
            select 1 from public.dictionary_lookup_entries d where d.word = p_word
              and d.reading = p_reading and d.pos <> p_pos
          ) or (
            saved.pos = public.dictionary_vocabulary_pos(p_pos)
            and not exists (
              select 1 from public.dictionary_lookup_entries d where d.word = p_word
                and d.reading = p_reading and d.pos <> p_pos
                and public.dictionary_vocabulary_pos(d.pos) = saved.pos
            )
          )
        else false
      end
    )
  )
$$;

create function public.dictionary_bookmark_states(p_entries jsonb)
returns table(word text, reading text, pos text, is_bookmarked boolean)
language plpgsql stable security definer set search_path = ''
as $$
declare
  member uuid := auth.uid();
begin
  if member is null then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;
  if jsonb_typeof(p_entries) is distinct from 'array' then
    raise exception 'Expected a JSON array of dictionary keys' using errcode = '22023';
  end if;
  if jsonb_array_length(p_entries) > 50 then
    raise exception 'Too many dictionary keys' using errcode = '22023';
  end if;
  return query
    select d.word, d.reading, d.pos,
           public.dictionary_saved_choice(member, d.word, d.reading, d.pos)
    from jsonb_to_recordset(p_entries) k(word text, reading text, pos text)
    join public.dictionary_lookup_entries d
      on d.word = k.word and d.reading = k.reading and d.pos = k.pos;
end;
$$;

create function public.remove_vocabulary_bookmarks(p_word_ids bigint[], p_grammar_ids bigint[])
returns void
language plpgsql security invoker set search_path = ''
as $$
declare
  member uuid := auth.uid();
begin
  if member is null then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(member::text, 48231));

  update public.user_recommendations r set is_bookmarked = false
  where r.user_id = member and r.is_bookmarked and (
    (r.item_type = 'word' and r.word_id = any(p_word_ids)) or
    (r.item_type = 'grammar' and r.grammar_id = any(p_grammar_ids))
  );

  delete from public.study_items s where s.user_id = member and (
    (s.type = 'word' and exists (
      select 1 from public.vocabulary v where v.word = s.word and v.id = any(p_word_ids)
    )) or
    (s.type = 'grammar' and exists (
      select 1 from public.grammar g where g.title = s.word and g.id = any(p_grammar_ids)
    ))
  );
end;
$$;

create function public.set_dictionary_bookmark(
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
    and public.diary_character_limit(member) = 50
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

revoke execute on function public.dictionary_vocabulary_pos(text),
  public.dictionary_saved_choice(uuid, text, text, text)
from public, anon, authenticated;
revoke execute on function public.dictionary_bookmark_states(jsonb),
  public.set_dictionary_bookmark(text, text, text, boolean),
  public.remove_vocabulary_bookmarks(bigint[], bigint[]) from public, anon;
grant execute on function public.dictionary_bookmark_states(jsonb),
  public.set_dictionary_bookmark(text, text, text, boolean),
  public.remove_vocabulary_bookmarks(bigint[], bigint[]) to authenticated;
