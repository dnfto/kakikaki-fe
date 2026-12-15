-- Run only on a disposable database after the two AI migrations.
begin;
do $$
begin
  if has_table_privilege('authenticated','public.ai_attempts','SELECT') or
     has_function_privilege('anon','public.reserve_ai_attempt(text,text,text,integer,text,integer)','EXECUTE')
  then raise exception 'routing data exposed'; end if;
end $$;
set local role service_role;
do $$
declare ticket uuid;
begin
  for i in 1..20 loop
    ticket := public.reserve_ai_attempt('openrouter','test/free:free','chat',100,null,50);
    if ticket is null then raise exception 'quota rejected early'; end if;
    perform public.finish_ai_attempt(ticket,'{"target":"test/free:free","status":200,"seconds":0,"ms":5,"input":1,"output":3,"cost":0}');
  end loop;
  if public.reserve_ai_attempt('openrouter','test/free:free','chat',100,null,50) is not null
    then raise exception 'missed RPM limit'; end if;
  ticket := public.reserve_ai_attempt('groq','example','grammar',5000,null,50);
  if ticket is null or public.reserve_ai_attempt('groq','example','grammar',5000,null,50) is not null
    then raise exception 'token budget mismatch'; end if;
  perform public.finish_ai_attempt(ticket,'{"target":"groq:example","status":429,"seconds":60,"requestReset":90,"tokenReset":3,"kind":"rate_limit"}');
  if not exists(select from public.free_ai_health where model='groq:example' and retry_at>now()) then
    raise exception 'cooldown missing'; end if;
  ticket := public.reserve_ai_attempt('gemini','example','diary',400,'quota',50);
  perform public.finish_ai_attempt(ticket,'{"target":"gemini:example","status":200,"seconds":0,"metered":0.0002}');
  if not exists(select from public.ai_daily_mix where paid_attempts=1 and gemini_metered_usd=0.0002 and gemini_billed_usd is null)
    then raise exception 'incorrect usage accounting'; end if;
  insert into public.ai_gemini_billing(usage_day,billed_usd) values ((now() at time zone 'UTC')::date,0.00017);
  if not exists(select from public.ai_daily_mix where gemini_billed_usd=0.00017 and gemini_metered_usd=0.0002)
    then raise exception 'billing reconciliation failed'; end if;
end $$;
rollback;

begin;
\ir ../supabase/migrations/20261215140000_release_unused_groq.sql
set local role service_role;
do $$
declare
  unused uuid := public.reserve_ai_attempt('groq','fixture','diary',8000,null,50);
  used uuid;
  paid_ticket uuid := public.reserve_ai_attempt('gemini','fixture','diary',500,'quota',50);
begin
  if has_function_privilege('authenticated','public.release_unused_groq(uuid)','execute') or
     has_function_privilege('anon','public.release_unused_groq(uuid)','execute')
  then raise exception 'client can release attempts'; end if;
  perform public.release_unused_groq(unused);
  used := public.reserve_ai_attempt('groq','fixture','diary',8000,null,50);
  if unused is null or used is null then raise exception 'quota not released'; end if;
  perform public.finish_ai_attempt(used,'{"status":200,"cost":0}');
  perform public.release_unused_groq(used);
  perform public.release_unused_groq(paid_ticket);
  if (select count(*) from public.ai_attempts where id in (used,paid_ticket)) <> 2
    then raise exception 'lost usage'; end if;
end $$;
rollback;
