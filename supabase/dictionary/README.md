# Japanese–Korean pilot dictionary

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

The matching migrations are `20261202075000_seed_dictionary_pack_v2.sql` and `20261202076000_dictionary_pack_access_and_search.sql`. The app downloads `jp-ko-v2.sqlite` from private bucket `dictionary-packs` for users whose `dictionary_pack_access` includes pack `jp-ko`. The billing integration is responsible for granting this access. Existing v1 installations can still be searched offline and can switch to server lookup from the same screen.
