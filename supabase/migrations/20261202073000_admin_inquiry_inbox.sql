create function public.admin_list_inquiries(p_offset integer default 0)
returns table(id uuid, member_id uuid, nickname text, category text, status text, recorded_at timestamptz)
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.require_member_view_admin();
  return query
    select i.id, i.user_id, u.nickname::text, i.category::text,
           case when nullif(btrim(i.admin_reply), '') is not null then 'resolved'
                else i.status::text end,
           i.created_at
    from public.user_inquiries i
    join public.users u on u.id = i.user_id
    order by i.created_at desc nulls last, i.id
    limit 30 offset greatest(coalesce(p_offset, 0), 0);
end;
$$;

revoke execute on function public.admin_list_inquiries(integer) from public, anon;
grant execute on function public.admin_list_inquiries(integer) to authenticated;
