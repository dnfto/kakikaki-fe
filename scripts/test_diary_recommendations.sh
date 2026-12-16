#!/usr/bin/env bash
# Creates a socket-only, disposable cluster. No production project or API keys.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$(pg_config --bindir):$PATH"
work=$(mktemp -d /tmp/kaki-quality.XXXXXX)
cleanup() {
  if [[ -e "$work/pg/postmaster.pid" ]]; then
    pg_ctl -D "$work/pg" -m fast -w stop || return 1
  fi
  rm -rf -- "$work"
}
trap cleanup EXIT
initdb -A trust --locale=C -E UTF8 -D "$work/pg" > /dev/null
pg_ctl -D "$work/pg" -l "$work/pg.log" -o "-c listen_addresses='' -k $work -p 57442" -w start
cat > "$work/fixture.sql" <<'SQL'
create role anon; create role authenticated; create role service_role bypassrls;
create schema auth;
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('test.viewer',true),'')::uuid
$$;
create type public.jlpt_level as enum ('N1','N2','N3','N4','N5','ETC');
create domain public.pos_type as text;
create table public.diaries(id uuid primary key, user_id uuid, content text,language_code text,
  created_at timestamptz default now(),is_shared boolean default false,share_feedback boolean default false,
  corrected_content text, feedback_status text, feedback_source text, content_furigana text, corrected_content_furigana text, correction_notes jsonb);
create table public.grammar(id bigint generated always as identity primary key,title text unique,reading text,ruby text,level jlpt_level,meaning jsonb,examples jsonb,connection text);
create table public.vocabulary(id bigint generated always as identity primary key,word text unique,reading text,pos pos_type[],ruby text,meanings jsonb,examples jsonb,level jlpt_level[]);
create table public.user_recommendations(id bigint generated always as identity,created_at timestamptz default now(),user_id uuid,diary_id uuid,item_type text,word_id bigint references vocabulary,grammar_id bigint references grammar,is_bookmarked boolean default false);
SQL
sed -n '/^create function public.dictionary_vocabulary_pos/,/^\$\$;/p' supabase/migrations/20261203003000_dictionary_bookmarks.sql >> "$work/fixture.sql"
sed '/^create or replace function public.resolve_offline_diary_words/,$d' supabase/migrations/20261203022000_prioritize_offline_recommendation_levels.sql > "$work/grade.sql"
psql -h "$work" -p 57442 -d postgres -X -v ON_ERROR_STOP=1 -q -f "$work/fixture.sql" \
 -f supabase/migrations/20261202065000_add_dictionary_pilot.sql \
 -f supabase/migrations/20261203001000_dictionary_search_terms.sql \
 -f supabase/migrations/20261210092000_dictionary_content_helpers.sql -f "$work/grade.sql" \
 -f supabase/migrations/20261202070000_complete_diary_analysis.sql \
 -f supabase/migrations/20261216133100_reuse_identical_diary.sql \
 -f supabase/migrations/20261216141000_diary_recommendations.sql \
 -f supabase/migrations/20261216150000_bound_diary_suggestions.sql \
 -f supabase/migrations/20261217030000_rank_diary_suggestions.sql \
 -f supabase/migrations/20261217040000_primary_diary_grade.sql \
 -f supabase/migrations/20261217040100_diary_item_integrity.sql \
 -f supabase/migrations/20261217050000_dictionary_example_fallback.sql -f supabase/tests/dictionary_example_fallback.sql \
 -f supabase/tests/diary_reuse.sql -f supabase/tests/diary_recommendations.sql \
 -f supabase/migrations/20261210094000_learning_catalog_seed.sql -c 'analyze;'
benchmark_save() {
  psql -h "$work" -p 57442 -d postgres -X -v ON_ERROR_STOP=1 -q -v variant="$1" \
    -v reference="$(node -p "require('./benchmark/diary/recovery.json').reference")" \
    -f supabase/tests/diary_save_latency.sql
}
if [[ "${1:-}" == "--compare" ]]; then
  psql -h "$work" -p 57442 -d postgres -X -v ON_ERROR_STOP=1 -q \
    -f supabase/migrations/20261216141000_diary_recommendations.sql
  benchmark_save before
fi
psql -h "$work" -p 57442 -d postgres -X -v ON_ERROR_STOP=1 -q \
  -f supabase/migrations/20261216150000_bound_diary_suggestions.sql \
  -f supabase/migrations/20261217030000_rank_diary_suggestions.sql \
  -f supabase/migrations/20261217040000_primary_diary_grade.sql \
  -f supabase/tests/diary_recommendations.sql
benchmark_save after
echo 'SQL tests passed'
