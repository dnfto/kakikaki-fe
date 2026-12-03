"""Build the app's compressed KanjiVG stroke database."""

import argparse
import gzip
import hashlib
from pathlib import Path
import re
import sqlite3
from tempfile import TemporaryDirectory
import unicodedata
from xml.etree import ElementTree
import zipfile


RELEASE_SHA256 = "b5df6cd2bc249dd49b8041eb99e38ba9f8dc6b9ea57962a80084b4a315d1a7fc"
SVG = "{http://www.w3.org/2000/svg}"


def stroke_rows(archive):
    for name in sorted(archive.namelist()):
        match = re.fullmatch(r"kanji/([0-9a-f]{5,6})\.svg", name)
        if match is None:
            continue
        character = chr(int(match.group(1), 16))
        if character not in "〇々" and not unicodedata.name(character, "").startswith(
            ("CJK UNIFIED IDEOGRAPH", "CJK COMPATIBILITY IDEOGRAPH")
        ):
            continue

        original = ElementTree.fromstring(archive.read(name))
        strokes = ElementTree.Element("svg", viewBox=original.attrib["viewBox"])
        for path in original.iter(SVG + "path"):
            identifier = path.get("id", "")
            if re.search(r"-s\d+$", identifier) and path.get("d"):
                ElementTree.SubElement(strokes, "path", id=identifier, d=path.attrib["d"])
        if not len(strokes):
            continue
        for label in original.iter(SVG + "text"):
            attributes = {key: label.attrib[key] for key in ("transform", "x", "y")
                          if key in label.attrib}
            ElementTree.SubElement(strokes, "text", attributes).text = label.text

        yield character, gzip.compress(ElementTree.tostring(strokes), mtime=0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--output", type=Path, default=Path("assets/data/kanji.db"))
    args = parser.parse_args()
    with args.archive.open("rb") as release:
        if hashlib.file_digest(release, "sha256").hexdigest() != RELEASE_SHA256:
            parser.error("Expected the official KanjiVG r20260714 main ZIP")

    args.output.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=args.output.parent) as temp:
        database = Path(temp, "kanji.db")
        with zipfile.ZipFile(args.archive) as archive, sqlite3.connect(database) as db:
            db.execute("PRAGMA user_version = 1")
            db.execute("CREATE TABLE kanji_data (character TEXT PRIMARY KEY, svg_data BLOB NOT NULL) WITHOUT ROWID")
            db.executemany("INSERT INTO kanji_data VALUES (?, ?)", stroke_rows(archive))
            if db.execute("SELECT count(*) FROM kanji_data").fetchone()[0] == 0:
                raise RuntimeError("No stroke data imported")
        database.replace(args.output)


if __name__ == "__main__":
    main()
