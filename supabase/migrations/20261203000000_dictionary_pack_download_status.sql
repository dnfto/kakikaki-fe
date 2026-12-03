create function public.can_download_japanese_korean_pack()
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.dictionary_pack_access a
    where a.user_id = (select auth.uid()) and a.pack = 'jp-ko'
  ) or (
    coalesce((select auth.jwt())->>'aal' = 'aal2', false)
    and exists (
      select 1 from public.users u where u.id = (select auth.uid()) and u.role = 'admin'
    )
  )
$$;

create function public.dictionary_pack_status()
returns text
language sql stable security definer set search_path = ''
as $$
  select case
    when not exists (select 1 from storage.objects
                     where bucket_id = 'dictionary-packs' and name = 'jp-ko-v2.sqlite')
      then 'not_published'
    when public.can_download_japanese_korean_pack()
      then 'ready'
    when exists (select 1 from public.users u where u.id = (select auth.uid()) and u.role = 'admin')
      then 'admin_verification_required'
    else 'no_access'
  end
$$;

revoke execute on function public.can_download_japanese_korean_pack(), public.dictionary_pack_status()
from public, anon;
grant execute on function public.can_download_japanese_korean_pack(), public.dictionary_pack_status()
to authenticated;

drop policy japanese_korean_dictionary_pack_download on storage.objects;
create policy japanese_korean_dictionary_pack_download on storage.objects
for select to authenticated using (
  bucket_id = 'dictionary-packs'
  and name = 'jp-ko-v2.sqlite'
  and (select public.can_download_japanese_korean_pack())
);
