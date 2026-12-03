-- Update visibility independently of the correction pipeline and point ledger.
create function public.set_my_diary_feedback_shared(
  p_diary_id uuid,
  p_expected_user_id uuid,
  p_shared boolean
)
returns boolean
language plpgsql security definer set search_path = ''
as $$
declare
  member uuid := auth.uid();
  shared boolean;
begin
  perform public.enforce_active_app_session();
  if member is null or member is distinct from p_expected_user_id then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;
  if p_shared is null then
    raise exception 'A sharing choice is required' using errcode = '22023';
  end if;

  update public.diaries d
  set is_shared = p_shared, share_feedback = p_shared
  where d.id = p_diary_id and d.user_id = member
    and (d.feedback_status = 'completed' or (d.feedback_status is null and not p_shared))
    and nullif(btrim(d.corrected_content), '') is not null
  returning (d.is_shared and d.share_feedback) into shared;

  -- Some older completed corrections have no status. A deliberate opt-in can
  -- publish just that corrected row without requesting another correction.
  if not found and p_shared then
    update public.diaries d
    set is_shared = true, share_feedback = true, feedback_status = 'completed'
    where d.id = p_diary_id and d.user_id = member
      and d.feedback_status is null
      and nullif(btrim(d.corrected_content), '') is not null
    returning (d.is_shared and d.share_feedback) into shared;
  end if;

  if shared is null then
    raise exception 'A completed diary owned by the caller is required' using errcode = '42501';
  end if;
  return shared;
end;
$$;

revoke execute on function public.set_my_diary_feedback_shared(uuid, uuid, boolean)
from public, anon;
grant execute on function public.set_my_diary_feedback_shared(uuid, uuid, boolean)
to authenticated;

notify pgrst, 'reload schema';
