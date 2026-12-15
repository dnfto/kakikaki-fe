-- One snapshot for all lookup keys. POST keeps extracted words out of URLs.
create function public.diary_library_lookup(p_words text[], p_titles text[])
returns jsonb language sql stable security invoker set search_path = '' as $$
  with words as (
    select id, word from public.vocabulary where word = any(p_words)
  ), patterns as (
    select id, title from public.grammar where title = any(p_titles)
  ), entries as (
    select d.word, d.reading, d.pos, d.entry from public.dictionary_lookup_entries d
    where d.word = any(p_words) and not exists (select from words where words.word = d.word)
  )
  select jsonb_build_object(
    'vocabulary', coalesce((select jsonb_agg(words) from words), '[]'::jsonb),
    'grammar', coalesce((select jsonb_agg(patterns) from patterns), '[]'::jsonb),
    'curated', coalesce((select jsonb_agg(entries) from entries), '[]'::jsonb)
  );
$$;
revoke all on function public.diary_library_lookup(text[],text[]) from public, anon, authenticated;
grant execute on function public.diary_library_lookup(text[],text[]) to service_role;
