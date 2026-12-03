create function public.dictionary_search_key(p_text text)
returns text
language sql immutable strict security invoker set search_path = ''
as $$
  select lower(btrim(translate(p_text,
    'ァアィイゥウェエォオカガキギクグケゲコゴサザシジスズセゼソゾタダチヂッツヅテデトドナニヌネノハバパヒビピフブプヘベペホボポマミムメモャヤュユョヨラリルレロヮワヰヱヲンヴヵヶヽヾ',
    'ぁあぃいぅうぇえぉおかがきぎくぐけげこごさざしじすずせぜそぞただちぢっつづてでとどなにぬねのはばぱひびぴふぶぷへべぺほぼぽまみむめもゃやゅゆょよらりるれろゎわゐゑをんゔゕゖゝゞ')))
$$;

revoke execute on function public.dictionary_search_key(text) from public, anon;
grant execute on function public.dictionary_search_key(text) to authenticated;

create or replace function public.search_dictionary(p_query text, p_offset integer)
returns table(entry jsonb)
language sql stable security invoker set search_path = ''
as $$
  select d.entry
  from public.dictionary_lookup_entries d
  cross join (select public.dictionary_search_key(coalesce(p_query, '')) as term) q
  cross join lateral (
    select public.dictionary_search_key(d.word) as word,
           public.dictionary_search_key(d.reading) as reading,
           public.dictionary_search_key(coalesce(d.entry #>> '{wiktionary,gloss}', '')) as gloss
  ) keys
  where q.term = ''
     or strpos(keys.word, q.term) > 0
     or strpos(keys.reading, q.term) > 0
     or strpos(keys.gloss, q.term) > 0
  order by case
             when q.term = '' or q.term in (keys.word, keys.reading, keys.gloss) then 0
             when 1 in (strpos(keys.word, q.term), strpos(keys.reading, q.term), strpos(keys.gloss, q.term)) then 1
             else 2
           end,
           d.reading collate "C", d.word collate "C", d.pos collate "C"
  limit 40 offset greatest(coalesce(p_offset, 0), 0)
$$;

create or replace function public.search_dictionary(p_query text)
returns table(entry jsonb)
language sql stable security invoker set search_path = ''
as $$
  select * from public.search_dictionary(p_query, 0)
$$;
