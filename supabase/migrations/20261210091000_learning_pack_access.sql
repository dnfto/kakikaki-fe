-- Wider v4 dictionary and separately downloadable, public-source practice bank.
update storage.buckets set file_size_limit = 67108864 where id = 'dictionary-packs';
alter policy japanese_korean_dictionary_pack_download on storage.objects
  to authenticated using (bucket_id = 'dictionary-packs'
    and name in ('jp-ko-v2.sqlite', 'jp-ko-v3.sqlite', 'jp-ko-v4.sqlite'));

create or replace function public.dictionary_pack_status(p_version integer)
returns text language sql stable security definer set search_path = '' as $$
  select case when exists (select 1 from storage.objects
    where bucket_id = 'dictionary-packs' and name = case p_version
      when 2 then 'jp-ko-v2.sqlite' when 3 then 'jp-ko-v3.sqlite' when 4 then 'jp-ko-v4.sqlite' end)
  then 'ready' else 'not_published' end
$$;

insert into storage.buckets(id,name,public,file_size_limit)
values ('mock-exam-packs','mock-exam-packs',false,33554432)
on conflict (id) do nothing;
create policy mock_exam_pack_download on storage.objects for select to authenticated
using (bucket_id = 'mock-exam-packs' and name = 'mock-exams-v1.json');

create function public.mock_exam_pack_status()
returns text language sql stable security definer set search_path = '' as $$
  select case when exists (select 1 from storage.objects
    where bucket_id='mock-exam-packs' and name='mock-exams-v1.json')
  then 'ready' else 'not_published' end
$$;
revoke execute on function public.mock_exam_pack_status() from public, anon;
grant execute on function public.mock_exam_pack_status() to authenticated;
