-- Keep the timeout and both constraints in a single statement even when
-- the migration runner issues each SQL statement in autocommit mode.
do $migration$
begin
  -- Do not wait behind a long write during rollout. No existing data is rewritten.
  set local lock_timeout = '3s';

  alter table public.user_recommendations
    add constraint diary_recommendation_item_matches_type check (
      item_type is not null and (
        (item_type = 'word' and word_id is not null and grammar_id is null)
        or (item_type = 'grammar' and grammar_id is not null and word_id is null)
      )
    );

  -- One FK is always NULL, so the original UNIQUE constraint alone allows
  -- duplicates. Detached bookmarks have no diary and may coexist.
  create unique index diary_recommendation_item_once
    on public.user_recommendations (diary_id, user_id, item_type, word_id, grammar_id)
    nulls not distinct where diary_id is not null;
end;
$migration$;
