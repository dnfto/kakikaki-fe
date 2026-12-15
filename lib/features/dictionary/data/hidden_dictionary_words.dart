import 'dart:convert';

import 'package:kakikaki/features/dictionary/data/dictionary_lookup.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps visibility preferences with the account on this device.
class HiddenDictionaryWords {
  HiddenDictionaryWords(String? memberId)
      : _key = 'dictionary.hidden_words.${memberId ?? 'signed-out'}';

  final String _key;

  Future<Map<DictionaryBookmarkKey, Map<String, dynamic>>> load() async {
    final preferences = await SharedPreferences.getInstance();
    final result = <DictionaryBookmarkKey, Map<String, dynamic>>{};
    for (final encoded in preferences.getStringList(_key) ?? const <String>[]) {
      try {
        final entry = jsonDecode(encoded);
        if (entry is! Map<String, dynamic>) continue;
        final headword = entry['jmdict'];
        if (headword is! Map<String, dynamic> ||
            (entry['wiktionary'] is! Map<String, dynamic> &&
                entry['krdict'] is! List) ||
            headword['word'] is! String ||
            headword['reading'] is! String ||
            headword['pos'] is! String) {
          continue;
        }
        result[dictionaryBookmarkKey(headword)] = entry;
      } on FormatException {
        continue;
      }
    }
    return result;
  }

  Future<void> save(
    Map<DictionaryBookmarkKey, Map<String, dynamic>> entries,
  ) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setStringList(
      _key,
      [
        for (final item in entries.entries)
          jsonEncode({
            'jmdict': {
              'word': item.key.word,
              'reading': item.key.reading,
              'pos': item.key.pos,
            },
            if (item.value['wiktionary'] != null)
              'wiktionary': item.value['wiktionary'],
            if (item.value['krdict'] != null) 'krdict': item.value['krdict'],
            if (item.value['jlpt'] case final String level) 'jlpt': level,
          }),
      ],
    );
    if (!saved) throw StateError('Unable to save hidden dictionary words.');
  }
}
