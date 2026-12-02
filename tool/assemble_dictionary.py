"""Assemble the Japanese–Korean pack from the three reviewed sources."""

import argparse
import bz2
from collections import defaultdict
from contextlib import contextmanager
import gzip
import json
from pathlib import Path
import re
from urllib.request import urlopen
import xml.etree.ElementTree as ET

from build_dictionary_pack import SOURCE, build_sql, build_sqlite

JMDICT = "https://www.edrdg.org/pub/Nihongo/JMdict.gz"
WIKTIONARY = "https://kaikki.org/kowiktionary/raw-wiktextract-data.jsonl.gz"
TATOEBA = "https://downloads.tatoeba.org/exports/per_language/"
JAPANESE = re.compile(r"[\u3041-\u309f\u30a1-\u30ff\u3400-\u9fff々〇]+")
KANA = re.compile(r"[ぁ-ゖー]+")

# Only POS categories whose definitions align between the two sources.
POS = {
    "noun (common) (futsuumeishi)": "noun",
    "proper noun": "name",
    "adverb (fukushi)": "adv",
    "adverb taking the 'to' particle": "adv",
    "adjective (keiyoushi)": "adj",
    "adjectival nouns or quasi-adjectives (keiyodoshi)": "adj",
    "pre-noun adjectival (rentaishi)": "adj",
    "interjection (kandoushi)": "intj",
    "conjunction": "conj",
    "particle": "particle",
    "pronoun": "pron",
    "prefix": "prefix",
    "suffix": "suffix",
    "counter": "counter",
    "expressions (phrases, clauses, etc.)": "phrase",
    "numeric": "num",
}


def jmdict_pos(value):
    if value.startswith(("Godan verb", "Ichidan verb", "Nidan verb", "Yodan verb",
                         "suru verb", "Kuru verb", "irregular nu verb",
                         "irregular ru verb", "Zuru verb")):
        return "verb"
    return POS.get(value)


def hiragana(value):
    return "".join(chr(ord(c) - 0x60) if "ァ" <= c <= "ヶ" else c for c in value)


@contextmanager
def source_stream(source, decompress):
    with urlopen(source, timeout=60) as response, decompress(response) as stream:
        yield stream


def gzip_stream(response):
    return gzip.GzipFile(fileobj=response)


def wiki_entries(cache):
    if cache is not None:
        with cache.open("rb") as stream:
            return read_wiki(stream)
    with source_stream(WIKTIONARY, gzip_stream) as stream:
        return read_wiki(stream)


def read_wiki(stream):
    entries = defaultdict(list)
    for line in stream:
        row = json.loads(line)
        word = row.get("word", "")
        if row.get("lang_code") == "ja" and JAPANESE.fullmatch(word):
            entries[word].append(row)
    return entries


def read_jmdict(words, cache):
    matches = defaultdict(set)
    if cache is not None:
        with gzip.open(cache) as stream:
            return index_jmdict(stream, words, matches)
    with source_stream(JMDICT, gzip_stream) as stream:
        return index_jmdict(stream, words, matches)


def index_jmdict(stream, words, matches):
    events = ET.iterparse(stream, events=("start", "end"))
    _, root = next(events)
    for event, node in events:
        if event != "end" or node.tag != "entry":
            continue
        spellings = {form.text for form in node.findall("./k_ele/keb")}
        readings = [
            (read.text, set(r.text for r in form.findall("re_restr")),
             form.find("re_nokanji") is not None)
            for form in node.findall("r_ele")
            if (read := form.find("reb")) is not None
        ]
        targets = (spellings | {read for read, _, _ in readings}) & words
        if targets:
            entry_id = int(node.findtext("ent_seq"))
            inherited_pos = set()
            for sense in node.findall("sense"):
                pos = sense.findall("pos")
                if pos:
                    inherited_pos = {mapped for p in pos if (mapped := jmdict_pos(p.text))}
                limited_spellings = {s.text for s in sense.findall("stagk")}
                limited_readings = {s.text for s in sense.findall("stagr")}
                for word in targets:
                    for read, restricted, kana_only in readings:
                        if limited_readings and read not in limited_readings:
                            continue
                        if word in spellings and (kana_only
                                or (restricted and word not in restricted)
                                or (limited_spellings and word not in limited_spellings)):
                            continue
                        if word not in spellings and (read != word or limited_spellings):
                            continue
                        for kind in inherited_pos:
                            matches[word, kind].add((entry_id, hiragana(read)))
        root.remove(node)
    return matches


def written_reading(word, ruby):
    following = word
    result = ""
    for surface, reading in ruby:
        before, found, following = following.partition(surface)
        if not found:
            return None
        result += before + reading
    result = hiragana(result + following)
    return result if KANA.fullmatch(result) else None


def confirmed_readings(row):
    word = row["word"]
    reads = {
        read for form in row.get("forms", ())
        if form.get("form") == word and form.get("ruby")
        if (read := written_reading(word, form["ruby"]))
    }
    reads.update(
        read for sound in row.get("sounds", ())
        if (read := hiragana(sound.get("other") or "")) and KANA.fullmatch(read)
    )
    reads.update(
        hiragana(read) for sense in row.get("senses", ())
        for example in sense.get("examples", ())
        for surface, read in example.get("ruby", ())
        if surface == word and KANA.fullmatch(hiragana(read))
    )
    return reads


