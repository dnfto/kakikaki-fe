-- Keep service-only data private even if default client grants are restored.
do $migration$
begin
  set local lock_timeout = '3s';
  alter table public.free_trial_history enable row level security;
  alter table public.early_bird_reward_history enable row level security;
  alter table public.ai_recommendations enable row level security;
  alter table public.notifications enable row level security;
  alter table public.recommendation_reports enable row level security;
  alter table public.account_deletion_logs enable row level security;
  revoke all on public.free_trial_history, public.early_bird_reward_history,
    public.ai_recommendations, public.notifications, public.recommendation_reports,
    public.account_deletion_logs from public, anon, authenticated;

  -- Dictionary detail is public. Only trusted server writers may publish examples.
  alter table public.vocabulary enable row level security;
  alter table public.grammar enable row level security;
  revoke all on public.vocabulary, public.grammar from public, anon, authenticated;
  grant select on public.vocabulary, public.grammar to anon, authenticated;
  drop policy if exists "Allow public read access" on public.vocabulary;
  drop policy if exists "Allow public read access" on public.grammar;
  create policy vocabulary_read on public.vocabulary for select to anon, authenticated using (true);
  create policy grammar_read on public.grammar for select to anon, authenticated using (true);

  -- Owner policies already exist. RLS alone does not restrict TRUNCATE.
  revoke all on public.folders, public.study_items, public.user_recommendations
    from public, anon, authenticated;
  grant select, insert, update, delete on public.folders, public.study_items,
    public.user_recommendations to authenticated;
end
$migration$;
