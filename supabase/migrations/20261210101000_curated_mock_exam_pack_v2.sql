-- Never replace v1: old clients and saved score identities still depend on it.
alter policy mock_exam_pack_download on storage.objects to authenticated
using (bucket_id = 'mock-exam-packs' and name in ('mock-exams-v1.json', 'mock-exams-v2.json'));

-- Keep the no-argument RPC usable by existing clients. New clients pass the
-- requested immutable version explicitly.
create function public.mock_exam_pack_status(p_version integer)
returns text language sql stable security definer set search_path = '' as $$
  select case when exists (select 1 from storage.objects
    where bucket_id = 'mock-exam-packs' and name = case p_version
      when 1 then 'mock-exams-v1.json' when 2 then 'mock-exams-v2.json' end)
  then 'ready' else 'not_published' end
$$;
revoke execute on function public.mock_exam_pack_status(integer) from public, anon;
grant execute on function public.mock_exam_pack_status(integer) to authenticated;
