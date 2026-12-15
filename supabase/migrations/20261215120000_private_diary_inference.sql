-- Deploy these helpers before updating the Edge Function. Only the service role
-- may retrieve the pending text, and only the worker winning the claim gets it.
create function public.claim_diary_for_inference(
  p_diary_id uuid, p_user_id uuid, p_previous_content text
) returns jsonb language plpgsql security invoker set search_path = '' as $$
declare
  entry record;
begin
  select content, language_code into entry from public.diaries
  where id = p_diary_id and user_id = p_user_id and feedback_status = 'pending'
    and (p_previous_content is null or content = p_previous_content)
  for update;
  if not found then return null; end if;
  if public.claim_diary_analysis(p_diary_id,p_user_id,entry.content) is distinct from 'claimed' then
    return null;
  end if;
  return jsonb_build_object('content',entry.content,'language_code',entry.language_code);
end;
$$;

-- Place text in the RPC body instead of a PostgREST URL or access log.
create function public.fail_claimed_diary(p_diary_id uuid, p_user_id uuid, p_content text)
returns boolean language plpgsql security invoker set search_path = '' as $$
begin
  update public.diaries set feedback_status = 'failed'
  where id = p_diary_id and user_id = p_user_id and content = p_content
    and feedback_status = 'processing';
  return found;
end;
$$;
revoke all on function public.claim_diary_for_inference(uuid,uuid,text),
  public.fail_claimed_diary(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.claim_diary_for_inference(uuid,uuid,text),
  public.fail_claimed_diary(uuid,uuid,text) to service_role;
