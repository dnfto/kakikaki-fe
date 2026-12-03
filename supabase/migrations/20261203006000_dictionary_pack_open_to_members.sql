create or replace function public.dictionary_pack_status(p_version integer)
returns text
language sql stable security definer set search_path = ''
as $$
  select case when exists (
    select 1 from storage.objects
    where bucket_id = 'dictionary-packs'
      and name = case p_version
        when 2 then 'jp-ko-v2.sqlite'
        when 3 then 'jp-ko-v3.sqlite'
      end
  ) then 'ready' else 'not_published' end
$$;

alter policy japanese_korean_dictionary_pack_download on storage.objects
to authenticated using (
  bucket_id = 'dictionary-packs'
  and name in ('jp-ko-v2.sqlite', 'jp-ko-v3.sqlite')
);
