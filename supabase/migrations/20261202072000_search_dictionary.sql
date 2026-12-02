create function public.search_dictionary(p_query text)
returns table(entry jsonb)
language sql stable security invoker set search_path = ''
as $$
  select d.entry
  from public.dictionary_lookup_entries d
  cross join (select btrim(coalesce(p_query, '')) as term) q
  where strpos(d.word, q.term) > 0 or strpos(d.reading, q.term) > 0
  order by d.reading, d.word, d.pos
  limit 40
$$;

revoke execute on function public.search_dictionary(text) from public, anon;
grant execute on function public.search_dictionary(text) to authenticated;
