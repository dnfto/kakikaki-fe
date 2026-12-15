-- Leave historic submissions undated. pg_net dispatches only after commit.
alter table public.diary_online_feedback_requests add column submitted_at timestamptz;
alter table public.diary_online_feedback_requests alter column submitted_at set default clock_timestamp();
create index diary_submission_recent on public.diary_online_feedback_requests
  (user_id, diary_id, submitted_at desc) where submitted_at is not null;
grant select (user_id, diary_id, submitted_at, request_id)
  on public.diary_online_feedback_requests to service_role;

-- Deploy these helpers before updating the Edge Function. Only the service role
-- may retrieve the pending text, and only the worker winning the claim gets it.
create or replace function public.claim_diary_for_inference(
  p_diary_id uuid, p_user_id uuid, p_previous_content text
) returns jsonb language plpgsql security invoker set search_path = '' as $$
declare
  entry record;
  submission record;
begin
  select content, language_code into entry from public.diaries
  where id = p_diary_id and user_id = p_user_id and feedback_status = 'pending'
    and (p_previous_content is null or content = p_previous_content)
  for update;
  if not found then return null; end if;
  if public.claim_diary_analysis(p_diary_id,p_user_id,entry.content) is distinct from 'claimed' then
    return null;
  end if;
  select request_id, submitted_at into submission
    from public.diary_online_feedback_requests
    where user_id = p_user_id and diary_id = p_diary_id and submitted_at is not null
    order by submitted_at desc limit 1;
  return jsonb_strip_nulls(jsonb_build_object(
    'content', entry.content, 'language_code', entry.language_code,
    'request_id', submission.request_id,
    'dispatch_ms', round(extract(epoch from (clock_timestamp() - submission.submitted_at)) * 1000)
  ));
end;
$$;
