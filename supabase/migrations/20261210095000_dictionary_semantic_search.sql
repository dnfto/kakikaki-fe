-- Optional semantic index. Only public dictionary records are embedded.
create schema if not exists extensions;
create extension if not exists vector with schema extensions;

create table public.dictionary_semantic_vectors (
  word text not null, reading text not null, pos text not null,
  model text not null check (model='intfloat/multilingual-e5-large'),
  source_hash text not null,
  embedding extensions.vector(1024) not null,
  primary key(word,reading,pos,model),
  foreign key(word,reading,pos) references public.dictionary_lookup_entries(word,reading,pos) on delete cascade
);
alter table public.dictionary_semantic_vectors enable row level security;
revoke all on public.dictionary_semantic_vectors from public,anon,authenticated;
grant select,insert,update,delete on public.dictionary_semantic_vectors to service_role;
create index dictionary_semantic_hnsw on public.dictionary_semantic_vectors
using hnsw(embedding extensions.vector_cosine_ops);

-- Cost limit applies before the external request; the client cannot bypass
-- it by choosing a different model or manipulating a user ID.
create table public.dictionary_semantic_daily_usage (
  member uuid not null references auth.users(id) on delete cascade,
  day date not null, requests integer not null check(requests between 1 and 40),
  primary key(member,day)
);
alter table public.dictionary_semantic_daily_usage enable row level security;
revoke all on public.dictionary_semantic_daily_usage from public,anon,authenticated;
create function public.claim_dictionary_semantic_request(p_member uuid)
returns boolean language plpgsql security definer set search_path='' as $$
begin
  insert into public.dictionary_semantic_daily_usage(member,day,requests)
    values(p_member,(now() at time zone 'UTC')::date,1)
    on conflict(member,day) do update set requests=public.dictionary_semantic_daily_usage.requests+1
    where public.dictionary_semantic_daily_usage.requests<40;
  return found;
end
$$;
revoke execute on function public.claim_dictionary_semantic_request(uuid) from public,anon,authenticated;
grant execute on function public.claim_dictionary_semantic_request(uuid) to service_role;

create function public.dictionary_semantic_index_ready()
returns boolean language sql stable security invoker set search_path='' as $$
  select (select count(*) from public.dictionary_semantic_vectors where model='intfloat/multilingual-e5-large')
    >= 0.95 * (select count(*) from public.dictionary_lookup_entries)
    and exists(select 1 from public.dictionary_semantic_vectors)
$$;
revoke execute on function public.dictionary_semantic_index_ready() from public,anon,authenticated;
grant execute on function public.dictionary_semantic_index_ready() to service_role;

create function public.match_dictionary_semantic(p_query extensions.vector(1024), p_level text)
returns table(entry jsonb, similarity double precision)
language sql stable security invoker set search_path='' as $$
  select d.entry, 1-(v.embedding operator(extensions.<=>) p_query)
  from public.dictionary_semantic_vectors v join public.dictionary_lookup_entries d using(word,reading,pos)
  where v.model='intfloat/multilingual-e5-large'
    and (p_level='ALL' or coalesce(d.entry->>'jlpt','ETC')=p_level)
  -- Exact scoring within the selected level avoids ANN post-filter recall loss
  -- on this small catalog. The index is available for future ALL searches.
  order by (v.embedding operator(extensions.<=>) p_query)+0 limit 40
$$;
revoke execute on function public.match_dictionary_semantic(extensions.vector,text) from public,anon,authenticated;
grant execute on function public.match_dictionary_semantic(extensions.vector,text) to service_role;
