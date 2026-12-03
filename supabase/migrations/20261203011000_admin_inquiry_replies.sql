create function public.admin_list_inquiries(p_offset integer, p_filter text)
returns table(
  id uuid, member_id uuid, nickname text, category text, status text,
  recorded_at timestamptz, has_reply boolean
)
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.require_member_view_admin();
  if p_filter is null or p_filter not in ('all', 'unanswered', 'answered') then
    raise exception 'Invalid inquiry filter' using errcode = '22023';
  end if;

  return query
    select i.id, i.user_id,
           coalesce(nullif(btrim(u.nickname), ''),
                    nullif(btrim(a.raw_user_meta_data->>'nickname'), ''),
                    nullif(btrim(a.raw_user_meta_data->>'full_name'), ''),
                    nullif(btrim(a.raw_user_meta_data->>'name'), '')),
           i.category::text,
           case when reply.present then 'resolved' else i.status::text end,
           i.created_at::timestamptz,
           reply.present
    from public.user_inquiries i
    left join public.users u on u.id = i.user_id
    left join auth.users a on a.id = i.user_id
    cross join lateral (select nullif(btrim(i.admin_reply), '') is not null as present) reply
    where (u.id is not null or (a.id is not null and a.deleted_at is null
                               and not coalesce(a.is_anonymous, false)))
      and (p_filter = 'all' or (p_filter = 'answered') = reply.present)
    order by reply.present, i.created_at desc nulls last, i.id
    limit 30 offset greatest(coalesce(p_offset, 0), 0);
end;
$$;

create function public.admin_reply_to_inquiry(p_inquiry uuid, p_reply text, p_purpose text)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  member uuid;
  previous_reply text;
  reply text := regexp_replace(coalesce(p_reply, ''), '^[[:space:]]+|[[:space:]]+$', '', 'g');
begin
  perform public.require_member_view_admin();
  if char_length(reply) not between 1 and 2000 then
    raise exception 'Reply must contain between 1 and 2000 characters' using errcode = '22023';
  end if;
  if char_length(btrim(coalesce(p_purpose, ''))) not between 1 and 300 then
    raise exception 'An access purpose is required' using errcode = '22023';
  end if;

  select i.user_id, nullif(btrim(i.admin_reply), '')
  into member, previous_reply
  from public.user_inquiries i
  where i.id = p_inquiry
  for update;
  if not found then
    raise exception 'Inquiry not found' using errcode = 'P0002';
  end if;
  if previous_reply = reply then
    return;
  end if;
  if previous_reply is not null then
    raise exception 'inquiry_already_answered' using errcode = '23505';
  end if;

  perform public.audit_member_read(member, 'inquiry_reply', p_inquiry, p_purpose);
  update public.user_inquiries
  set admin_reply = reply, status = 'resolved', updated_at = now()
  where id = p_inquiry;
end;
$$;

revoke execute on function public.admin_list_inquiries(integer,text),
  public.admin_reply_to_inquiry(uuid,text,text) from public, anon;
grant execute on function public.admin_list_inquiries(integer,text),
  public.admin_reply_to_inquiry(uuid,text,text) to authenticated;
