-- A second submission used to clear even a complete, identical correction
-- before another model had answered. Reuse the current row only. No new
-- copy of the diary, cache table, cross-diary lookup or historic backfill.
create or replace function public.recover_identical_diary_feedback()
returns trigger language plpgsql security invoker set search_path = '' as $$
declare
  ruby constant text := '\[([一-鿿々〆ヶぁ-ゖァ-ヺー0-9０-９]+)\]\([ぁ-ゖー]+\)';
  script text;
  note jsonb;
  quote text;
  replacement text;
  explained boolean := false;
begin
  if old.feedback_source is distinct from 'online'
    or new.id is distinct from old.id or new.user_id is distinct from old.user_id
    or new.content is distinct from old.content
    or new.language_code is distinct from old.language_code
    or nullif(btrim(old.corrected_content), '') is null
    or jsonb_typeof(old.correction_notes) is distinct from 'array'
    or regexp_replace(old.content_furigana collate "C", ruby, '\1', 'g') is distinct from old.content
    or regexp_replace(old.corrected_content_furigana collate "C", ruby, '\1', 'g') is distinct from old.corrected_content
    or (old.corrected_content collate "C" ~ '[一-鿿]' and old.corrected_content_furigana collate "C" !~ ruby)
    or old.corrected_content collate "C" ~ '[［\[][一-鿿ぁ-ゖァ-ヺ々ー]+[］\]]'
  then return new; end if;

  script := case old.language_code when 'ko' then '[가-힣]' when 'ja' then '[ぁ-ゖァ-ヺ]'
            when 'en' then '[a-zA-Z]{2,}' end;
  if script is null then return new; end if;
  for note in select value from jsonb_array_elements(old.correction_notes) loop
    quote := btrim(note->>'original');
    replacement := btrim(note->>'corrected');
    if jsonb_typeof(note->'original') is distinct from 'string'
      or jsonb_typeof(note->'corrected') is distinct from 'string'
      or jsonb_typeof(note->'reason') is distinct from 'string'
      or quote = '' or replacement = '' or (note->>'reason') collate "C" !~ script
      or strpos(old.content, quote) = 0 or strpos(old.corrected_content, replacement) = 0
    then return new; end if;
    if (old.content = old.corrected_content) = (quote = replacement) then explained := true; end if;
  end loop;
  if not explained then return new; end if;

  new.feedback_status := 'completed';
  new.feedback_source := old.feedback_source;
  new.corrected_content := old.corrected_content;
  new.correction_notes := old.correction_notes;
  new.content_furigana := old.content_furigana;
  new.corrected_content_furigana := old.corrected_content_furigana;
  return new;
end;
$$;
revoke all on function public.recover_identical_diary_feedback() from public, anon, authenticated;

-- BEFORE triggers run alphabetically. Run after protect_diary_feedback and
-- before reserve_or_release_diary_points. The normal submission receipt and
-- sharing changes persist. The webhook only dispatches pending rows.
create or replace trigger recover_identical_diary_feedback
before update of feedback_status on public.diaries
for each row when (old.feedback_status = 'completed' and new.feedback_status = 'pending')
execute function public.recover_identical_diary_feedback();
