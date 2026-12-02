-- Replacing the legacy webhook first avoids sending historical backfill events.
drop trigger diary_ai_trigger on public.diaries;

alter table public.diaries add column analysis_retry_allowed boolean not null default false;
update public.diaries set analysis_retry_allowed = true where feedback_status = 'failed';

-- The worker owns the daily quota. Diary inserts only change the lifetime count.
create or replace function public.update_user_stats() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.user_stats (user_id, total_diaries_count)
  values (new.user_id, 1)
  on conflict (user_id) do update
  set total_diaries_count = coalesce(public.user_stats.total_diaries_count, 0) + 1;
  return new;
end;
$$;

create function public.claim_diary_analysis(p_diary_id uuid, p_user_id uuid, p_content text)
returns text
language plpgsql security definer set search_path = ''
as $$
declare
  retry_allowed boolean;
  max_chars integer;
  today date := (now() at time zone 'UTC')::date;
begin
  select d.analysis_retry_allowed into retry_allowed
  from public.diaries d
  where d.id = p_diary_id and d.user_id = p_user_id and d.content = p_content
    and d.feedback_status = 'pending'
  for update;

  if not found then
    return 'ignored';
  end if;

  max_chars := public.diary_character_limit(p_user_id);
  if char_length(p_content) > max_chars then
    update public.diaries set feedback_status = 'failed', analysis_retry_allowed = false
    where id = p_diary_id;
    return 'length';
  end if;

  if max_chars = 50 and not retry_allowed then
    insert into public.user_stats (user_id) values (p_user_id)
    on conflict (user_id) do nothing;

    update public.user_stats
    set daily_write_count =
        case when (last_write_date at time zone 'UTC')::date = today
             then coalesce(daily_write_count, 0) + 1 else 1 end,
        last_write_date = now()
    where user_id = p_user_id
      and ((last_write_date at time zone 'UTC')::date is distinct from today
           or coalesce(daily_write_count, 0) < 2);
    if not found then
      update public.diaries set feedback_status = 'failed', analysis_retry_allowed = false
      where id = p_diary_id;
      return 'quota';
    end if;
  end if;

  update public.diaries set feedback_status = 'processing', analysis_retry_allowed = true
  where id = p_diary_id;
  return 'claimed';
end;
$$;

revoke execute on function public.claim_diary_analysis(uuid, uuid, text)
  from public, anon, authenticated;
grant execute on function public.claim_diary_analysis(uuid, uuid, text) to service_role;

create function public.reset_diary_retry_after_success() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.feedback_status = 'pending' and old.feedback_status is distinct from 'failed' then
    new.analysis_retry_allowed := false;
  end if;
  return new;
end;
$$;

create trigger reset_diary_retry_after_success before update on public.diaries
for each row execute function public.reset_diary_retry_after_success();

create function public.enqueue_diary_analysis() returns trigger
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
        'id', new.id, 'user_id', new.user_id, 'content', new.content,
        'feedback_status', new.feedback_status, 'language_code', new.language_code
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
create trigger diary_ai_trigger after insert or update on public.diaries
for each row execute function public.enqueue_diary_analysis();