def select_entries(wiki, index):
    selected = {}
    for word, rows in wiki.items():
        for row in rows:
            pos = row.get("pos")
            candidates = index[word, pos]
            reads = confirmed_readings(row)
            if reads:
                candidates = {(entry, read) for entry, read in candidates if read in reads}
            if len(candidates) != 1:
                continue
            entry_id, reading = next(iter(candidates))
            senses = [
                sense for sense in row.get("senses", ())
                if any(re.search("[가-힣]", gloss) for gloss in sense.get("glosses", ()))
                and "form-of" not in sense.get("tags", ())
                and not sense.get("form_of")
            ]
            if not senses:
                continue
            key = (word, reading, pos)
            glosses, examples = selected.setdefault(key, (entry_id, [], []))[1:]
            for sense in senses:
                glosses.extend(g.strip() for g in sense["glosses"] if re.search("[가-힣]", g))
                examples.extend(
                    (example["text"].strip(), example["translation"].strip())
                    for example in sense.get("examples", ())
                    if example.get("text") and example.get("translation") and word in example["text"]
                )
    return selected


def tatoeba_examples(wanted):
    translated = []
    with source_stream(TATOEBA + "jpn/jpn-kor_links.tsv.bz2", bz2.BZ2File) as links:
        for line in links:
            left, right = map(int, line.split())
            translated.append((left, right))
    texts = []
    for index, lang in enumerate(("jpn", "kor")):
        ids = {pair[index] for pair in translated}
        snippets = {}
        with source_stream(TATOEBA + f"{lang}/{lang}_sentences_detailed.tsv.bz2", bz2.BZ2File) as rows:
            for line in rows:
                fields = line.decode().rstrip("\n").split("\t")
                if len(fields) < 4:
                    continue
                item = int(fields[0])
                sentence, author = fields[2].strip(), fields[3].strip()
                if item in ids and sentence in wanted[index] and author != "\\N" and author:
                    snippets[item] = {"id": item, "text": sentence, "author": author}
        texts.append(snippets)
    return {
        (left, right): {"ja": ja, "ko": ko}
        for left, right in translated
        if (ja := texts[0].get(left)) and (ko := texts[1].get(right))
    }


def entry_key(entry):
    data = entry["jmdict"]
    return data["word"], data["reading"], data["pos"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--wiki-jsonl", type=Path, help="Optional local Wiktextract snapshot")
    parser.add_argument("--jmdict-gz", type=Path, help="Optional local JMdict XML snapshot")
    parser.add_argument("--sqlite", required=True, type=Path)
    parser.add_argument("--migration", required=True, type=Path)
    args = parser.parse_args()
    if args.sqlite.exists() or args.migration.exists():
        parser.error("choose new output paths")
    wiki = wiki_entries(args.wiki_jsonl)
    selected = select_entries(wiki, read_jmdict(set(wiki), args.jmdict_gz))
    if not selected:
        raise SystemExit("No dictionary entries matched")
    reviewed = json.loads(SOURCE.with_name("reviewed_examples.json").read_text(encoding="utf-8"))
    wanted = [set(), set()]
    for _, _, examples in selected.values():
        for japanese, korean in examples:
            wanted[0].add(japanese)
            wanted[1].add(korean)
    for example in reviewed:
        wanted[0].add(example["ja"]["text"])
        wanted[1].add(example["ko"]["text"])
    by_id = tatoeba_examples(wanted)
    by_text = {(pair["ja"]["text"], pair["ko"]["text"]): pair for pair in by_id.values()}
    reviewed_pairs = {}
    for example in reviewed:
        japanese, korean = example["ja"], example["ko"]
        pair = by_id.get((japanese["id"], korean["id"]))
        if pair and pair["ja"]["text"] == japanese["text"] and pair["ko"]["text"] == korean["text"]:
            reviewed_pairs[example["word"], example["reading"], example["pos"]] = pair
    entries = {}
    for (word, reading, pos), (entry_id, glosses, wiki_examples) in selected.items():
        entry = {
            "jmdict": {"id": entry_id, "word": word, "reading": reading, "pos": pos},
            "wiktionary": {"page": word, "gloss": " / ".join(dict.fromkeys(glosses))},
        }
        pair = reviewed_pairs.get((word, reading, pos)) or next(
            (by_text[example] for example in wiki_examples if example in by_text), None
        )
        if pair:
            entry["tatoeba"] = pair
        entries[word, reading, pos] = entry
    for pilot in json.loads(SOURCE.read_text(encoding="utf-8"))["entries"]:
        entries[entry_key(pilot)] = pilot
    release = [entries[key] for key in sorted(entries)]
    build_sqlite(release, 2, args.sqlite)
    build_sql(release, args.migration, version=2)
    print(f"{len(release)} entries, {sum('tatoeba' in e for e in release)} with verified examples")


if __name__ == "__main__":
    main()
