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

List<Map<String, dynamic>> dictionaryExampleRows(Map<String, dynamic> entry) {
  final pairs = <Object?, Map<String, dynamic>>{};
  for (final pair in [
    entry['tatoeba'],
    ...?entry['tatoeba_examples'] as List?
  ]) {
    if (pair is! Map || pair['ja'] is! Map || pair['ja']['text'] is! String) {
      continue;
    }
    final id = pair['ja']['id'];
    pairs[id] = {...?pairs[id], ...Map<String, dynamic>.from(pair)};
  }
  return [
    for (final pair in pairs.values)
      {
        'jp': pair['ja']['text'],
        'ko': pair['ko']?['text'] ?? '',
        'en': pair['en']?['text'] ?? '',
        'source': {'name': 'Tatoeba', ...pair},
      }
  ];
}
