-- Read-only operational checks. Return counts, never member data or request bodies.
select
  (select count(*) from pg_class where relnamespace='public'::regnamespace
    and relkind='r' and not relrowsecurity) as tables_without_rls,
  (select count(*) from pg_class where relnamespace='public'::regnamespace and relkind='r'
    and (has_table_privilege('anon',oid,'insert,update,delete,truncate')
      or has_any_column_privilege('anon',oid,'insert,update'))) as anonymous_write_grants,
  (select count(*) from public.user_point_wallets w
    left join (select user_id,sum(amount) total from public.user_point_ledger group by user_id) l using(user_id)
    where w.balance<>coalesce(l.total,0)) as wallet_mismatches,
  (select count(*) from public.user_point_ledger r
    left join public.user_point_ledger c on c.id=r.reversal_of
    where r.kind='online_feedback_refund' and (c.kind is distinct from 'online_feedback'
      or c.user_id<>r.user_id or c.diary_id<>r.diary_id or c.amount<>-r.amount)) as refund_mismatches,
  (select count(*) from public.study_items s where s.folder_id is not null
    and not exists (select from public.folders f where (f.user_id,f.id)=(s.user_id,s.folder_id))) as invalid_folders,
  (select count(*) from public.user_recommendations r where r.diary_id is not null
    and not exists (select from public.diaries d where (d.user_id,d.id)=(r.user_id,r.diary_id))) as invalid_diaries,
  (select pg_total_relation_size('public.ai_attempts')) as attempt_bytes,
  (select count(*) from public.ai_attempts where started_at < now()-interval '90 days'
    and not paid and status is not null) as old_completed_free_attempts,
  (select count(*) from public.ai_attempts where started_at < now()-interval '24 hours'
    and status is null) as stale_reservations;
