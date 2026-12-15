-- Deploy after gemini-agent supports ID-only events.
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
    timeout_milliseconds := 5000
  );
  return new;
end;
$$;

revoke execute on function public.enqueue_diary_analysis() from public, anon, authenticated;
