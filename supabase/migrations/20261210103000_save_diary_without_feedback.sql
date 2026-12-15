alter table public.diaries drop constraint diaries_feedback_source_check;
alter table public.diaries add constraint diaries_feedback_source_check
  check (feedback_source in ('online', 'offline', 'none'));

create table public.diary_plain_save_requests (
  user_id uuid not null references public.users(id) on delete cascade,
  request_id uuid not null,
  diary_id uuid not null references public.diaries(id) on delete cascade,
  payload_hash bytea not null,
  primary key (user_id, request_id)
);
alter table public.diary_plain_save_requests enable row level security;
revoke all on public.diary_plain_save_requests from public, anon, authenticated;

create function public.save_diary_without_feedback(
  p_request_id uuid, p_expected_user_id uuid, p_diary_id uuid,
  p_created_at timestamptz, p_content text, p_language_code text, p_is_shared boolean
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  member uuid := auth.uid();
  previous public.diary_plain_save_requests%rowtype;
  diary public.diaries%rowtype;
  fingerprint bytea;
  saved_id uuid;
begin
  perform public.enforce_active_app_session();
  if member is null or member is distinct from p_expected_user_id then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;
  if p_request_id is null or nullif(btrim(p_content), '') is null
      or char_length(p_content) > public.diary_character_limit(member)
      or p_created_at is null or not isfinite(p_created_at)
      or p_language_code is null or p_language_code not in ('ko','ja','en') then
    raise exception 'Invalid diary save request' using errcode = '22023';
  end if;
  fingerprint := sha256(convert_to(jsonb_build_array(
    p_diary_id, p_created_at at time zone 'UTC', p_content, p_language_code, p_is_shared
  )::text, 'UTF8'));
  perform pg_advisory_xact_lock(hashtextextended(
    'kakikaki:plain-diary:' || member::text || ':' || p_request_id::text, 0));
  select * into previous from public.diary_plain_save_requests r
    where r.user_id = member and r.request_id = p_request_id;
  if found then
    if previous.payload_hash <> fingerprint then
      raise exception 'Request ID was already used' using errcode = '22023';
    end if;
    return previous.diary_id;
  end if;
  if p_diary_id is null then
    insert into public.diaries(user_id, created_at, content, language_code,
      feedback_status, feedback_source, is_shared, share_feedback)
    values (member, p_created_at, p_content, p_language_code,
      'completed', 'none', coalesce(p_is_shared,false), false)
    returning id into saved_id;
  else
    select * into diary from public.diaries d
      where d.id = p_diary_id and d.user_id = member for update;
    if not found then
      raise exception 'Diary not found' using errcode = '42501';
    end if;
    if diary.feedback_status in ('pending','processing') then
      raise exception 'Feedback is already processing' using errcode = '55000';
    end if;
    saved_id := diary.id;
    if diary.content = p_content and diary.feedback_status = 'completed'
        and diary.feedback_source is distinct from 'none' then
      update public.diaries set is_shared = coalesce(p_is_shared,is_shared),
        share_feedback = coalesce(p_is_shared,share_feedback) where id = saved_id;
    else
      update public.user_recommendations set diary_id = null
        where diary_id = saved_id and user_id = member and is_bookmarked;
      delete from public.user_recommendations
        where diary_id = saved_id and user_id = member and not coalesce(is_bookmarked,false);
      update public.diaries set content = p_content, language_code = p_language_code,
        feedback_status = 'completed', feedback_source = 'none',
        corrected_content = null, correction_notes = null,
        content_furigana = null, corrected_content_furigana = null,
        analysis_retry_allowed = false,
        is_shared = coalesce(p_is_shared,is_shared), share_feedback = false
        where id = saved_id;
    end if;
  end if;
  insert into public.diary_plain_save_requests(user_id,request_id,diary_id,payload_hash)
    values (member,p_request_id,saved_id,fingerprint);
  return saved_id;
end;
$$;
revoke execute on function public.save_diary_without_feedback(uuid,uuid,uuid,timestamptz,text,text,boolean) from public, anon;
grant execute on function public.save_diary_without_feedback(uuid,uuid,uuid,timestamptz,text,text,boolean) to authenticated;

-- Preserve explicitly public diaries even when they have no correction to share.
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
    and d.is_shared and d.feedback_status = 'completed'
    and (d.feedback_source = 'none' or (d.share_feedback and nullif(btrim(d.corrected_content), '') is not null))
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
    'correctedText', coalesce(d.corrected_content,d.content),
    'feedbackSkipped', coalesce(d.feedback_source = 'none',false),
    'generatedOffline', coalesce(d.feedback_source = 'offline', false),
    'contentFurigana', coalesce(d.content_furigana, ''),
    'correctedContentFurigana', coalesce(d.corrected_content_furigana, ''),
    'spellingFeedback', coalesce((
      select jsonb_agg(jsonb_build_object('original', coalesce(note->>'original',''),
        'corrected', coalesce(note->>'corrected',''), 'reason', coalesce(note->>'reason','')) order by position)
      from jsonb_array_elements(case when jsonb_typeof(d.correction_notes) = 'array'
        then d.correction_notes else '[]'::jsonb end) with ordinality as notes(note,position)
      where jsonb_typeof(note) = 'object'
    ), '[]'::jsonb),
    'recommendations', coalesce((
      select jsonb_agg(jsonb_build_object(
        'type', item.kind, 'word', item.word, 'reading', coalesce(item.reading,''),
        'ruby', item.ruby, 'pos', coalesce(item.pos,'etc'), 'level', coalesce(item.level,'ETC'),
        'meaningTranslated', coalesce(case when jsonb_typeof(item.meaning)='string' then item.meaning #>> '{}'
          else coalesce(nullif(item.meaning->>d.language_code,''),nullif(item.meaning->>'ko',''),nullif(item.meaning->>'en',''),nullif(item.meaning->>'ja','')) end,''),
        'connection', coalesce(item.connection,''),
        'exampleJp', coalesce(ex.examples #>> '{0,jp}',''),
        'exampleTranslated', coalesce(ex.examples #>> '{0,ko}',''),
        'exampleEn', coalesce(ex.examples #>> '{0,en}',''), 'examples', ex.examples
      ) order by item.created_at desc, item.kind, item.word)
      from (
        select distinct on (r.item_type,r.word_id,r.grammar_id)
          r.created_at, r.item_type::text as kind,
          coalesce(v.word,g.title) as word, coalesce(v.reading,g.reading) as reading,
          coalesce(v.ruby,g.ruby) as ruby, v.pos[1]::text as pos,
          coalesce(v.level[1]::text,g.level::text) as level,
          coalesce(to_jsonb(v.meanings),to_jsonb(g.meaning)) as meaning,
          g.connection, coalesce(to_jsonb(v.examples),to_jsonb(g.examples)) as examples
        from public.user_recommendations r
        left join public.vocabulary v on r.item_type='word' and v.id=r.word_id
        left join public.grammar g on r.item_type='grammar' and g.id=r.grammar_id
        where r.diary_id=d.id and r.user_id=d.user_id and coalesce(v.word,g.title) is not null
        order by r.item_type,r.word_id,r.grammar_id,r.created_at desc,r.id desc
      ) item
      cross join lateral (select coalesce(jsonb_agg(jsonb_build_object('jp',coalesce(e->>'jp',''),'ko',coalesce(e->>'ko',''),'en',coalesce(e->>'en','')) order by n),'[]'::jsonb) as examples
        from jsonb_array_elements(case when jsonb_typeof(item.examples)='array' then item.examples else '[]'::jsonb end) with ordinality as x(e,n)
        where jsonb_typeof(e)='object') ex
    ), '[]'::jsonb)
  )
  from public.diaries d
  where auth.uid() is not null and d.id=p_diary_id and d.user_id<>auth.uid()
    and d.is_shared and d.feedback_status='completed'
    and (d.feedback_source = 'none' or (d.share_feedback and nullif(btrim(d.corrected_content),'') is not null))
$$;
revoke execute on function public.get_shared_diary_feedback(uuid) from public, anon;
grant execute on function public.get_shared_diary_feedback(uuid) to authenticated;
