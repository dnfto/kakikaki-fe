import 'dart:convert';

import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_content.dart';

/// Matches the folding and ranking in the server search_dictionary RPC.
class DictionarySearchIndex {
  DictionarySearchIndex(Iterable<String> entries,
      {Map<String, String> legacyLevels = const {}})
      : _entries = entries
            .map((json) => _SearchEntry(json, legacyLevels))
            .toList(growable: false);

  final List<_SearchEntry> _entries;

  List<Map<String, dynamic>> entriesContaining(String kanji) => [
        for (final entry in _entries)
          if (entry.keys.first.contains(kanji)) entry.toJson(),
      ];

  List<Map<String, dynamic>> search(String query,
      {required int offset, required int limit, JLPTLevel? level}) {
    final term = _searchKey(query);
    final exact = <_SearchEntry>[];
    final prefixes = <_SearchEntry>[];
    final substrings = <_SearchEntry>[];
    final definitions = <_SearchEntry>[];
    for (final entry in _entries) {
      if (level != null && entry.level != level) continue;
      if (term.isEmpty || entry.keys.contains(term)) {
        exact.add(entry);
      } else if (entry.keys.any((key) => key.startsWith(term))) {
        prefixes.add(entry);
      } else if (entry.keys.any((key) => key.contains(term))) {
        substrings.add(entry);
      } else if (entry.definitions.any((key) => key.contains(term))) {
        definitions.add(entry);
      }
    }
    return [...exact, ...prefixes, ...substrings, ...definitions]
        .skip(offset)
        .take(limit)
        .map((entry) => entry.toJson())
        .toList();
  }
}

class _SearchEntry {
  _SearchEntry(this.json, Map<String, String> legacyLevels) {
    final entry = _decode(json);
    final jmdict = entry['jmdict'] as Map<String, dynamic>;
    final identity = [
      jmdict['id'],
      jmdict['word'],
      jmdict['reading'],
      jmdict['pos'],
    ].join('\t');
    level = JLPTLevel.fromString(
        entry['jlpt'] as String? ?? legacyLevels[identity] ?? '');
    keys = [
      _searchKey(jmdict['word'] as String),
      _searchKey(jmdict['reading'] as String),
      _searchKey(dictionaryMeaning(entry)),
      for (final term in (entry['krdict'] as List? ?? const []))
        if (term is Map && term['ko'] is String)
          _searchKey(term['ko'] as String),
      for (final term in (entry['english'] as List? ?? const []))
        if (term is String) _searchKey(term),
    ];
    definitions = [
      for (final term in (entry['krdict'] as List? ?? const []))
        if (term is Map && term['definition'] is String)
          _searchKey(term['definition'] as String)
    ];
  }

  final String json;
  late final JLPTLevel level;
  late final List<String> keys;
  late final List<String> definitions;

  Map<String, dynamic> toJson() {
    final entry = _decode(json);
    if (level != JLPTLevel.etc) {
      entry.putIfAbsent('jlpt', () => level.nameString);
    }
    return entry;
  }
}

Map<String, dynamic> _decode(String json) =>
    jsonDecode(json) as Map<String, dynamic>;

String _searchKey(String value) {
  return String.fromCharCodes(value.trim().toLowerCase().runes.map((rune) {
    final isKatakana =
        (rune >= 0x30a1 && rune <= 0x30f6) || rune == 0x30fd || rune == 0x30fe;
    return isKatakana ? rune - 0x60 : rune;
  }));
}
