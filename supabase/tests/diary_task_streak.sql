-- Run in an isolated transaction after the task streak migration.
begin;
do $$
declare
  k text := 'groq:test-' || gen_random_uuid()::text;
  ticket uuid;
begin
  perform public.record_free_ai_result('diary@' || k,422,0);
  perform public.record_free_ai_result('grammar@' || k,422,0);
  insert into public.ai_attempts(provider,model,task,reserved_tokens)
    values ('groq',k,'diary',1) returning id into ticket;
  perform public.finish_ai_attempt(ticket,jsonb_build_object('target',k,'status',200,'seconds',0));
  if not exists (select from public.free_ai_health where model='diary@'||k and streak=0 and failures=1)
    or not exists (select from public.free_ai_health where model='grammar@'||k and streak=1)
    then raise exception 'Incorrect streak reset'; end if;
  perform public.record_free_ai_result('diary@' || k,422,60);
  insert into public.ai_attempts(provider,model,task,reserved_tokens)
    values ('groq',k,'diary',1) returning id into ticket;
  perform public.finish_ai_attempt(ticket,jsonb_build_object('target',k,'status',200,'seconds',0));
  if not exists (select from public.free_ai_health where model='diary@'||k and streak=1 and retry_at>now())
    then raise exception 'Active cooldown lost'; end if;
end;
$$;
rollback;
