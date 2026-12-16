-- Keep one relationship per pair for PostgREST. The nullable second key
-- permits unfiled cards and standalone bookmarks. Never rewrite existing rows.
do $migration$
begin
  set local lock_timeout = '3s';
  alter table public.folders alter column user_id set not null,
    add constraint folders_owner_id unique (user_id, id);
  alter table public.study_items alter column user_id set not null,
    drop constraint study_items_folder_id_fkey,
    add constraint study_items_folder_id_fkey foreign key (user_id, folder_id)
      references public.folders(user_id, id) on delete cascade;

  alter table public.diaries add constraint diaries_owner_id unique (user_id, id);
  alter table public.user_recommendations alter column user_id set not null,
    drop constraint user_recommendations_diary_id_fkey,
    add constraint user_recommendations_diary_id_fkey foreign key (user_id, diary_id)
      references public.diaries(user_id, id) on delete cascade;

  -- The ledger outlives deleted diaries. A refund must still point to its
  -- original charge, and reversal_of already has a UNIQUE constraint.
  alter table public.user_point_ledger
    add constraint point_refund_original foreign key (reversal_of)
      references public.user_point_ledger(id),
    add constraint point_refund_kind check (
      (kind = 'online_feedback_refund') = (reversal_of is not null)
    );
end
$migration$;

-- Present in the original hosted schema but absent on some local installs.
create index if not exists idx_study_items_user_next_review
  on public.study_items (user_id, next_review_date);
notify pgrst, 'reload schema';
