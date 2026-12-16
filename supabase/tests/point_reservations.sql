set test.viewer='00000000-0000-0000-0000-000000000001';
do $$
declare
  entry public.diaries%rowtype;
begin
  select * into strict entry from public.diaries;
  assert (select count(*) from diary_online_feedback_requests)=1;
  assert (select balance from user_point_wallets)=99;
  assert (select count(*) from user_point_ledger where kind='online_feedback')=1;
  begin
    perform public.submit_online_diary_feedback(
      '00000000-0000-0000-0000-000000000010',auth.uid(),null,
      entry.created_at,'別のリクエストです。','ko',false);
    raise exception 'reused request key accepted with a changed payload';
  exception when invalid_parameter_value then null; end;
  assert public.claim_diary_analysis(entry.id,entry.user_id,entry.content)='claimed';
  assert public.claim_diary_analysis(entry.id,entry.user_id,entry.content)='ignored';
  update diaries set feedback_status='failed' where id=entry.id;
  perform public.refund_online_diary_points(entry.analysis_point_charge_id);
  assert (select count(*) from user_point_ledger where kind='online_feedback_refund')=1;
  assert (select balance from user_point_wallets)=100;
  assert (select balance from user_point_wallets)=(select sum(amount) from user_point_ledger);
  begin
    insert into user_point_ledger(user_id,kind,amount,balance_after,diary_id,reversal_of)
    values (entry.user_id,'online_feedback_refund',1,101,entry.id,gen_random_uuid());
    raise exception 'orphan reversal accepted';
  exception when foreign_key_violation then null; end;
  -- A ledger failure after the wallet update must roll the debit back.
  alter table public.user_point_ledger add constraint simulate_ledger_failure
    check (kind <> 'online_feedback') not valid;
  begin
    perform public.reserve_online_diary_points(entry.user_id,entry.id);
    raise exception 'ledger failure not simulated';
  exception when check_violation then null; end;
  assert (select balance from user_point_wallets)=100;
  alter table public.user_point_ledger drop constraint simulate_ledger_failure;
  delete from auth.users where id=entry.user_id;
  assert not exists (select from user_point_ledger);
end $$;
