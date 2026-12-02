create function public.my_diary_character_limit() returns integer
language sql stable security definer set search_path = ''
as $$
  select public.diary_character_limit(auth.uid())
$$;

revoke execute on function public.my_diary_character_limit() from public, anon;
grant execute on function public.my_diary_character_limit() to authenticated;
