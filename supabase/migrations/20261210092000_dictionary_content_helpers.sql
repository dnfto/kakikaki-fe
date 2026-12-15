-- Combine independent source glosses without changing attribution.
create function public.dictionary_entry_gloss(p_entry jsonb)
returns text language sql immutable set search_path = '' as $$
  select concat_ws(' / ', nullif(btrim(p_entry #>> '{wiktionary,gloss}'), ''),
    (select string_agg(distinct s->>'ko', ' / ' order by s->>'ko')
     from jsonb_array_elements(coalesce(p_entry->'krdict','[]'::jsonb)) s
     where nullif(s->>'ko','') is not null
       and strpos(coalesce(p_entry #>> '{wiktionary,gloss}',''),s->>'ko')=0))
$$;

create function public.dictionary_entry_examples(p_entry jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('jp',pair #>> '{ja,text}',
    'ko',coalesce(pair #>> '{ko,text}',''),'en',coalesce(pair #>> '{en,text}',''),
    'source',jsonb_build_object('name','Tatoeba') || pair) order by ordinal), '[]'::jsonb)
  from (select distinct on (p #>> '{ja,id}') p as pair, n as ordinal
    from jsonb_array_elements(coalesce(p_entry->'tatoeba_examples','[]'::jsonb) ||
      case when p_entry->'tatoeba' is not null then jsonb_build_array(p_entry->'tatoeba') else '[]'::jsonb end)
      with ordinality as pairs(p,n)
    where p #>> '{ja,text}' is not null
    order by p #>> '{ja,id}', n) chosen
$$;

create or replace function public.search_dictionary(p_query text, p_offset integer)
returns table(entry jsonb) language sql stable security invoker set search_path = '' as $$
  select d.entry from public.dictionary_lookup_entries d
  cross join (select public.dictionary_search_key(normalize(coalesce(p_query,''),NFKC)) as term) q
  cross join lateral (select array[public.dictionary_search_key(d.word),public.dictionary_search_key(d.reading),
    public.dictionary_search_key(public.dictionary_entry_gloss(d.entry))] ||
    array(select public.dictionary_search_key(s->>'ko') from jsonb_array_elements(coalesce(d.entry->'krdict','[]'::jsonb)) s) ||
    array(select public.dictionary_search_key(s) from jsonb_array_elements_text(coalesce(d.entry->'english','[]'::jsonb)) s) as keys) k
  where q.term='' or exists(select 1 from unnest(k.keys) t where strpos(t,q.term)>0)
    or exists(select 1 from jsonb_array_elements(coalesce(d.entry->'krdict','[]'::jsonb)) s where strpos(public.dictionary_search_key(s->>'definition'),q.term)>0)
  order by case when q.term='' or q.term=any(k.keys) then 0
    when exists(select 1 from unnest(k.keys) t where strpos(t,q.term)=1) then 1
    when exists(select 1 from unnest(k.keys) t where strpos(t,q.term)>0) then 2 else 3 end,
    d.reading collate "C", d.word collate "C", d.pos collate "C"
  limit 40 offset greatest(coalesce(p_offset,0),0)
$$;

-- Reuse multiple examples when creating shared vocabulary; never overwrite a
-- member's customized study item. The canonical vocabulary row is unique by spelling.
create or replace function public.use_offline_diary_catalog_word(
  p_word text, p_reading text, p_pos text, p_entry jsonb
) returns bigint language plpgsql set search_path = '' as $$
declare
  word_id bigint;
  gloss text := nullif(public.dictionary_entry_gloss(p_entry),'');
  level_name text := p_entry->>'jlpt';
begin
  select v.id into word_id from public.vocabulary v where v.word=p_word;
  if found or gloss is null then return word_id; end if;
  insert into public.vocabulary(word,reading,pos,ruby,meanings,examples,level)
  values(p_word,p_reading,array[public.dictionary_vocabulary_pos(p_pos)],
    case when p_word ~ '[一-龯々〆]' and p_reading<>'' then '['||p_word||']('||p_reading||')' else p_word end,
    jsonb_build_object('ko',gloss,'en',coalesce((select string_agg(e,' / ') from jsonb_array_elements_text(coalesce(p_entry->'english','[]'::jsonb)) e),''),
      '_sources',jsonb_build_object('jmdict',p_entry->'jmdict','wiktionary',p_entry->'wiktionary','krdict',p_entry->'krdict')),
    public.dictionary_entry_examples(p_entry),array[(case when level_name in ('N1','N2','N3','N4','N5') then level_name else 'ETC' end)::public.jlpt_level])
  on conflict(word) do nothing returning id into word_id;
  if not found then select v.id into word_id from public.vocabulary v where v.word=p_word; end if;
  return word_id;
end
$$;
