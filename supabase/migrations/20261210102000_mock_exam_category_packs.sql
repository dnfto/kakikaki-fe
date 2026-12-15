-- Category downloads are exact subsets of the immutable v2 bank.
-- Retain both old full-pack paths for already-released clients.
alter policy mock_exam_pack_download on storage.objects to authenticated
using (bucket_id = 'mock-exam-packs' and name in (
  'mock-exams-v1.json', 'mock-exams-v2.json',
  'mock-exams-v2-n1.json', 'mock-exams-v2-n2.json',
  'mock-exams-v2-n3.json', 'mock-exams-v2-n4.json',
  'mock-exams-v2-n5.json', 'mock-exams-v2-csat.json'
));

-- Exact whitelist; no arbitrary object path or category aliases.
create function public.mock_exam_category_pack_status(p_version integer, p_category text)
returns text language sql stable security definer set search_path = '' as $$
  select case when exists (select 1 from storage.objects
    where bucket_id = 'mock-exam-packs'
      and p_version = 2
      and name = case p_category
        when 'N1' then 'mock-exams-v2-n1.json'
        when 'N2' then 'mock-exams-v2-n2.json'
        when 'N3' then 'mock-exams-v2-n3.json'
        when 'N4' then 'mock-exams-v2-n4.json'
        when 'N5' then 'mock-exams-v2-n5.json'
        when 'CSAT_JAPANESE' then 'mock-exams-v2-csat.json'
      end)
  then 'ready' else 'not_published' end
$$;
revoke execute on function public.mock_exam_category_pack_status(integer,text) from public, anon;
grant execute on function public.mock_exam_category_pack_status(integer,text) to authenticated;
