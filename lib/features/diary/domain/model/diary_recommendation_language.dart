// Only render translations tagged for the selected language. Japanese examples
// are source text and remain available independently of the translation.
String diaryTranslation(Object? translations, String code) {
  if (translations is! Map || !const {'ko', 'en', 'ja'}.contains(code)) {
    return '';
  }
  final value = translations[code];
  return value is String ? value.trim() : '';
}

List<Map<String, dynamic>> diaryExamples(Object? raw, String code) {
  if (raw is! List) return const [];
  final examples = raw.whereType<Map<String, dynamic>>().toList();
  if (code != 'ja') {
    final index = examples.indexWhere((example) =>
        example['jp'] is String &&
        (example['jp'] as String).trim().isNotEmpty &&
        diaryTranslation(example, code).isNotEmpty);
    if (index > 0) examples.insert(0, examples.removeAt(index));
  }
  return examples;
}
