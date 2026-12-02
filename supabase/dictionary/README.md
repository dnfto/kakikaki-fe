# Japanese–Korean pilot dictionary

The pilot contains fourteen everyday terms reviewed for spelling, reading, part of speech, and contextual agreement between Japanese and Korean examples. The lookup table and SQLite pack keep the source records independent of the app's vocabulary and bookmark IDs.

| Source | Data | License |
| --- | --- | --- |
| Electronic Dictionary Research and Development Group, JMdict | Entry IDs, spelling, readings and simplified part-of-speech codes | [CC BY-SA 4.0](https://www.edrdg.org/edrdg/licence.html) |
| Korean Wiktionary contributors, via Kaikki/Wiktextract | Korean glosses | [CC BY-SA 4.0](https://foundation.wikimedia.org/wiki/Policy:Terms_of_Use) |
| Tatoeba contributors, identified by sentence ID and username in [pilot.json](pilot.json) | Direct Japanese–Korean sentence pairs | [CC BY 2.0 FR](https://tatoeba.org/en/downloads#sentence-pairs) |

The app groups these records for lookup and preserves the original example text and authors. For Wiktionary attribution and edit history, open the Japanese headword on [Korean Wiktionary](https://ko.wiktionary.org/). The SQLite data is available under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/), with the individual source terms above.

Build the immutable pilot version with `python3 tool/build_dictionary_pack.py --sqlite /tmp/jp-ko-pilot-v1.sqlite`.
