"""Publish category-specific downloads without modifying the released v2 bank.

Every category object is an exact subset of the immutable full release:
the round IDs, question order, options, answer positions and explanations
are preserved. The full snapshot and existing manifest entries never change.
"""
from __future__ import annotations

import argparse
from collections import Counter
import gzip
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RELEASE = ROOT / "supabase" / "learning"
FULL_NAME = "mock-exams-v2.json"
CATEGORIES = {
    "N1": "n1",
    "N2": "n2",
    "N3": "n3",
    "N4": "n4",
    "N5": "n5",
    "CSAT_JAPANESE": "csat",
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def manifest_entry(data: bytes) -> dict:
    return {"sha256": hashlib.sha256(data).hexdigest(), "bytes": len(data)}


def split(full_data: bytes) -> dict[str, bytes]:
    full = json.loads(full_data)
    require(full.get("version") == 2 and full.get("kind") == "curated-original",
            "expected the immutable v2 curated exam pack")
    require(isinstance(full.get("notice"), dict), "missing release notice")
    require("category" not in full, "expected the full pack, not a category")
    require(isinstance(full.get("exams"), list), "missing exams")

    counts = Counter()
    identities = set()
    for exam in full["exams"]:
        level, round_id = exam["level"], exam["round"]
        require(level in CATEGORIES, f"unexpected category {level}")
        require(type(round_id) is int and round_id > 1000,
                f"invalid revised round {level}/{round_id}")
        require((level, round_id) not in identities, f"duplicate exam {level}/{round_id}")
        identities.add((level, round_id))
        require(len(exam["questions"]) == (30 if level == "CSAT_JAPANESE" else 25),
                f"wrong question count for {level}/{round_id}")
        counts[level] += 1
    require(set(counts) == set(CATEGORIES) and all(n >= 4 for n in counts.values()),
            "incomplete category coverage")

    category_files = {}
    recovered = {}
    for category, suffix in CATEGORIES.items():
        name = f"mock-exams-v2-{suffix}.json"
        exams = [e for e in full["exams"] if e["level"] == category]
        category_pack = {**full, "category": category, "exams": exams}
        data = (json.dumps(category_pack, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8")
        decoded = json.loads(data)
        require(decoded["notice"] == full["notice"], f"notice mismatch for {category}")
        for exam in decoded["exams"]:
            recovered[(exam["level"], exam["round"])] = exam
        category_files[name] = data

    expected = {(e["level"], e["round"]): e for e in full["exams"]}
    require(recovered == expected, "split packs do not reproduce the released exams")
    return category_files


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--release", action="store_true",
                       help="publish new category snapshots and manifest entries (never modify existing ones)")
    modes.add_argument("--rebuild", action="store_true",
                       help="verify published category snapshots and hashes against a fresh split")
    args = parser.parse_args()

    manifest_path = RELEASE / "manifest.json"
    manifest = json.loads(manifest_path.read_text())
    full_bytes = gzip.decompress((RELEASE / f"{FULL_NAME}.gz").read_bytes())
    require(manifest_entry(full_bytes) == manifest[FULL_NAME],
            "full release checksum mismatch")
    files = split(full_bytes)

    # Validate every file before changing any release snapshot. Existing files
    # and manifest entries are immutable, including when this command is rerun.
    for name, data in files.items():
        current = manifest_entry(data)
        previous = manifest.get(name)
        snapshot = RELEASE / f"{name}.gz"
        if previous is not None:
            require(previous == current, f"published category content changed: {name}")
        if snapshot.exists():
            require(gzip.decompress(snapshot.read_bytes()) == data,
                    f"published category snapshot changed: {name}")
        if args.rebuild:
            require(previous == current and snapshot.exists(),
                    f"missing published category snapshot or manifest entry: {name}")

    args.output.mkdir(parents=True, exist_ok=True)
    for name, data in files.items():
        (args.output / name).write_bytes(data)
        if args.release:
            snapshot = RELEASE / f"{name}.gz"
            if not snapshot.exists():
                snapshot.write_bytes(gzip.compress(data, mtime=0))
            manifest[name] = manifest_entry(data)
        category = json.loads(data)
        print(f"{name}: {len(category['exams'])} rounds, "
              f"{sum(len(e['questions']) for e in category['exams'])} questions, "
              f"{manifest_entry(data)['bytes']} bytes, SHA-256 {manifest_entry(data)['sha256']}")
    if args.release:
        manifest_path.write_text(json.dumps(manifest, indent=2) + "\n")


if __name__ == "__main__":
    main()
