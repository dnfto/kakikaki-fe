alter table public.diaries add column feedback_source text
  check (feedback_source in ('online', 'offline'));

-- A current completed row written in the same transaction as its local receipt
-- still belongs to that correction. Later edits cannot be attributed this way.
update public.diaries d set feedback_source = 'offline'
where d.feedback_status = 'completed' and d.xmin <> '2'::xid
  and exists (
    select 1 from public.diary_local_feedback_requests r
    where r.diary_id = d.id and r.user_id = d.user_id and r.xmin = d.xmin
  );

create function public.mark_online_diary_feedback() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.feedback_status = 'pending' then
    new.feedback_source := 'online';
  end if;
  return new;
end;
$$;

create trigger mark_online_diary_feedback
before insert or update of feedback_status on public.diaries
for each row execute function public.mark_online_diary_feedback();

create function public.mark_offline_diary_feedback() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  update public.diaries set feedback_source = 'offline'
  where id = new.diary_id and user_id = new.user_id;
  return new;
end;
$$;

revoke execute on function public.mark_offline_diary_feedback() from public, anon, authenticated;

create trigger mark_offline_diary_feedback
after insert on public.diary_local_feedback_requests
for each row execute function public.mark_offline_diary_feedback();

create or replace function public.list_shared_diaries(
  p_before_date timestamptz default null,
  p_before_id uuid default null
)
returns table(id uuid, created_at timestamptz, content text, nickname text)
language sql stable security definer set search_path = ''
as $$
  select d.id, d.created_at, d.content::text, nullif(btrim(u.nickname), '')
  from public.diaries d
  join public.users u on u.id = d.user_id
  where d.user_id <> (select auth.uid())
    and d.is_shared and d.share_feedback and d.feedback_status = 'completed'
    and nullif(btrim(d.corrected_content), '') is not null
    and ((p_before_date is null and p_before_id is null)
      or (d.created_at, d.id) < (p_before_date, p_before_id))
  order by d.created_at desc, d.id desc
  limit 20
$$;

create or replace function public.get_shared_diary_feedback(p_diary_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'diaryId', d.id, 'date', d.created_at, 'originalText', d.content,
    'correctedText', d.corrected_content,
    'generatedOffline', coalesce(d.feedback_source = 'offline', false),
    'contentFurigana', coalesce(d.content_furigana, ''),
    'correctedContentFurigana', coalesce(d.corrected_content_furigana, ''),
    'spellingFeedback', coalesce((
      select jsonb_agg(jsonb_build_object(
        'original', coalesce(note->>'original', ''),
        'corrected', coalesce(note->>'corrected', ''),
        'reason', coalesce(note->>'reason', '')
      ) order by position)
      from jsonb_array_elements(
        case when jsonb_typeof(d.correction_notes) = 'array'
          then d.correction_notes else '[]'::jsonb end
      ) with ordinality as notes(note, position)
      where jsonb_typeof(note) = 'object'
    ), '[]'::jsonb),
    'recommendations', '[]'::jsonb
  )
  from public.diaries d
  where d.id = p_diary_id and d.user_id <> (select auth.uid())
    and d.is_shared and d.share_feedback and d.feedback_status = 'completed'
    and nullif(btrim(d.corrected_content), '') is not null
$$;
