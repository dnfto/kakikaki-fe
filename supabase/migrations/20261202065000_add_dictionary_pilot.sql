-- External dictionary rows and packs are released after review.
create table public.dictionary_lookup_entries (
  word text not null,
  reading text not null,
  pos text not null,
  entry jsonb not null,
  primary key (word, reading, pos)
);
alter table public.dictionary_lookup_entries enable row level security;
create policy dictionary_lookup_read on public.dictionary_lookup_entries
for select to authenticated using (true);
revoke all on public.dictionary_lookup_entries from anon, authenticated;
grant select on public.dictionary_lookup_entries to authenticated;
grant select on public.dictionary_lookup_entries to service_role;
