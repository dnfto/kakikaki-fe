-- Keep generated text separate from attributed Tatoeba records. All SQL
-- consumers, including new dictionary bookmarks, prefer the reviewed examples.
create or replace function public.dictionary_entry_examples(p_entry jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  with pairs as (
    select distinct on (coalesce(p #>> '{ja,id}',p #>> '{ja,text}')) p, n
    from jsonb_array_elements(
      coalesce(p_entry->'tatoeba_examples','[]'::jsonb) ||
      jsonb_build_array(p_entry->'tatoeba')
    ) with ordinality as e(p,n)
    where nullif(btrim(p #>> '{ja,text}'),'') is not null
    order by coalesce(p #>> '{ja,id}',p #>> '{ja,text}'), n
  )
  select coalesce(
    jsonb_agg(jsonb_build_object('jp',p #>> '{ja,text}',
      'ko',coalesce(p #>> '{ko,text}',''),'en',coalesce(p #>> '{en,text}',''),
      'source',jsonb_build_object('name','Tatoeba') || p) order by n),
    (select jsonb_agg(e) from jsonb_array_elements(p_entry->'generated_examples') e
      where nullif(btrim(e->>'jp'),'') is not null),
    '[]'::jsonb)
  from pairs
$$;

-- No client write permission and no publication of personal study-card edits.
-- The trigger runs only for an explicitly marked shared vocabulary example.
create function public.save_dictionary_example_fallback()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  example jsonb;
  part text;
begin
  select e into example from jsonb_array_elements(new.examples) e
  where e #>> '{source,name}' = 'AI' and jsonb_typeof(e->'jp') = 'string'
    and nullif(btrim(e->>'jp'),'') is not null
  limit 1;
  part := example #>> '{source,pos}';
  if part is null or part = 'etc' or nullif(btrim(new.reading),'') is null
      or not coalesce(public.dictionary_vocabulary_pos(part) = any(new.pos),false)
  then return new; end if;

  -- The predicate is rechecked after concurrent writers release the row lock.
  update public.dictionary_lookup_entries d
  set entry = jsonb_set(d.entry,'{generated_examples}',jsonb_build_array(
    jsonb_build_object('jp',example->>'jp','ko',coalesce(example->>'ko',''),
      'en',coalesce(example->>'en',''),'source',jsonb_build_object('name','AI','pos',part))))
  where d.word = new.word and d.reading = new.reading and d.pos = part
    and public.dictionary_entry_examples(d.entry) = '[]'::jsonb;
  return new;
end
$$;
revoke all on function public.save_dictionary_example_fallback() from public, anon, authenticated;
create trigger save_dictionary_example_fallback
after insert or update of examples on public.vocabulary
for each row when (current_user in ('service_role','postgres')
  and new.examples @> '[{"source":{"name":"AI"}}]'::jsonb)
execute function public.save_dictionary_example_fallback();
