create function public.search_dictionary(p_query text, p_offset integer)
returns table(entry jsonb)
language sql stable security invoker set search_path = ''
as $$
  select d.entry
  from public.dictionary_lookup_entries d
  cross join (select btrim(coalesce(p_query, '')) as term) q
  where strpos(d.word, q.term) > 0 or strpos(d.reading, q.term) > 0
  order by d.reading, d.word, d.pos
  limit 40 offset greatest(coalesce(p_offset, 0), 0)
$$;

revoke execute on function public.search_dictionary(text, integer) from public, anon;
grant execute on function public.search_dictionary(text, integer) to authenticated;

insert into storage.buckets (id, name, public, file_size_limit)
values ('dictionary-packs', 'dictionary-packs', false, 16777216)
on conflict (id) do nothing;

create table public.dictionary_pack_access (
  user_id uuid not null references public.users(id) on delete cascade,
  pack text not null,
  primary key (user_id, pack)
);

alter table public.dictionary_pack_access enable row level security;
revoke all on public.dictionary_pack_access from public, anon, authenticated;
grant select on public.dictionary_pack_access to authenticated;
grant select, insert, delete on public.dictionary_pack_access to service_role;

create policy dictionary_pack_access_read_own on public.dictionary_pack_access
for select to authenticated using (user_id = (select auth.uid()));

create policy japanese_korean_dictionary_pack_download on storage.objects
for select to authenticated using (
  bucket_id = 'dictionary-packs'
  and name = 'jp-ko-v2.sqlite'
  and exists (
    select 1 from public.dictionary_pack_access a
    where a.user_id = (select auth.uid()) and a.pack = 'jp-ko'
  )
);
