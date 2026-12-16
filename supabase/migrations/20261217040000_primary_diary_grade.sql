-- A vocabulary entry's first stored grade is its display grade. Alternate
-- labels cannot promote it or turn an ungraded word into a graded one.
-- Existing online, offline and shared queries all use this helper.
create or replace function public.offline_diary_recommendation_rank(p_levels text[])
returns integer
language sql immutable strict set search_path = ''
as $$
  select array_position(array['N2','N3','N1','N4','N5']::text[], p_levels[1])
$$;

revoke execute on function public.offline_diary_recommendation_rank(text[])
  from public, anon, authenticated;

-- Return the same grade we rank, without reconstructing it from the rank.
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
        and btrim(coalesce(note->>'original','')) <> btrim(coalesce(note->>'corrected',''))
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
      ) order by public.offline_diary_recommendation_rank(array[item.level]) nulls last,
        item.created_at desc, item.kind, item.word)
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
