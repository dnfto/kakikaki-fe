/// The original Wiktionary fields remain intact; KRDict translations are
/// independent sourced records, not mislabelled Wiktionary definitions.
String dictionaryMeaning(Map<String, dynamic> entry) {
  final wiki = (entry['wiktionary']?['gloss'] ?? '').toString().trim();
  final translations = <String>{
    for (final item in (entry['krdict'] as List? ?? const []))
      if (item is Map && item['ko'] is String) item['ko'] as String,
  };
  return [
    if (wiki.isNotEmpty) wiki,
    ...translations.where((s) => !wiki.contains(s))
  ].join(' / ');
}

typedef ExampleRow = Map<String, dynamic>;

String _text(Object? value) => value is String ? value.trim() : '';

/// Preserve the original source and fill missing translations on duplicates.
/// Ruby is presentation markup, not part of the identity of a sentence.
List<ExampleRow> mergeExampleRows(Iterable<ExampleRow> rows) {
  final unique = <String, ExampleRow>{};
  final ruby = RegExp(r'\[([^\]]+)\]\([^)]+\)');
  for (final row in rows) {
    final jp = _text(row['jp']);
    if (jp.isEmpty) continue;
    final key = jp.replaceAllMapped(ruby, (match) => match[1]!);
    final saved = unique.putIfAbsent(key, () => {...row, 'jp': jp});
    for (final lang in ['ko', 'en']) {
      if (_text(saved[lang]).isEmpty) saved[lang] = _text(row[lang]);
    }
  }
  return unique.values.toList();
}

List<ExampleRow> dictionaryExampleRows(Map<String, dynamic> entry,
    {List<dynamic> reviewed = const []}) {
  final pairs = <Object, ExampleRow>{};
  for (final pair in [
    entry['tatoeba'],
    if (entry['tatoeba_examples'] is List) ...entry['tatoeba_examples'] as List,
    ...reviewed,
  ]) {
    if (pair is! Map || pair['ja'] is! Map) continue;
    final text = _text(pair['ja']['text']);
    if (text.isEmpty) continue;
    final id = pair['ja']['id'] ?? text;
    pairs[id] = {...?pairs[id], ...Map<String, dynamic>.from(pair)};
  }
  final curated = mergeExampleRows([
    for (final pair in pairs.values)
      {
        'jp': pair['ja']['text'],
        for (final lang in ['ko', 'en'])
          lang: pair[lang] is Map ? _text(pair[lang]['text']) : '',
        'source': {'name': 'Tatoeba', ...pair},
      }
  ]);
  if (curated.isNotEmpty || entry['generated_examples'] is! List) {
    return curated;
  }
  return mergeExampleRows(
      (entry['generated_examples'] as List).whereType<ExampleRow>());
}
