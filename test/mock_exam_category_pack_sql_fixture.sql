-- Run after learning_catalog_sql_fixture.sql in a fresh isolated PostgreSQL
-- database. Never execute against app/production data. All changes roll back.
begin;
\ir ../supabase/migrations/20261210091000_learning_pack_access.sql
\ir ../supabase/migrations/20261210101000_curated_mock_exam_pack_v2.sql
\ir ../supabase/migrations/20261210102000_mock_exam_category_packs.sql

insert into storage.objects(bucket_id, name)
values
  ('mock-exam-packs', 'mock-exams-v1.json'),
  ('mock-exam-packs', 'mock-exams-v2.json'),
  ('mock-exam-packs', 'mock-exams-v2-n1.json'),
  ('mock-exam-packs', 'mock-exams-v2-n2.json'),
  ('mock-exam-packs', 'mock-exams-v2-n3.json'),
  ('mock-exam-packs', 'mock-exams-v2-n4.json'),
  ('mock-exam-packs', 'mock-exams-v2-csat.json'),
  ('mock-exam-packs', 'mock-exams-v2-etc.json'),
  ('mock-exam-packs', 'draft/mock-exams-v2-n5.json'),
  ('mock-exam-packs', 'mock-exams-v3-n1.json'),
  ('other-bucket', 'mock-exams-v2-n5.json');

do $$
begin
  if public.mock_exam_pack_status() <> 'ready' or
     public.mock_exam_pack_status(1) <> 'ready' or
     public.mock_exam_pack_status(2) <> 'ready' then
    raise exception 'legacy full download status changed';
  end if;
  if public.mock_exam_category_pack_status(2,'N5') <> 'not_published' then
    raise exception 'wrong bucket or draft file erroneously counted as published';
  end if;
  if public.mock_exam_category_pack_status(2,'N1') <> 'ready' or
     public.mock_exam_category_pack_status(2,'N2') <> 'ready' or
     public.mock_exam_category_pack_status(2,'N3') <> 'ready' or
     public.mock_exam_category_pack_status(2,'N4') <> 'ready' or
     public.mock_exam_category_pack_status(2,'CSAT_JAPANESE') <> 'ready' then
    raise exception 'published category unavailable';
  end if;
  if public.mock_exam_category_pack_status(1,'N1') <> 'not_published' or
     public.mock_exam_category_pack_status(3,'N1') <> 'not_published' or
     public.mock_exam_category_pack_status(null,'N1') <> 'not_published' or
     public.mock_exam_category_pack_status(2,null) <> 'not_published' or
     public.mock_exam_category_pack_status(2,'CSAT') <> 'not_published' or
     public.mock_exam_category_pack_status(2,'ETC') <> 'not_published' or
     public.mock_exam_category_pack_status(2,'n1') <> 'not_published' or
     public.mock_exam_category_pack_status(2,'draft/mock-exams-v2-n5.json') <> 'not_published' then
    raise exception 'unknown versions/categories not rejected';
  end if;
  if has_function_privilege('anon','public.mock_exam_category_pack_status(integer,text)','execute') or
     not has_function_privilege('authenticated','public.mock_exam_category_pack_status(integer,text)','execute') then
    raise exception 'wrong RPC grants';
  end if;
end;
$$;

insert into storage.objects(bucket_id,name) values ('mock-exam-packs','mock-exams-v2-n5.json');
do $$
begin
  if public.mock_exam_category_pack_status(2,'N5') <> 'ready' then
    raise exception 'newly published category not ready';
  end if;
end;
$$;

grant usage on schema storage to authenticated, anon;
grant select on storage.objects to authenticated, anon;
set local role authenticated;
do $$
begin
  if (select count(*) from storage.objects where bucket_id='mock-exam-packs') <> 8 or
     exists(select 1 from storage.objects where bucket_id='other-bucket') then
    raise exception 'authenticated storage visibility escaped whitelist';
  end if;
  if public.mock_exam_category_pack_status(2,'CSAT_JAPANESE') <> 'ready' then
    raise exception 'authenticated role unable to read status';
  end if;
end;
$$;
reset role;
set local role anon;
do $$
begin
  if exists(select 1 from storage.objects where bucket_id='mock-exam-packs') then
    raise exception 'anonymous object visibility';
  end if;
end;
$$;
reset role;
rollback;
