"""Validate and publish the revised, original mock-exam bank.

This release deliberately does not sample random distractors from a dictionary.
Question stems, distractors and explanatory rationales are authored together.
Inputs are editable, reviewed JSON; output is deterministic and independently
versioned so historical scores continue to refer to the same test content.
"""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
import gzip
import hashlib
import json
from pathlib import Path
import random
import re
import unicodedata

ROOT = Path(__file__).resolve().parents[1]
RELEASE = ROOT / "supabase/learning"
CURATED = RELEASE / "curated"
VERSION = 2
NAME = f"mock-exams-v{VERSION}.json"
LEVELS = ("N5", "N4", "N3", "N2", "N1", "CSAT_JAPANESE")
SKILLS = ("vocabulary", "grammar", "reading")
FILE_NAMES = ("jlpt-n5-n4.json", "jlpt-n3-n2-n1.json", "csat-japanese.json")
NOTICE = {
    "kind": "original practice questions",
    "jlpt_reference": "https://www.jlpt.jp/e/guideline/testsections.html",
    "csat_reference": "https://www.suneung.re.kr/",
    "official_exam_questions_included": False,
    "audio_included": False,
}
TRANSLATION_DRILL = re.compile(
    r"この文の意味に最も近い(?:韓国語|英語)|次の説明に対応する韓国語の単語|"
    r"説明に対応する文型を選んでください"
)


def normalized(text: str) -> str:
    return re.sub(r"\s+", "", unicodedata.normalize("NFKC", text)).casefold()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def balanced_options(exam, rng):
    """Balance positions without changing the authored distractors or answer."""
    n = 5 if exam["level"] == "CSAT_JAPANESE" else 4
    positions = [i % n for i in range(len(exam["questions"]))]
    rng.shuffle(positions)
    for question, position in zip(exam["questions"], positions):
        choices = question["options"]
        correct = choices[question["correctOption"]]
        distractors = [choice for choice in choices if choice != correct]
        rng.shuffle(distractors)
        distractors.insert(position, correct)
        question["options"] = distractors
        question["correctOption"] = position


