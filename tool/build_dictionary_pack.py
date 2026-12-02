"""Build the reviewed Japanese–Korean pilot as a Supabase migration and SQLite pack."""
import argparse
import json
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "supabase/dictionary/pilot.json"

SCHEMA = """create table public.dictionary_lookup_entries (
  word text not null,
  reading text not null,
  pos text not null,
  entry jsonb not null,
  primary key (word, reading, pos)
);
alter table public.dictionary_lookup_entries enable row level security;
create policy dictionary_lookup_read on public.dictionary_lookup_entries
for select to authenticated using (true);
revoke all on public.dictionary_lookup_entries from anon, authenticated;
grant select on public.dictionary_lookup_entries to authenticated;
grant select on public.dictionary_lookup_entries to service_role;

insert into storage.buckets (id, name, public, file_size_limit)
values ('dictionary-pilots', 'dictionary-pilots', true, 1048576)
on conflict (id) do nothing;

insert into public.dictionary_lookup_entries(word, reading, pos, entry)
select entry->'jmdict'->>'word', entry->'jmdict'->>'reading',
       entry->'jmdict'->>'pos', entry
from jsonb_array_elements($dictionary_pilot$
"""

def build_sql(entries, output):
    data = json.dumps(entries, ensure_ascii=False, separators=(",", ":"))
    output.write_text(SCHEMA + data + "\n$dictionary_pilot$::jsonb) as entry;\n", encoding="utf-8")

def build_sqlite(entries, version, output):
    if output.exists():
        raise SystemExit(f"Output already exists: {output}")
    with sqlite3.connect(output) as db:
        db.execute(f"pragma user_version = {int(version)}")
        db.execute("""create table entries (
            word text not null, reading text not null, pos text not null,
            entry text not null, primary key (word, reading, pos)
        )""")
        db.execute("create index entries_reading on entries(reading)")
        db.executemany("insert into entries values (?, ?, ?, ?)", [
           (entry["jmdict"]["word"], entry["jmdict"]["reading"], entry["jmdict"]["pos"],
            json.dumps(entry, ensure_ascii=False, separators=(",", ":")))
           for entry in entries
        ])
        assert db.execute("pragma quick_check").fetchone() == ("ok",)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sqlite", type=Path)
    parser.add_argument("--migration", type=Path)
    args = parser.parse_args()
    if not args.sqlite and not args.migration:
        parser.error("select at least one output")
    source = json.loads(SOURCE.read_text(encoding="utf-8"))
    if args.migration:
        build_sql(source["entries"], args.migration)
    if args.sqlite:
        build_sqlite(source["entries"], source["version"], args.sqlite)

if __name__ == "__main__":
    main()
