create or replace function public.admin_search_members(p_query text, p_offset integer default 0)
returns table(id uuid, nickname text, email text)
language plpgsql stable security definer set search_path = ''
as $$
declare
  search_term text := lower(btrim(coalesce(p_query, '')));
begin
  perform public.require_member_view_admin();

  return query
    select u.id, u.nickname, u.email from public.users u
    where search_term = ''
       or strpos(lower(coalesce(u.nickname, '')), search_term) > 0
       or strpos(lower(coalesce(u.email, '')), search_term) > 0
    order by lower(coalesce(u.nickname, u.email, '')), u.id
    limit 30 offset greatest(coalesce(p_offset, 0), 0);
end;
$$;
