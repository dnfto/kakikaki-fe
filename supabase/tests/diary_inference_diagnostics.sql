-- Use only with a local fixture. Never dispatch a real webhook.
begin;
insert into auth.users(id) select ('10000000-0000-4000-8000-00000000000'||n)::uuid from generate_series(1,2) n on conflict do nothing;
do $$
begin
  if has_function_privilege('anon', 'public.record_diary_inference(uuid,uuid,uuid,jsonb)','execute')
    or has_function_privilege('authenticated','public.record_diary_inference(uuid,uuid,uuid,jsonb)','execute')
    or has_column_privilege('authenticated','public.diary_online_feedback_requests','inference_result','select')
    or position('timeout_milliseconds := 120000' in pg_get_functiondef('public.enqueue_diary_analysis()'::regprocedure)) = 0
  then raise exception 'unexpected grants or webhook wait'; end if;
end
$$;

insert into public.diary_online_feedback_requests(user_id,diary_id,request_id,payload_hash)
select ('10000000-0000-4000-8000-00000000000'||n)::uuid,
  '20000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001',''
from generate_series(1,2)n;
set local role service_role;
do $$
declare
  member uuid := '10000000-0000-4000-8000-000000000001';
  diary uuid := '20000000-0000-4000-8000-000000000001';
  request uuid := '30000000-0000-4000-8000-000000000001';
  failed jsonb := '{"outcome":"failed","phase":"correction","attempts":[{"http":200,"status":422,"localeRejected":2}]}';
  done jsonb := '{"outcome":"completed","phase":"save","attempts":[]}';
begin
  if public.record_diary_inference(member,gen_random_uuid(),request,failed)
    or public.record_diary_inference(member,diary,request,'{}')
    or public.record_diary_inference(member,diary,request,failed || '{"attempts":[1,2,3,4]}')
  then raise exception 'invalid diagnostic accepted'; end if;
  if not public.record_diary_inference(member,diary,request,failed) then raise exception 'missing write'; end if;
  if not public.record_diary_inference(member,diary,request,done) then raise exception 'retry'; end if;
  if (select count(inference_result) from public.diary_online_feedback_requests) <> 1
    or (select inference_result #>> '{attempts,0,localeRejected}' from public.diary_online_feedback_requests
      where user_id=member and request_id=request) is distinct from '2'
  then raise exception 'results were overwritten or mixed across accounts'; end if;
end
$$;
rollback;
