"""Extract JMdict newspaper frequency buckets for the reviewed pack entries."""

import argparse
from collections import defaultdict
import gzip
import hashlib
import json
from pathlib import Path
import re
import xml.etree.ElementTree as ET

from assemble_dictionary import JMDICT, hiragana
from build_dictionary_jlpt import BASE_SEED, dictionary_identity
from build_dictionary_pack import ROOT, SOURCE, read_seed_sql


def frequency_bucket(spelling):
    buckets = []
    for tag in spelling.findall('ke_pri'):
        match = re.fullmatch(r'nf(\d{2})', tag.text or '')
        if match:
            buckets.append(int(match[1]))
    return min(buckets, default=None)


def match_buckets(entries, stream):
    targets = defaultdict(set)
    for entry in entries:
        entry_id, reading, word = dictionary_identity(entry)
        targets[entry_id].add((word, reading))

    matches = {}
    events = ET.iterparse(stream, events=('start', 'end'))
    _, root = next(events)
    for event, node in events:
        if event != 'end' or node.tag != 'entry':
            continue
        entry_id = int(node.findtext('ent_seq'))
        for word, reading in targets.get(entry_id, ()):
            matching_spellings = [form for form in node.findall('k_ele')
                                  if form.findtext('keb') == word]
            if not matching_spellings:
                continue
            if not any(
                hiragana(form.findtext('reb', '')) == reading
                and form.find('re_nokanji') is None
                and (not (restricted := form.findall('re_restr'))
                     or word in {spelling.text for spelling in restricted})
                for form in node.findall('r_ele')
            ):
                continue
            bucket = frequency_bucket(matching_spellings[0])
            if bucket is not None:
                matches[f'{entry_id}\t{word}\t{reading}'] = bucket
        root.remove(node)
    return matches


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--jmdict-gz', type=Path, required=True,
                        help=f'Local snapshot from {JMDICT}')
    parser.add_argument('--output', type=Path,
                        default=ROOT / 'assets/data/jmdict_frequency.json')
    args = parser.parse_args()

    entries = read_seed_sql(BASE_SEED) + json.loads(SOURCE.read_text(encoding='utf-8'))['entries']
    with args.jmdict_gz.open('rb') as source:
        checksum = hashlib.file_digest(source, 'sha256').hexdigest()
    with gzip.open(args.jmdict_gz) as stream:
        matches = match_buckets(entries, stream)
    if not matches:
        raise ValueError('No newspaper frequency buckets matched the dictionary snapshot')

    metadata = {
        'source': JMDICT,
        'source_sha256': checksum,
        'attribution': 'JMdict, Electronic Dictionary Research and Development Group',
        'license': 'https://creativecommons.org/licenses/by-sa/4.0/',
        'changes': 'Extracted ke_pri nfNN fields for matching dictionary IDs, spellings and readings.',
    }
    header = json.dumps(metadata, indent=2)[:-2]
    ranks = ',\n'.join(f'    {json.dumps(key, ensure_ascii=False)}: {value}'
                       for key, value in sorted(matches.items()))
    args.output.write_text(f'{header},\n  "ranks": {{\n{ranks}\n  }}\n}}\n', encoding='utf-8')
    print(f'Extracted {len(matches):,} frequency buckets')


if __name__ == '__main__':
    main()
