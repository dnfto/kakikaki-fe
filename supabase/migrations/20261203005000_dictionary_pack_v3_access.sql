create function public.dictionary_pack_status(p_version integer)
returns text
language sql stable security definer set search_path = ''
as $$
  select case
    when not exists (select 1 from storage.objects
                     where bucket_id = 'dictionary-packs'
                       and name = case p_version
                         when 2 then 'jp-ko-v2.sqlite'
                         when 3 then 'jp-ko-v3.sqlite'
                       end)
      then 'not_published'
    when public.can_download_japanese_korean_pack()
      then 'ready'
    when exists (select 1 from public.users u where u.id = (select auth.uid()) and u.role = 'admin')
      then 'admin_verification_required'
    else 'no_access'
  end
$$;

create or replace function public.dictionary_pack_status()
returns text
language sql stable security definer set search_path = ''
as $$
  select public.dictionary_pack_status(2)
$$;

revoke execute on function public.dictionary_pack_status(integer), public.dictionary_pack_status()
from public, anon;
grant execute on function public.dictionary_pack_status(integer), public.dictionary_pack_status()
to authenticated;

alter policy japanese_korean_dictionary_pack_download on storage.objects using (
  bucket_id = 'dictionary-packs'
  and name in ('jp-ko-v2.sqlite', 'jp-ko-v3.sqlite')
  and (select public.can_download_japanese_korean_pack())
);
