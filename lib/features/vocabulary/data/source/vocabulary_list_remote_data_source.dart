import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' show ClientException;
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_entry.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class VocabularyListRemoteDataSource {
  const VocabularyListRemoteDataSource();

  static const _pageSize = 250;
  static const _batchSize = 40;
  static ({String userId, List<VocabularyEntry> entries})? _bookmarkSnapshot;
  static int _bookmarkRevision = 0;

  static List<VocabularyEntry>? cachedBookmarksFor(String userId) {
    final snapshot = _bookmarkSnapshot;
    if (snapshot?.userId != userId ||
        SupabaseUtils.getClientOrNull()?.auth.currentUser?.id != userId) {
      return null;
    }
    return snapshot?.entries;
  }

  static void invalidateBookmarksFor(String userId) {
    _bookmarkRevision++;
    if (_bookmarkSnapshot?.userId == userId) _bookmarkSnapshot = null;
  }

  Future<List<VocabularyEntry>> fetchBookmarkedEntries() async {
    final client = SupabaseUtils.getClientOrNull();
    final userId = client?.auth.currentUser?.id;
    if (client == null || userId == null) {
      throw StateError('Sign-in required');
    }
    final List<VocabularyEntry> entries;
    try {
      entries = await fetchBookmarks(client, userId)
          .timeout(const Duration(seconds: 12));
    } catch (error) {
      if (error is TimeoutException ||
          error is SocketException ||
          error is ClientException) {
        final snapshot = cachedBookmarksFor(userId);
        if (snapshot != null) return snapshot;
      }
      rethrow;
    }
    if (client.auth.currentUser?.id != userId) {
      throw StateError('Bookmark account changed');
    }
    return entries;
  }

  Future<List<VocabularyEntry>> fetchBookmarks(
    SupabaseClient client,
    String userId, {
    bool wordsOnly = false,
  }) async {
    final revision = _bookmarkRevision;
    var bookmarkQuery = client
        .from('user_recommendations')
        .select('word_id, grammar_id, created_at')
        .eq('user_id', userId)
        .eq('is_bookmarked', true);
    if (wordsOnly) bookmarkQuery = bookmarkQuery.eq('item_type', 'word');
    final orderedBookmarks = bookmarkQuery
        .order('created_at', ascending: false)
        .order('id', ascending: false);

    final wordIds = <int>{};
    final grammarIds = <int>{};

    for (var offset = 0;; offset += _pageSize) {
      final page = await orderedBookmarks.range(offset, offset + _pageSize - 1);
      for (final rec in page) {
        if (rec['word_id'] case final int word) wordIds.add(word);
        if (rec['grammar_id'] case final int grammar) grammarIds.add(grammar);
      }
      if (page.length < _pageSize) break;
    }

    final futures = await Future.wait([
      _fetchBatches(
        wordIds,
        (ids) => client
            .from('vocabulary')
            .select('id, word, reading, ruby, pos, meanings, examples, level')
            .inFilter('id', ids),
      ),
      _fetchBatches(
        grammarIds,
        (ids) => client
            .from('grammar')
            .select('id, title, reading, ruby, level, meaning, examples')
            .inFilter('id', ids),
      ),
    ]);

    final vocabItems = futures[0];
    final grammarItems = futures[1];

    final vocabWords =
        vocabItems.map((item) => item['word'] as String).toList();

    final grammarTitles =
        grammarItems.map((item) => item['title'] as String).toList();

    final studyFutures = await Future.wait([
      _fetchBatches(
        vocabWords,
        (words) => client
            .from('study_items')
            .select('id, folder_id, word, dictionary_entry')
            .eq('user_id', userId)
            .eq('type', 'word')
            .inFilter('word', words),
      ),
      _fetchBatches(
        grammarTitles,
        (titles) => client
            .from('study_items')
            .select('id, folder_id, word')
            .eq('user_id', userId)
            .eq('type', 'grammar')
            .inFilter('word', titles),
      ),
    ]);

    final vocabStudyItems = studyFutures[0];
    final grammarStudyItems = studyFutures[1];

    final vocabStudyMap = {
      for (final item in vocabStudyItems)
        item['word']: {
          'id': item['id']?.toString(),
          'folder_id': item['folder_id']?.toString(),
          'dictionary_entry': item['dictionary_entry'],
        }
    };

    final grammarStudyMap = {
      for (final item in grammarStudyItems)
        item['word']: {
          'id': item['id']?.toString(),
          'folder_id': item['folder_id']?.toString(),
        }
    };

    final vocabList = vocabItems.map<VocabularyEntry>((item) {
      final word = item['word'] as String?;
      final studyItem = word != null ? vocabStudyMap[word] : null;

      final vocabulary = VocabularyEntry.fromVocabJson({
        ...item,
        'study_item_id': studyItem?['id'],
        'folder_id': studyItem?['folder_id']
      }, 'word');
      final dictionaryEntry = studyItem?['dictionary_entry'];
      if (dictionaryEntry is Map<String, dynamic>) {
        return VocabularyEntry.fromDictionaryJson(
          dictionaryEntry,
          id: vocabulary.id,
          level: vocabulary.level,
          studyItemId: vocabulary.studyItemId,
          folderId: vocabulary.folderId,
        );
      }
      return vocabulary;
    }).toList();

    final grammarList = grammarItems.map<VocabularyEntry>((item) {
      final title = item['title'] as String?;
      final studyItem = title != null ? grammarStudyMap[title] : null;

      return VocabularyEntry.fromGrammarJson({
        ...item,
        'study_item_id': studyItem?['id'],
        'folder_id': studyItem?['folder_id']
      }, 'grammar');
    }).toList();

    if (wordsOnly) {
      final byId = {for (final word in vocabList) word.id: word};
      return [
        for (final id in wordIds)
          if (byId[id] case final word?) word,
      ];
    }
    final all = [...vocabList, ...grammarList];
    if (client.auth.currentUser?.id == userId &&
        revision == _bookmarkRevision) {
      _bookmarkSnapshot = (userId: userId, entries: List.unmodifiable(all));
    }
    return all;
  }

  Future<List<Map<String, dynamic>>> _fetchBatches<T>(
    Iterable<T> values,
    Future<List<Map<String, dynamic>>> Function(List<T>) fetch,
  ) async {
    final list = values.toList(growable: false);
    final rows = <Map<String, dynamic>>[];
    for (var offset = 0; offset < list.length; offset += _batchSize) {
      rows.addAll(await fetch(list.skip(offset).take(_batchSize).toList()));
    }
    return rows;
  }
}
