create table public.dictionary_lookup_entries (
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
[{"jmdict":{"id":1304970,"word":"仕事","reading":"しごと","pos":"noun"},"wiktionary":{"page":"仕事","gloss":"일."},"tatoeba":{"ja":{"id":1147452,"text":"仕事でこっちに来てるんです。","author":"bunbuku"},"ko":{"id":2998124,"text":"일 때문에 왔어요.","author":"al_ex_an_der"}}},{"jmdict":{"id":1321900,"word":"写真","reading":"しゃしん","pos":"noun"},"wiktionary":{"page":"写真","gloss":"사진."},"tatoeba":{"ja":{"id":10630203,"text":"写真は見た？","author":"small_snow"},"ko":{"id":13319324,"text":"사진은 봤어?","author":"Jamlo555"}}},{"jmdict":{"id":1512670,"word":"勉強","reading":"べんきょう","pos":"noun"},"wiktionary":{"page":"勉強","gloss":"공부"},"tatoeba":{"ja":{"id":13142101,"text":"一緒に勉強しましょう！","author":"atitarev"},"ko":{"id":13142088,"text":"함께 공부합시다!","author":"atitarev"}}},{"jmdict":{"id":1540170,"word":"友達","reading":"ともだち","pos":"noun"},"wiktionary":{"page":"友達","gloss":"친구."},"tatoeba":{"ja":{"id":9573157,"text":"私の古い友達だよ。","author":"Sim5634"},"ko":{"id":8358579,"text":"내 오랜 친구야.","author":"Eunhee"}}},{"jmdict":{"id":1438690,"word":"天気","reading":"てんき","pos":"noun"},"wiktionary":{"page":"天気","gloss":"날씨"},"tatoeba":{"ja":{"id":10008437,"text":"明日の天気はどう？","author":"Sim5634"},"ko":{"id":8356277,"text":"내일 날씨는 어때?","author":"Eunhee"}}},{"jmdict":{"id":1192150,"word":"家族","reading":"かぞく","pos":"noun"},"wiktionary":{"page":"家族","gloss":"가족."},"tatoeba":{"ja":{"id":6135294,"text":"家族は大切だ。","author":"Melvin05"},"ko":{"id":6304309,"text":"가족은 소중하다.","author":"Queserasera"}}},{"jmdict":{"id":1360010,"word":"寝る","reading":"ねる","pos":"verb"},"wiktionary":{"page":"寝る","gloss":"자다."},"tatoeba":{"ja":{"id":2666712,"text":"寝てるの？","author":"tommy_san"},"ko":{"id":4710363,"text":"자고 있어?","author":"rainbow4us"}}},{"jmdict":{"id":1303620,"word":"散歩","reading":"さんぽ","pos":"noun"},"wiktionary":{"page":"散歩","gloss":"산보, 산책"},"tatoeba":{"ja":{"id":167176,"text":"私たちと一緒に散歩しませんか。","author":"bunbuku"},"ko":{"id":13145889,"text":"우리들하고 같이 산책하지 않으실래요?","author":"SN_H"}}},{"jmdict":{"id":1554310,"word":"料理","reading":"りょうり","pos":"noun"},"wiktionary":{"page":"料理","gloss":"요리."},"tatoeba":{"ja":{"id":8689713,"text":"夫は料理がとても上手なのよ。","author":"small_snow"},"ko":{"id":13250684,"text":"남편은 요리를 정말로 잘합니다.","author":"qiwiwi"}}},{"jmdict":{"id":1173720,"word":"映画","reading":"えいが","pos":"noun"},"wiktionary":{"page":"映画","gloss":"영화."},"tatoeba":{"ja":{"id":13164768,"text":"映画を見ています。","author":"atitarev"},"ko":{"id":13164771,"text":"영화를 보고 있어요.","author":"atitarev"}}},{"jmdict":{"id":1456360,"word":"読む","reading":"よむ","pos":"verb"},"wiktionary":{"page":"読む","gloss":"읽다."},"tatoeba":{"ja":{"id":121322,"text":"発音記号が読めますか？","author":"small_snow"},"ko":{"id":465575,"text":"발음표시는 읽을 수 있으십니까?","author":"kanameyu"}}},{"jmdict":{"id":1473740,"word":"買う","reading":"かう","pos":"verb"},"wiktionary":{"page":"買う","gloss":"사다."},"tatoeba":{"ja":{"id":115381,"text":"彼は帽子を買った。","author":"bunbuku"},"ko":{"id":13163043,"text":"그는 모자를 샀다.","author":"atitarev"}}},{"jmdict":{"id":1171900,"word":"雨","reading":"あめ","pos":"noun"},"wiktionary":{"page":"雨","gloss":"비."},"tatoeba":{"ja":{"id":189682,"text":"雨が止んだ。","author":"tommy__san"},"ko":{"id":1004977,"text":"비가 그쳤다.","author":"Sudajaengi"}}},{"jmdict":{"id":1358280,"word":"食べる","reading":"たべる","pos":"verb"},"wiktionary":{"page":"食べる","gloss":"먹다, 섭취하다"},"tatoeba":{"ja":{"id":8534154,"text":"豆腐を食べます。","author":"e4zh1nmcz"},"ko":{"id":13253053,"text":"두부를 먹습니다.","author":"qiwiwi"}}}]
$dictionary_pilot$::jsonb) as entry;
