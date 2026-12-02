-- Owner access through the ordinary app. Cross-account access uses audited RPCs.
alter table public.user_inquiries enable row level security;
create policy inquiries_read_own on public.user_inquiries for select to authenticated
using (user_id = (select auth.uid()));
create policy inquiries_insert_own on public.user_inquiries for insert to authenticated
with check (user_id = (select auth.uid()) and status = 'pending');
revoke all on public.user_inquiries from anon, authenticated;
grant select on public.user_inquiries to authenticated;
grant insert (user_id, category, title, content, device_info, status)
on public.user_inquiries to authenticated;

alter table public.folders enable row level security;
alter table public.study_items enable row level security;
alter table public.user_recommendations enable row level security;
create policy folders_own on public.folders for all to authenticated
using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy study_items_own on public.study_items for all to authenticated
using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy recommendations_own on public.user_recommendations for all to authenticated
using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

create table public.member_notification_permissions (
  user_id uuid primary key references public.users(id) on delete cascade,
  permission text not null check (permission in ('authorized','denied','notDetermined','provisional')),
  synced_at timestamptz not null
);
alter table public.member_notification_permissions enable row level security;
revoke all on public.member_notification_permissions from anon, authenticated;

create function public.report_notification_permission(p_status text) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;
  insert into public.member_notification_permissions(user_id, permission, synced_at)
  values (auth.uid(), p_status, now())
  on conflict (user_id) do update set permission=excluded.permission, synced_at=excluded.synced_at;
end;
$$;

create table public.admin_member_access_audit (
  id uuid primary key default gen_random_uuid(),
  admin_id uuid not null,
  member_id uuid not null,
  section text not null,
  item_id uuid,
  purpose text not null,
  accessed_at timestamptz not null default now()
);
alter table public.admin_member_access_audit enable row level security;
revoke all on public.admin_member_access_audit from anon, authenticated;

create function public.require_member_view_admin() returns uuid
language plpgsql stable security definer set search_path = ''
as $$
declare
  admin_id uuid := auth.uid();
begin
  if admin_id is null or auth.jwt()->>'aal' is distinct from 'aal2'
    or not exists (select 1 from public.users where id=admin_id and role='admin') then
    raise exception 'Administrator MFA is required' using errcode = '42501';
  end if;
  return admin_id;
end;
$$;

create function public.admin_search_members(p_query text, p_offset integer default 0)
returns table(id uuid, nickname text, email text)
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.require_member_view_admin();
  if char_length(btrim(coalesce(p_query, ''))) < 2 then
    return;
  end if;

  return query
    select u.id, u.nickname, u.email from public.users u
    where strpos(lower(coalesce(u.nickname,'')), lower(btrim(p_query))) > 0
       or strpos(lower(coalesce(u.email,'')), lower(btrim(p_query))) > 0
    order by lower(coalesce(u.nickname,u.email,'')), u.id
    limit 30 offset greatest(coalesce(p_offset,0),0);
end;
$$;

create function public.audit_member_read(p_member uuid, p_section text, p_item uuid, p_purpose text)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  admin_id uuid := public.require_member_view_admin();
begin
  if char_length(btrim(coalesce(p_purpose,''))) not between 1 and 300 then
    raise exception 'An access purpose is required' using errcode = '22023';
  end if;
  if not exists(select 1 from public.users where id=p_member) then
    raise exception 'Member not found' using errcode = 'P0002';
  end if;
  insert into public.admin_member_access_audit(admin_id, member_id, section, item_id, purpose)
  values (admin_id, p_member, p_section, p_item, btrim(p_purpose));
end;
$$;

create function public.admin_member_entries(
  p_member uuid, p_section text, p_purpose text, p_offset integer default 0, p_folder uuid default null
)
returns table(id uuid, label text, status text, recorded_at timestamptz)
language plpgsql security definer set search_path = ''
as $$
begin
  perform public.audit_member_read(p_member,p_section,p_folder,p_purpose);
  return query
    select v.id,v.label,v.status,v.recorded_at
    from (
      select d.id, null::text as label, d.feedback_status as status, d.created_at as recorded_at
      from public.diaries d where p_section='diaries' and d.user_id=p_member
      union all
      select i.id,i.category,i.status,i.created_at
      from public.user_inquiries i where p_section='inquiries' and i.user_id=p_member
      union all
      select f.id,f.name,null::text,f.created_at
      from public.folders f where p_section='folders' and f.user_id=p_member
      union all
      select s.id,s.word,s.type,s.created_at
      from public.study_items s
      where p_section='study_items' and s.user_id=p_member and s.folder_id is not distinct from p_folder
    ) v
    order by v.recorded_at desc nulls last, v.id
    limit 30 offset greatest(coalesce(p_offset,0),0);
end;
$$;

create function public.admin_member_detail(
  p_member uuid, p_section text, p_purpose text, p_item uuid default null
)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  detail jsonb;
begin
  perform public.audit_member_read(p_member,p_section,p_item,p_purpose);
  case p_section
    when 'diaries' then
      select jsonb_build_object('content',d.content,'corrected_content',d.corrected_content,
        'feedback',d.correction_notes,'status',d.feedback_status)
      into detail from public.diaries d where d.user_id=p_member and d.id=p_item;
    when 'inquiries' then
      select jsonb_build_object('title',i.title,'category',i.category,'status',i.status,
        'content',i.content,'reply',i.admin_reply)
      into detail from public.user_inquiries i where i.user_id=p_member and i.id=p_item;
    when 'study_items' then
      select jsonb_build_object('word',s.word,'type',s.type,'reading',s.reading,
        'meaning',s.meaning_translated,'state',s.state,'next_review',s.next_review_date)
      into detail from public.study_items s where s.user_id=p_member and s.id=p_item;
    when 'notifications' then
      select jsonb_build_object('permission',n.permission,'synced_at',n.synced_at)
      into detail from public.member_notification_permissions n where n.user_id=p_member and p_item is null;
    else raise exception 'Unknown member section' using errcode = '22023';
  end case;
  return coalesce(detail,'{}'::jsonb);
end;
$$;

revoke execute on function public.report_notification_permission(text), public.require_member_view_admin(),
  public.admin_search_members(text,integer), public.audit_member_read(uuid,text,uuid,text),
  public.admin_member_entries(uuid,text,text,integer,uuid), public.admin_member_detail(uuid,text,text,uuid)
from public, anon, authenticated;

grant execute on function public.report_notification_permission(text),
  public.admin_search_members(text,integer), public.admin_member_entries(uuid,text,text,integer,uuid),
  public.admin_member_detail(uuid,text,text,uuid) to authenticated;
