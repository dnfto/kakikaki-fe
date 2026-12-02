create or replace function public.admin_search_members(p_query text, p_offset integer default 0)
returns table(id uuid, nickname text, email text)
language plpgsql stable security definer set search_path = ''
as $$
declare
  search_term text := lower(btrim(coalesce(p_query, '')));
begin
  perform public.require_member_view_admin();

  return query
    with members as (
      select a.id,
             coalesce(nullif(btrim(u.nickname), ''),
                      nullif(btrim(a.raw_user_meta_data->>'nickname'), ''),
                      nullif(btrim(a.raw_user_meta_data->>'full_name'), ''),
                      nullif(btrim(a.raw_user_meta_data->>'name'), '')) as nickname,
             coalesce(nullif(a.email::text, ''), nullif(u.email::text, '')) as email,
             concat_ws(' ', a.raw_app_meta_data->>'provider',
                       a.raw_app_meta_data->>'providers') as providers
      from auth.users a
      left join public.users u on u.id = a.id
      where a.deleted_at is null and not coalesce(a.is_anonymous, false)
    )
    select m.id, m.nickname, m.email from members m
    where search_term = ''
       or strpos(lower(coalesce(m.nickname, '')), search_term) > 0
       or strpos(lower(coalesce(m.email, '')), search_term) > 0
       or strpos(lower(m.providers), search_term) > 0
       or strpos(m.id::text, search_term) > 0
    order by lower(coalesce(m.nickname, m.email, '')), m.id
    limit 30 offset greatest(coalesce(p_offset, 0), 0);
end;
$$;

create or replace function public.audit_member_read(p_member uuid, p_section text, p_item uuid, p_purpose text)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  admin_id uuid := public.require_member_view_admin();
begin
  if char_length(btrim(coalesce(p_purpose, ''))) not between 1 and 300 then
    raise exception 'An access purpose is required' using errcode = '22023';
  end if;
  if not exists (select 1 from public.users where id = p_member)
    and not exists (select 1 from auth.users a where a.id = p_member
                    and a.deleted_at is null and not coalesce(a.is_anonymous, false)) then
    raise exception 'Member not found' using errcode = 'P0002';
  end if;
  insert into public.admin_member_access_audit(admin_id, member_id, section, item_id, purpose)
  values (admin_id, p_member, p_section, p_item, btrim(p_purpose));
end;
$$;

create or replace function public.admin_list_inquiries(p_offset integer default 0)
returns table(id uuid, member_id uuid, nickname text, category text, status text, recorded_at timestamptz)
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.require_member_view_admin();
  return query
    select i.id, i.user_id,
           coalesce(nullif(btrim(u.nickname), ''),
                    nullif(btrim(a.raw_user_meta_data->>'nickname'), ''),
                    nullif(btrim(a.raw_user_meta_data->>'full_name'), ''),
                    nullif(btrim(a.raw_user_meta_data->>'name'), '')),
           i.category::text,
           case when nullif(btrim(i.admin_reply), '') is not null then 'resolved'
                else i.status::text end,
           i.created_at::timestamptz
    from public.user_inquiries i
    left join public.users u on u.id = i.user_id
    left join auth.users a on a.id = i.user_id
    where u.id is not null or (
      a.id is not null and a.deleted_at is null and not coalesce(a.is_anonymous, false)
    )
    order by i.created_at desc nulls last, i.id
    limit 30 offset greatest(coalesce(p_offset, 0), 0);
end;
$$;

revoke execute on function public.admin_search_members(text, integer),
  public.admin_list_inquiries(integer) from public, anon;
revoke execute on function public.audit_member_read(uuid, text, uuid, text)
  from public, anon, authenticated;
grant execute on function public.admin_search_members(text, integer),
  public.admin_list_inquiries(integer) to authenticated;
