alter table public.diary_local_feedback_requests
  add column completion_push_claimed_at timestamptz;

create function public.claim_offline_diary_feedback_push(
  p_user_id uuid, p_request_id uuid, p_diary_id uuid
) returns boolean
language plpgsql security definer set search_path = ''
as $$
begin
  update public.diary_local_feedback_requests r
  set completion_push_claimed_at = clock_timestamp()
  where r.user_id = p_user_id and r.request_id = p_request_id and r.diary_id = p_diary_id
    and r.completion_push_claimed_at is null
    and exists (
      select 1 from public.diaries d
      where d.id = r.diary_id and d.user_id = r.user_id
        and d.feedback_status = 'completed' and d.feedback_source = 'offline'
        and nullif(btrim(d.corrected_content), '') is not null
    )
    and exists (
      select 1 from auth.users u
      where u.id = r.user_id and u.deleted_at is null and not coalesce(u.is_anonymous, false)
        and (u.banned_until is null or u.banned_until <= now())
    )
    and not exists (
      select 1 from public.admin_member_activation a
      where a.member_id = r.user_id and a.inactive
    );

  return found;
end;
$$;

revoke execute on function public.claim_offline_diary_feedback_push(uuid, uuid, uuid)
from public, anon, authenticated;
grant execute on function public.claim_offline_diary_feedback_push(uuid, uuid, uuid)
to service_role;

create function public.enqueue_offline_diary_completion_push() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  webhook_url text;
  webhook_secret text;
begin
  select nullif(btrim(decrypted_secret), '') into webhook_url
  from vault.decrypted_secrets where name = 'kakikaki_diary_webhook_url';
  select nullif(btrim(decrypted_secret), '') into webhook_secret
  from vault.decrypted_secrets where name = 'kakikaki_diary_webhook_secret';
  if webhook_url is null or webhook_secret is null then
    return new;
  end if;

  perform net.http_post(
    url := webhook_url,
    headers := jsonb_build_object('Content-Type', 'application/json',
                                  'x-diary-webhook-secret', webhook_secret),
    body := jsonb_build_object(
      'type', 'offline_diary_feedback_completed',
      'record', jsonb_build_object(
        'user_id', new.user_id,
        'request_id', new.request_id,
        'diary_id', new.diary_id
      )
    ),
    timeout_milliseconds := 15000
  );
  return new;
exception when others then
  -- Push delivery is optional. Keep the committed correction and receipt.
  raise warning 'Could not queue offline diary completion push (SQLSTATE %)', sqlstate;
  return new;
end;
$$;

revoke execute on function public.enqueue_offline_diary_completion_push()
from public, anon, authenticated;

-- This name runs after mark_offline_diary_feedback. pg_net dispatches only
-- after the outer save transaction commits, including its sharing and ruby.
create trigger notify_offline_diary_feedback_completed
after insert on public.diary_local_feedback_requests
for each row execute function public.enqueue_offline_diary_completion_push();

notify pgrst, 'reload schema';
