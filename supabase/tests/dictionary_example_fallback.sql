begin;
insert into public.dictionary_lookup_entries(word,reading,pos,entry) values
  ('開く','あく','verb','{"krdict":[{"ko":"열리다"}]}'),
  ('開く','ひらく','verb','{}'), ('開く','あく','noun','{}'),
  ('猫','ねこ','noun','{"tatoeba":{"ja":{"id":1,"text":"猫がいる。"}}}'),
  ('雨','あめ','noun','{}');
grant insert, select on public.vocabulary to service_role;
grant usage on all sequences in schema public to service_role;
set local role service_role;
insert into public.vocabulary(word,reading,pos,examples) values
  ('開く','あく','{verb}','[{"jp":"ドアが開く。","ko":"문이 열린다.","source":{"name":"AI","pos":"verb"}}]'),
  ('猫','ねこ','{noun}','[{"jp":"猫が眠る。","source":{"name":"AI","pos":"noun"}}]'),
  ('雨','あめ','{noun}','[{"jp":"雨が降る。"}]');
reset role;
update public.vocabulary set examples='[{"jp":"二度目。","source":{"name":"AI","pos":"verb"}}]' where word='開く';
do $$
declare
  entry_data jsonb;
begin
  select entry into strict entry_data from public.dictionary_lookup_entries
    where word='開く' and reading='あく' and pos='verb';
  if public.dictionary_entry_examples(entry_data) #>> '{0,jp}' is distinct from 'ドアが開く。'
     or entry_data #>> '{krdict,0,ko}' is distinct from '열리다'
     or public.dictionary_entry_examples(entry_data) #>> '{0,source,name}' is distinct from 'AI'
     or (select count(*) from public.dictionary_lookup_entries where entry ? 'generated_examples') <> 1
  then raise exception 'fallback overwrote or leaked between entries'; end if;
  if public.dictionary_entry_examples(entry_data ||
    '{"tatoeba_examples":[{"ja":{"text":"店が開く。"}}]}'::jsonb) #>> '{0,jp}' is distinct from '店が開く。'
  then raise exception 'reviewed example must supersede the generated fallback'; end if;
end
$$;
rollback;
