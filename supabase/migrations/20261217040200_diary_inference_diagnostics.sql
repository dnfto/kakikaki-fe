-- One result per submission. This table is private and deleted with the member.
-- A later edit of the same diary must not overwrite the earlier outcome.
set local lock_timeout = '3s';
alter table public.diary_online_feedback_requests add column inference_result jsonb;
grant update (inference_result), select (inference_result)
  on public.diary_online_feedback_requests to service_role;

create function public.record_diary_inference(
  p_user_id uuid, p_diary_id uuid, p_request_id uuid, p_summary jsonb
) returns boolean language plpgsql security invoker set search_path = '' as $$
begin
  if (jsonb_typeof(p_summary) = 'object'
    and p_summary->>'outcome' in ('completed','failed','superseded')
    and p_summary->>'phase' in ('correction','decode','recommendations','save')
    and jsonb_typeof(p_summary->'attempts') = 'array'
    and jsonb_array_length(p_summary->'attempts') <= 3
    and octet_length(p_summary::text) <= 8192) is not true
  then return false; end if;
  update public.diary_online_feedback_requests
    set inference_result = p_summary || jsonb_build_object('recordedAt',clock_timestamp())
  where user_id = p_user_id and diary_id = p_diary_id and request_id = p_request_id
    and inference_result is null;
  if found then return true; end if;
  return exists (select from public.diary_online_feedback_requests
    where user_id = p_user_id and diary_id = p_diary_id and request_id = p_request_id
      and inference_result is not null);
end
$$;
revoke all on function public.record_diary_inference(uuid,uuid,uuid,jsonb)
  from public, anon, authenticated;
grant execute on function public.record_diary_inference(uuid,uuid,uuid,jsonb) to service_role;

-- Only the async HTTP worker waits. Allow the existing 90 s recovery budget
-- plus dispatch, storage and notification time instead of timing out at 5 s.
create or replace function public.enqueue_diary_analysis() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  webhook_url text;
  webhook_secret text;
begin
  if new.feedback_status is distinct from 'pending' then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.feedback_status = 'pending' then
    return new;
  end if;

  select decrypted_secret into webhook_url
  from vault.decrypted_secrets where name = 'kakikaki_diary_webhook_url';
  select decrypted_secret into webhook_secret
  from vault.decrypted_secrets where name = 'kakikaki_diary_webhook_secret';
  if webhook_url is null and webhook_secret is null then
    return new;
  end if;
  if webhook_url is null or webhook_secret is null then
    raise exception 'Diary webhook configuration is incomplete';
  end if;

  perform net.http_post(
    url := webhook_url,
    headers := jsonb_build_object('Content-Type', 'application/json',
                                  'x-diary-webhook-secret', webhook_secret),
    body := jsonb_build_object(
      'type', tg_op, 'table', tg_table_name, 'schema', tg_table_schema,
      'record', jsonb_build_object(
        'id', new.id, 'user_id', new.user_id,
        'feedback_status', new.feedback_status
      ),
      'old_record', case when tg_op = 'UPDATE'
                       then jsonb_build_object('feedback_status', old.feedback_status) end
    ),
    timeout_milliseconds := 120000
  );
  return new;
end;
$$;

revoke execute on function public.enqueue_diary_analysis() from public, anon, authenticated;
notify pgrst, 'reload schema';