def build():
    exams = []
    seen = set()
    stems = set()
    reading_stems = set()
    reports = defaultdict(lambda: {"rounds": 0, "questions": 0, "skills": Counter(),
                                    "formats": Counter(), "answer_positions": Counter(),
                                    "reading_passage_chars": []})
    for filename in FILE_NAMES:
        raw = json.loads((CURATED / filename).read_text())
        require(isinstance(raw, list), filename)
        for exam in raw:
            level = exam["level"]
            require(level in LEVELS, f"unknown level: {level}")
            csat = level == "CSAT_JAPANESE"
            # Old bundled CSAT round 1 stays intact. All revised sets have a
            # separate ID range, including the new 30-item CSAT sets.
            round_id = exam["round"] + 999 if csat and exam["round"] < 1000 else exam["round"]
            ident = (level, round_id)
            require(isinstance(round_id, int) and round_id > 1000 and ident not in seen, f"duplicate/legacy: {ident}")
            seen.add(ident)
            questions = exam["questions"]
            require(len(questions) == (30 if csat else 25), f"{ident}: wrong question count")
            counts = Counter(q["skill"] for q in questions)
            require(set(counts) == set(SKILLS), f"{ident}: missing skill")
            require(min(counts.values()) >= 5, f"{ident}: unbalanced skills {counts}")
            if not csat:
                require(counts == {"vocabulary": 8, "grammar": 9, "reading": 8}, f"{ident}: {counts}")
            for i, q in enumerate(questions, 1):
                where = f"{ident} Q{i}"
                prompt, passage = q["prompt"], q.get("passage") or ""
                choices, answer = q["options"], q["correctOption"]
                require("\\n" not in prompt and "\\n" not in passage, f"{where}: escaped newlines")
                if level == "N1":
                    require(q.get("format") not in {"orthography", "write"},
                            f"{where}: N1 orthography is not an official item type")
                require(isinstance(prompt, str) and prompt.strip(), f"{where}: empty prompt")
                require(isinstance(passage, str), f"{where}: non-text passage")
                require(len(choices) == (5 if csat else 4), f"{where}: option count")
                require(all(isinstance(c, str) and c.strip() for c in choices), f"{where}: empty option")
                require(len(set(map(normalized, choices))) == len(choices), f"{where}: duplicate option")
                require(isinstance(answer, int) and not isinstance(answer, bool) and 0 <= answer < len(choices), f"{where}: answer out of range")
                key = (normalized(prompt), normalized(passage), tuple(sorted(map(normalized, choices))))
                require(key not in stems, f"{where}: duplicate question")
                stems.add(key)
                require(not TRANSLATION_DRILL.search(prompt), f"{where}: old translation/definition drill")
                if q["skill"] == "reading":
                    require(len(passage.strip()) >= 12, f"{where}: missing/very short reading passage")
                    read_key = (normalized(prompt), normalized(passage))
                    require(read_key not in reading_stems, f"{where}: repeated reading prompt and text")
                    reading_stems.add(read_key)
                explanations = q["explanation"]
                require(all(isinstance(explanations.get(lang), str) and len(explanations[lang].strip()) >= 12
                            for lang in ("ko", "en", "ja")), f"{where}: missing/short rationale")
                require(len(set(explanations[lang].strip() for lang in ("ko", "en", "ja"))) == 3,
                        f"{where}: repeated locale explanation")
                require("source" not in q, f"{where}: curated pack must contain original content only")
                # Preserve author-supplied diagnostic type tags for audits, not UI.
                reports[level]["formats"][q.get("format") or q["skill"]] += 1
                if q["skill"] == "reading":
                    reports[level]["reading_passage_chars"].append(len(passage))
            exam["round"] = round_id
            # Shuffle only answer positions; don't synthesize new choices.
            balanced_options(exam, random.Random(f"kakikaki-v2:{level}:{round_id}"))
            report = reports[level]
            report["rounds"] += 1
            report["questions"] += len(questions)
            report["skills"].update(counts)
            report["answer_positions"].update(str(q["correctOption"] + 1) for q in questions)
            exams.append(exam)
    require(set(reports) == set(LEVELS), "missing level")
    require(all(reports[level]["rounds"] >= 4 for level in LEVELS), "fewer than four rounds at a level")
    for level, report in reports.items():
        lengths = report["reading_passage_chars"]
        report["reading_passage_chars"] = {
            "min": min(lengths), "median": sorted(lengths)[len(lengths)//2], "max": max(lengths)
        }
    exams.sort(key=lambda x: (LEVELS.index(x["level"]), x["round"]))
    root = {"version": VERSION, "kind": "curated-original", "notice": NOTICE, "exams": exams}
    return root, dict(reports)


def encoded(root):
    return (json.dumps(root, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8")


def manifest_entry(data):
    return {"sha256": hashlib.sha256(data).hexdigest(), "bytes": len(data)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--release", action="store_true", help="Save a new immutable compressed release and manifest")
    parser.add_argument("--rebuild", action="store_true", help="Verify and restore the published snapshot instead of authoring inputs")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    manifest_path = RELEASE / "manifest.json"
    manifest = json.loads(manifest_path.read_text())
    if args.rebuild:
        require(not args.release, "choose one mode")
        data = gzip.decompress((RELEASE / (NAME + ".gz")).read_bytes())
        require(manifest_entry(data) == manifest[NAME], "snapshot checksum mismatch")
    else:
        root, reports = build()
        data = encoded(root)
        report_text = json.dumps(reports, ensure_ascii=False, indent=2) + "\n"
        (args.output / "mock-exams-v2-quality.json").write_text(report_text)
        print(report_text)
        if args.release:
            previous = manifest.get(NAME)
            current = manifest_entry(data)
            require(previous is None or previous == current,
                    "published content changed: create a new version and fresh round IDs")
            (RELEASE / (NAME + ".gz")).write_bytes(gzip.compress(data, mtime=0))
            (RELEASE / "mock-exams-v2-quality.json").write_text(report_text)
            manifest[NAME] = current
            manifest_path.write_text(json.dumps(manifest, indent=2) + "\n")
    (args.output / NAME).write_bytes(data)
    print(NAME, manifest_entry(data))


if __name__ == "__main__":
    main()
