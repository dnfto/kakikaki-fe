# Japanese–Korean pilot dictionary

For the current expanded v4 pack, public-source exam bank, server configuration and reconstruction instructions, see [the learning catalog release](../learning/README.md).

## Reviewed example overlay (December 2026)

The bundled `assets/data/dictionary_examples.json` adds 43 directly linked Japanese–Korean Tatoeba sentence pairs for 15 exact noun identities. Sentence IDs, authors, and CC BY 2.0 FR attribution are retained. The app can display this overlay with older installed SQLite packs. The matching migration `20261210090000_dictionary_examples.sql` adds the pairs to the server catalog without replacing the existing meanings or levels. Recommendation enrichment uses these pairs without another AI call. Regenerate from the official Tatoeba `jpn-kor_links.tsv.bz2`, `jpn_sentences_detailed.tsv.bz2` and `kor_sentences_detailed.tsv.bz2` exports using `tool/build_dictionary_examples.py --links ... --jpn ... --kor ...`. The selection is reviewed, not a substring-only automatic join.

The pilot contains fourteen everyday terms reviewed for spelling, reading, part of speech, and contextual agreement between Japanese and Korean examples. The lookup table and SQLite pack keep the source records independent of the app's vocabulary and bookmark IDs.

| Source | Data | License |
| --- | --- | --- |
| Electronic Dictionary Research and Development Group, JMdict | Entry IDs, spelling, readings and simplified part-of-speech codes | [CC BY-SA 4.0](https://www.edrdg.org/edrdg/licence.html) |
| Korean Wiktionary contributors, via Kaikki/Wiktextract | Korean glosses | [CC BY-SA 4.0](https://foundation.wikimedia.org/wiki/Policy:Terms_of_Use) |
| Tatoeba contributors, identified by sentence ID and username in [pilot.json](pilot.json) | Direct Japanese–Korean sentence pairs | [CC BY 2.0 FR](https://tatoeba.org/en/downloads#sentence-pairs) |

The app groups these records for lookup and preserves the original example text and authors. For Wiktionary attribution and edit history, open the Japanese headword on [Korean Wiktionary](https://ko.wiktionary.org/). The SQLite data is available under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/), with the individual source terms above.

Build the immutable pilot version with `python3 tool/build_dictionary_pack.py --sqlite /tmp/jp-ko-pilot-v1.sqlite`.

Migration `20261202071000_seed_approved_dictionary_pilot.sql` loads the same fourteen entries from `pilot.json`. Regenerate both outputs with `python3 tool/build_dictionary_pack.py --migration supabase/migrations/20261202071000_seed_approved_dictionary_pilot.sql --sqlite /tmp/jp-ko-pilot-v1.sqlite`.

Apply the server migration and release the matching SQLite version together. The migration creates the lookup rows and the existing pilot's Storage bucket. Delivery of paid packs requires separate purchase verification.

## Expanded pack v2

The v2 pack contains 9,722 entries. The assembly script matches Japanese spelling and part of speech, honors JMdict reading and sense restrictions, and uses kana readings from Wiktionary when available. When Wiktionary supplies no kana reading, the spelling and part of speech must resolve to a single JMdict entry and reading. Rows with conflicting candidates are skipped. Glosses come from the Korean edition of Wiktionary. Twenty entries include direct Japanese–Korean Tatoeba examples, including the pilot examples. New examples must match a Wiktionary sense example or a reviewed pair in `reviewed_examples.json`.

Build both outputs from the same entry list with `python3 tool/assemble_dictionary.py --sqlite build/dictionary/jp-ko-v2.sqlite --migration build/dictionary/jp-ko-v2.sql`. The builder uses the published [JMdict XML](https://www.edrdg.org/wiki/Main_Page.html), [Korean Wiktionary extraction](https://kaikki.org/kowiktionary/rawdata.html), and [Tatoeba exports](https://downloads.tatoeba.org/exports/per_language/). The data in the checked-in migration is a snapshot. Downloaded dictionaries are also subject to the source licensing and attribution above.

The matching migrations are `20261202075000_seed_dictionary_pack_v2.sql` and `20261202076000_dictionary_pack_access_and_search.sql`. Rebuild the exact pack from the checked-in snapshot with `python3 tool/build_dictionary_pack.py --seed-sql supabase/migrations/20261202075000_seed_dictionary_pack_v2.sql --version 2 --sqlite build/dictionary/jp-ko-v2.sqlite`.

Signed-in users can download the Japanese–Korean pack from the private `dictionary-packs` bucket. Migration `20261203006000_dictionary_pack_open_to_members.sql` grants access to the v2 and v3 files to all authenticated users.

## JLPT reference levels in pack v3

The v3 pack retains all 9,722 entries and adds a `jlpt` field to the 3,000 entries with an unambiguous match to [OpenJLPT at revision `0d1d341`](https://github.com/evanclan/OpenJLPT/tree/0d1d3410bec90bd4098a7c72de820543cb4f707c). The match requires an exact JMdict entry ID, reading, and spelling, including alternate spellings explicitly supplied by OpenJLPT. Catalog matches with multiple parts of speech and conflicting source levels are omitted from the overlay. The tags are community reference levels based on [Jonathan Waller's JLPT Resources](https://www.tanos.co.uk/jlpt/). See the [official JLPT FAQ](https://www.jlpt.jp/sp/e/faq/) for the exam's vocabulary-list policy.

OpenJLPT and the adapted dataset use [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). The v3 pack selects and attaches OpenJLPT labels from Jonathan Waller's lists and JMdict (EDRDG) to the existing Korean dictionary. The upstream credits are in the [OpenJLPT notice](https://github.com/evanclan/OpenJLPT/blob/0d1d3410bec90bd4098a7c72de820543cb4f707c/NOTICE.md) and the pack's `metadata` table.

Build the exact v3 pack offline with `python3 tool/build_dictionary_jlpt.py --sqlite build/dictionary/jp-ko-v3.sqlite`. To regenerate the overlay from the pinned checksums on GitHub, pass `--refresh-overlay` with an output path. Migration `20261203004000_dictionary_jlpt_levels.sql` adds the same labels to the server catalog. `dictionary_pack_status(p_version)` checks publication for v2 or v3, and the no-argument call checks v2. The app continues to use installed v1 and v2 packs and adds matching labels from the bundled overlay. Regenerate it with `python3 tool/build_dictionary_jlpt.py --legacy-levels assets/data/dictionary_jlpt_levels.json`.

## Frequency sorting for kanji vocabulary

The app bundles [JMdict's `nfNN` newspaper frequency buckets](https://www.edrdg.org/wiki/JMdict-EDICT_Dictionary_Project.html#Word_Priority_Marking) for 4,396 existing dictionary spellings. Each bucket represents 500 positions in the newspaper corpus ranking, with `nf01` covering the most frequent words. The extraction matches JMdict ID, spelling and an allowed reading. It keeps the spelling's bucket and leaves entries without matching data unranked for frequency. The kanji vocabulary list sorts by bookmark status first, then bucket, then JLPT reference level from N5 to N1.

The overlay is adapted from JMdict (Electronic Dictionary Research and Development Group) under [CC BY-SA 4.0](https://www.edrdg.org/edrdg/licence.html). `assets/data/jmdict_frequency.json` records the input snapshot's SHA-256. To regenerate it from that XML snapshot, run `python3 tool/build_dictionary_frequency.py --jmdict-gz /path/to/JMdict.gz`. The bundled metadata applies to installed packs without a new download.
