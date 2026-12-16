-- Disposable local cluster only. Use the same corrected 882-character fixture
-- and no preselected recommendations for both versions of the trigger.
begin;
create temporary table save_times(ms double precision);
create temporary table fixture as select :'reference'::text as body;
do $$
declare
  member uuid := gen_random_uuid();
  diary uuid;
  body text := (select f.body from fixture f);
  tick timestamptz;
begin
  for i in 1..12 loop
    diary := gen_random_uuid();
    insert into public.diaries(id,user_id,language_code,feedback_status,feedback_source,content)
      values(diary,member,'ko','processing','online',body);
    tick := clock_timestamp();
    if not public.complete_diary_analysis(diary,member,body,body,body,body,'[]','{}','{}') then
      raise exception 'Claim failed';
    end if;
    insert into save_times values (extract(epoch from clock_timestamp()-tick)*1000);
    if (select count(*) from public.user_recommendations where diary_id=diary) <> 5 then
      raise exception 'Missing suggestions';
    end if;
  end loop;
end;
$$;
select :'variant' as trigger_version, count(*) as runs, round(avg(ms)::numeric,2) as avg_ms,
  round(percentile_cont(.50) within group (order by ms)::numeric,2) as p50_ms,
  round(percentile_cont(.95) within group (order by ms)::numeric,2) as p95_ms,
  round(max(ms)::numeric,2) as max_ms from save_times;
rollback;
