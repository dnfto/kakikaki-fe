-- Use in a disposable database with the AI routing and diary recovery migrations.
begin;
insert into public.dictionary_lookup_entries(word,reading,pos,entry)
  values ('試験用語','しけんようご','noun','{}'), ('試験用語','ためし','noun','{}');
insert into public.ai_attempts(provider,model,task,reserved_tokens,started_at) values
  ('groq','test-minute','diary',8000,now()-interval '14 seconds'),
  ('groq','test-minute','chat',500,now()-interval '5 seconds'),
  ('groq','test-daily','chat',199000,now()-interval '1 hour'),
  ('groq','test-daily','chat',500,now()-interval '1 second');
set local role service_role;
do $$
begin
  if (select count(*) from public.diary_readings(array['試験用語'])) <> 2
    or exists (select from public.diary_readings(array_fill('試験用語'::text,array[41])))
    then raise exception 'Reading variants lost or request size unchecked'; end if;
  if (select wait_ms from public.diary_groq_window(array['test-minute'])) is distinct from 55000
    or exists (select from public.diary_groq_window(array['test-daily','test-unknown']))
    then raise exception 'Minute and daily windows not distinguished'; end if;
  if has_function_privilege('anon','public.diary_readings(text[])','EXECUTE')
    or has_function_privilege('authenticated','public.diary_readings(text[])','EXECUTE')
    or has_function_privilege('anon','public.diary_groq_window(text[])','EXECUTE')
    or has_function_privilege('authenticated','public.diary_groq_window(text[])','EXECUTE')
    then raise exception 'Client access to service-only RPC'; end if;
end;
$$;
rollback;
