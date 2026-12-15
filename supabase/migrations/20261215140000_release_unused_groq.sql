-- A Cloudflare response can arrive while an alternate free slot is being reserved.
-- Release only an unused, pending Groq reservation by its unguessable ticket.
create function public.release_unused_groq(p_id uuid)
returns void language sql security definer set search_path = '' as $$
  delete from public.ai_attempts
  where id = p_id and provider = 'groq' and status is null
    and task in ('diary','grammar','enrichment');
$$;
revoke all on function public.release_unused_groq(uuid) from public, anon, authenticated;
grant execute on function public.release_unused_groq(uuid) to service_role;
