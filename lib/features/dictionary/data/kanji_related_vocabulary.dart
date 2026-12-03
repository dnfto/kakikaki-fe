import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_lookup.dart';
import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_entry.dart';

class KanjiRelatedWord {
  const KanjiRelatedWord._({
    required this.item,
    required this.bookmarkKey,
    required this.isBookmarked,
    required int? frequencyBucket,
  }) : _frequencyBucket = frequencyBucket;

  final VocabularyEntry item;
  final DictionaryBookmarkKey bookmarkKey;
  final bool isBookmarked;
  final int? _frequencyBucket;
}

class KanjiRelatedVocabulary {
  KanjiRelatedVocabulary([DictionaryLookup? lookup])
      : _lookup = lookup ?? DictionaryLookup();

  static const _bookmarkBatchSize = 50;
  static const _bookmarkTimeout = Duration(seconds: 2);
  static const _unknownBucket = 100;
  static final _frequencyBuckets = _loadFrequencyBuckets();

  final DictionaryLookup _lookup;

  Future<List<KanjiRelatedWord>> find(String kanji) async {
    if (kanji.runes.length != 1) return const [];
    final member = _lookup.memberId;
    final entries = await _lookup.relatedEntries(kanji);
    if (entries.isEmpty) return const [];

    final headwords = entries.map(
      (entry) => entry['jmdict'] as Map<String, dynamic>,
    );
    final keys = headwords.map(dictionaryBookmarkKey).toList(growable: false);
    final bookmarkStates = await _loadBookmarks(member, keys);
    final frequencyBuckets = await _frequencyBuckets;
    final stillSameMember = member != null && member == _lookup.memberId;
    final related = <KanjiRelatedWord>[];
    for (var index = 0; index < entries.length; index++) {
      final key = keys[index];
      final entry = entries[index];
      final identity =
          [entry['jmdict']['id'], key.word, key.reading].join('\t');
      related.add(KanjiRelatedWord._(
        item: VocabularyEntry.fromDictionaryJson(entry),
        bookmarkKey: key,
        isBookmarked: stillSameMember && bookmarkStates[key] == true,
        frequencyBucket: frequencyBuckets[identity],
      ));
    }
    return related..sort(_compareWords);
  }

  Future<Map<DictionaryBookmarkKey, bool>> _loadBookmarks(
    String? member,
    List<DictionaryBookmarkKey> keys,
  ) async {
    if (member == null || member != _lookup.memberId) return const {};
    final responses = await Future.wait([
      for (var start = 0; start < keys.length; start += _bookmarkBatchSize)
        _loadBookmarkBatch(keys.skip(start).take(_bookmarkBatchSize)),
    ]);
    if (member != _lookup.memberId) return const {};
    return {
      ..._lookup.cachedBookmarks(keys),
      for (final response in responses) ...response,
    };
  }

  Future<Map<DictionaryBookmarkKey, bool>> _loadBookmarkBatch(
    Iterable<DictionaryBookmarkKey> keys,
  ) async {
    try {
      return await _lookup.bookmarks(keys).timeout(_bookmarkTimeout);
    } catch (_) {
      // Dictionary content and the last known bookmark state remain usable
      // when the bookmark service is unreachable.
      return const {};
    }
  }

  static int _compareWords(KanjiRelatedWord first, KanjiRelatedWord second) {
    if (first.isBookmarked != second.isBookmarked) {
      return first.isBookmarked ? -1 : 1;
    }
    final frequency = (first._frequencyBucket ?? _unknownBucket)
        .compareTo(second._frequencyBucket ?? _unknownBucket);
    if (frequency != 0) return frequency;
    final level =
        _levelOrder(first.item.level).compareTo(_levelOrder(second.item.level));
    if (level != 0) return level;
    final reading = first.item.reading.compareTo(second.item.reading);
    if (reading != 0) return reading;
    final word = first.item.word.compareTo(second.item.word);
    if (word != 0) return word;
    return first.bookmarkKey.pos.compareTo(second.bookmarkKey.pos);
  }

  static int _levelOrder(JLPTLevel level) => switch (level) {
        JLPTLevel.n5 => 0,
        JLPTLevel.n4 => 1,
        JLPTLevel.n3 => 2,
        JLPTLevel.n2 => 3,
        JLPTLevel.n1 => 4,
        JLPTLevel.etc => 5,
      };

  static Future<Map<String, int>> _loadFrequencyBuckets() async {
    final json =
        await rootBundle.loadString('assets/data/jmdict_frequency.json');
    final source = jsonDecode(json) as Map<String, dynamic>;
    return (source['ranks'] as Map<String, dynamic>).cast<String, int>();
  }
}
