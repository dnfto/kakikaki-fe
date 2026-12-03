alter table public.diaries add column is_shared boolean not null default false;

grant insert (is_shared), update (is_shared) on public.diaries to authenticated;

create index diaries_shared_feed_idx
on public.diaries (created_at desc, id desc)
where is_shared;

-- The underlying diary and profile tables keep their owner-only policies.
create function public.list_shared_diaries(
  p_before_date timestamptz default null,
  p_before_id uuid default null
)
returns table(id uuid, created_at timestamptz, content text, nickname text)
language sql stable security definer set search_path = ''
as $$
  select d.id, d.created_at, d.content::text, nullif(pg_catalog.btrim(u.nickname), '')
  from public.diaries d
  join public.users u on u.id = d.user_id
  cross join (select auth.uid() as id) member
  where member.id is not null and d.user_id <> member.id and d.is_shared
    and ((p_before_date is null and p_before_id is null)
      or (d.created_at, d.id) < (p_before_date, p_before_id))
  order by d.created_at desc, d.id desc
  limit 20
$$;

revoke all on function public.list_shared_diaries(timestamptz, uuid) from public, anon;
grant execute on function public.list_shared_diaries(timestamptz, uuid) to authenticated;
