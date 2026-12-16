-- Exercise the same trigger function on temporary rows only. The reservation
-- and dispatch probes use the names and status checks of the production hooks.
begin;
create temporary table synthetic_diaries (
  id int, user_id int, content text, language_code text, feedback_status text,
  feedback_source text, corrected_content text, content_furigana text,
  corrected_content_furigana text, correction_notes jsonb, is_shared boolean default false,
  charged boolean default false
);
create temporary table synthetic_dispatch (diary_id int);
create function pg_temp.probe_reservation() returns trigger language plpgsql as $$
begin
  if new.feedback_status = 'pending' then new.charged := true; end if;
  return new;
end;
$$;
create function pg_temp.probe_dispatch() returns trigger language plpgsql as $$
begin
  if new.feedback_status = 'pending' then insert into synthetic_dispatch values (new.id); end if;
  return new;
end;
$$;
create trigger reserve_or_release_diary_points before update of feedback_status on synthetic_diaries
  for each row execute function pg_temp.probe_reservation();
create trigger recover_identical_diary_feedback before update of feedback_status on synthetic_diaries
  for each row when (old.feedback_status = 'completed' and new.feedback_status = 'pending')
  execute function public.recover_identical_diary_feedback();
create trigger diary_ai_trigger after update on synthetic_diaries for each row execute function pg_temp.probe_dispatch();

insert into synthetic_diaries(id,user_id,content,language_code,feedback_status,feedback_source,
  corrected_content,content_furigana,corrected_content_furigana,correction_notes)
select i,1,'昨日は公園に行きます。','ko','completed','online',
       '昨日は公園に行きました。','昨日は[公園](こうえん)に行きます。',
       '昨日は[公園](こうえん)に行きました。',
       '[{"original":"行きます","corrected":"行きました","reason":"과거형을 사용해요."}]'::jsonb
  from generate_series(1,12) as i;
update synthetic_diaries set correction_notes = '[]' where id = 4;
update synthetic_diaries set feedback_source = 'offline' where id = 5;
update synthetic_diaries set corrected_content_furigana = corrected_content where id = 6;
update synthetic_diaries set corrected_content_furigana = '別の文章' where id = 7;
update synthetic_diaries set feedback_status = 'failed' where id = 8;
update synthetic_diaries set correction_notes = '{}' where id = 9;
update synthetic_diaries set correction_notes = jsonb_set(correction_notes,'{0,reason}','"English"') where id = 10;
update synthetic_diaries set content=corrected_content,content_furigana=corrected_content_furigana,
  correction_notes='[{"original":"公園","corrected":"公園","reason":"장소예요."}]' where id=12;
update synthetic_diaries set feedback_status='pending', is_shared=true,
  user_id=case when id=11 then 2 else 1 end,
  content=case when id=2 then '別の文です。' else content end,
  language_code=case when id=3 then 'ja' else 'ko' end,
  corrected_content=null, correction_notes=null, content_furigana=null, corrected_content_furigana=null;
do $$
begin
  if (select count(*) from synthetic_diaries where id in (1,12)
     and feedback_status='completed' and corrected_content is not null and correction_notes is not null
     and content_furigana is not null and corrected_content_furigana is not null and is_shared and not charged) <> 2
    or (select count(*) from synthetic_diaries where id between 2 and 11
        and feedback_status='pending' and corrected_content is null and charged) <> 10
    or (select count(*) from synthetic_dispatch) <> 10
  then raise exception 'Unexpected feedback reuse, charge or dispatch'; end if;
end;
$$;
rollback;
