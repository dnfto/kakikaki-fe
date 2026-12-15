-- Run only in the isolated catalog fixture. All changes are rolled back.
begin;
insert into storage.objects(bucket_id,name)
values ('mock-exam-packs','mock-exams-v1.json')
on conflict do nothing;
create or replace function public.mock_exam_pack_status()
returns text language sql stable security definer set search_path = '' as $$
  select case when exists (select 1 from storage.objects
    where bucket_id='mock-exam-packs' and name='mock-exams-v1.json')
  then 'ready' else 'not_published' end
$$;
alter table storage.objects enable row level security;
drop policy if exists mock_exam_pack_download on storage.objects;
create policy mock_exam_pack_download on storage.objects for select to authenticated
using (bucket_id='mock-exam-packs' and name='mock-exams-v1.json');
\ir ../supabase/migrations/20261210101000_curated_mock_exam_pack_v2.sql
do $$
begin
  if public.mock_exam_pack_status() <> 'ready' or
     public.mock_exam_pack_status(1) <> 'ready' or
     public.mock_exam_pack_status(2) <> 'not_published' or
     public.mock_exam_pack_status(99) <> 'not_published' then
    raise exception 'version status is incorrect before upload';
  end if;
  if has_function_privilege('anon','public.mock_exam_pack_status(integer)','execute') or
     not has_function_privilege('authenticated','public.mock_exam_pack_status(integer)','execute') then
    raise exception 'wrong RPC grants';
  end if;
end;
$$;
insert into storage.objects(bucket_id,name)
values ('mock-exam-packs','mock-exams-v2.json'),('mock-exam-packs','unpublished.json');
do $$
begin
  if public.mock_exam_pack_status() <> 'ready' or
     public.mock_exam_pack_status(2) <> 'ready' then
    raise exception 'version status is incorrect after upload';
  end if;
end;
$$;
grant usage on schema storage to authenticated;
grant select on storage.objects to authenticated;
-- Only the two known files, and only for authenticated users.
set local role authenticated;
do $$
begin
  if (select count(*) from storage.objects where bucket_id='mock-exam-packs' and name in ('mock-exams-v1.json','mock-exams-v2.json')) < 2
    or exists (select 1 from storage.objects where bucket_id='mock-exam-packs' and name='unpublished.json') then
    raise exception 'unexpected storage visibility';
  end if;
end;
$$;
reset role;
rollback;
