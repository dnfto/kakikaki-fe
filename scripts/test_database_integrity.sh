#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$(pg_config --bindir):$PATH"
work=$(mktemp -d /tmp/kaki-integrity.XXXXXX)
cleanup() {
  if [[ -e "$work/pg/postmaster.pid" ]]; then
    pg_ctl -D "$work/pg" -m fast -w stop || return 1
  fi
  rm -rf -- "$work"
}
trap cleanup EXIT
initdb -A trust --locale=C -E UTF8 -D "$work/pg" >/dev/null
pg_ctl -D "$work/pg" -l "$work/pg.log" -o "-c listen_addresses='' -k $work -p 57443" -w start
db=(psql -X -qAt -v ON_ERROR_STOP=1 -h "$work" -p 57443 -d postgres)
"${db[@]}" -f supabase/tests/database_integrity.sql
# Two simultaneous deliveries of the same request must return the same ID.
submit() {
  "${db[@]}" -c "set test.viewer='00000000-0000-0000-0000-000000000001';
    select public.submit_online_diary_feedback_at_cost(
      '00000000-0000-0000-0000-000000000010',auth.uid(),null,
      '2026-12-01 09:00+09','今日はよく晴れていました。','ko',false,1);"
}
submit > "$work/a" &
first=$!
submit > "$work/b" &
second=$!
wait "$first"
wait "$second"
test -s "$work/a"
cmp "$work/a" "$work/b"
"${db[@]}" -f supabase/tests/point_reservations.sql
echo 'Access, ownership, concurrent submissions and wallet tests passed'
