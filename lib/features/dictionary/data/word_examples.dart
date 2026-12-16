import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_content.dart';
import 'package:kakikaki/features/dictionary/data/offline_dictionary.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef _Head = ({String word, String reading, String pos});

String _kana(String text) => String.fromCharCodes(text
    .trim()
    .runes
    .map((rune) => rune >= 0x30a1 && rune <= 0x30f6 ? rune - 0x60 : rune));

_Head _head(Map entry) {
  final head = entry['jmdict'] as Map;
  return (
    word: head['word'] as String,
    reading: _kana(head['reading'] as String),
    pos: head['pos'] as String
  );
}

String _catalogPos(String pos) => switch (pos) {
      'adjective' => 'adj',
      'adverb' => 'adv',
      'pronoun' => 'pron',
      'expression' => 'phrase',
      _ => pos,
    };

/// A dictionary bookmark identifies a particular reading, even if the shared
/// vocabulary table has a different canonical reading for that spelling.
class WordExamples {
  static final _reviewed = _loadReviewed();
  static final _offline = OfflineDictionary();
  static const _timeout = Duration(seconds: 3);

  static Future<Map<_Head, List<dynamic>>> _loadReviewed() async {
    final raw =
        await rootBundle.loadString('assets/data/dictionary_examples.json');
    final result = <_Head, List<dynamic>>{};
    for (final item in (jsonDecode(raw) as Map<String, dynamic>).entries) {
      final parts = item.key.split('\t');
      if (parts.length != 3) continue;
      result[(word: parts[0], reading: _kana(parts[1]), pos: parts[2])] =
          item.value as List;
    }
    return result;
  }

  static Future<List<ExampleRow>> reviewed(Map<String, dynamic> entry) async =>
      dictionaryExampleRows(entry,
          reviewed: (await _reviewed)[_head(entry)] ?? const []);

  static ExampleRow? _match(Iterable<ExampleRow> entries, _Head key) {
    final matches = entries.where((row) {
      final other = _head(row);
      return other.word == key.word &&
          (key.pos.isEmpty || other.pos == key.pos) &&
          (key.reading.isEmpty || other.reading == key.reading);
    }).toList();
    return matches.length == 1 ? matches.single : null;
  }

  static Future<List<ExampleRow>> _catalog(
      SupabaseClient client, _Head key) async {
    try {
      final query = client
          .from('dictionary_lookup_entries')
          .select('entry')
          .eq('word', key.word);
      final rows = await (key.pos.isEmpty ? query : query.eq('pos', key.pos))
          .timeout(_timeout);
      final match =
          _match(rows.map((row) => row['entry']).whereType<ExampleRow>(), key);
      if (match == null) return const [];
      return await reviewed(match);
    } on Exception {
      // Optional lookup. A failed refresh must not hide the saved examples.
      return const [];
    }
  }

  static List<ExampleRow> _stored(Map<String, dynamic> row) => mergeExampleRows(
      (row['examples'] as List? ?? const []).whereType<ExampleRow>());

  static bool _sameWord(Map<String, dynamic> row, _Head key) =>
      row['word'] == key.word &&
      key.reading.isNotEmpty &&
      _kana(row['reading'] ?? '') == key.reading &&
      (row['pos'] as List? ?? const [])
          .any((p) => _catalogPos(p.toString()) == key.pos);

  /// Render the installed entry immediately. Only look beyond the pack if empty.
  static Future<List<ExampleRow>> forDictionary(
      Map<String, dynamic> entry) async {
    final local = await reviewed(entry);
    if (local.isNotEmpty) return local;
    final client = SupabaseUtils.getClientOrNull();
    if (client?.auth.currentSession == null) return local;
    return fromCatalog(client!, entry);
  }

  static Future<List<ExampleRow>> fromCatalog(
      SupabaseClient client, Map<String, dynamic> entry) async {
    final key = _head(entry);
    final catalog = await _catalog(client, key);
    if (catalog.isNotEmpty) return catalog;
    try {
      final row = await client
          .from('vocabulary')
          .select('word, reading, pos, examples')
          .eq('word', key.word)
          .maybeSingle()
          .timeout(_timeout);
      return row != null && _sameWord(row, key)
          ? _stored(row)
          : const <ExampleRow>[];
    } on Exception {
      return const [];
    }
  }

  static Future<List<ExampleRow>> forBookmark(SupabaseClient client,
      Map<String, dynamic> row, Map<String, dynamic>? snapshot) async {
    final pos = (row['pos'] as List?)?.firstOrNull?.toString() ?? '';
    final reading = _kana(row['reading'] ?? '');
    final key = snapshot != null
        ? _head(snapshot)
        : (
            word: row['word'] as String,
            reading: reading,
            // Without a reading only a unique spelling is safe.
            pos: reading.isEmpty || pos == 'etc' ? '' : _catalogPos(pos),
          );
    final stored =
        snapshot == null || _sameWord(row, key) ? _stored(row) : <ExampleRow>[];
    if (key.word.isEmpty) return stored;
    final local = snapshot == null
        ? dictionaryExampleRows(const {},
            reviewed: (await _reviewed)[key] ?? const [])
        : await reviewed(snapshot);
    var examples = local;
    try {
      final entry = _match(await _offline.entriesForWord(key.word), key);
      if (entry != null) {
        examples = mergeExampleRows([...await reviewed(entry), ...local]);
      }
    } on StateError {
      // SQLite is not registered on every Flutter host.
    } on Exception {
      // A missing or outdated pack can still use the server catalog.
    }
    if (examples.isEmpty) examples = await _catalog(client, key);
    // Newly reviewed examples supersede an older generated fallback.
    return mergeExampleRows([
      ...examples,
      for (final row in stored)
        if (examples.isEmpty ||
            row['source'] is! Map ||
            row['source']['name'] != 'AI')
          row,
    ]);
  }
}
