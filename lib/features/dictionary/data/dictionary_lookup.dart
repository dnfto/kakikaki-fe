import 'dart:math';

import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_failure.dart';
import 'package:kakikaki/features/dictionary/data/offline_dictionary.dart';
import 'package:kakikaki/features/vocabulary/data/source/vocabulary_list_remote_data_source.dart';
import 'package:kakikaki/features/vocabulary/domain/enum/vocabulary_type.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef DictionaryBookmarkKey = ({String word, String reading, String pos});

DictionaryBookmarkKey dictionaryBookmarkKey(Map<String, dynamic> fields) => (
      word: fields['word'] as String,
      reading: fields['reading'] as String,
      pos: fields['pos'] as String,
    );

class DictionaryLookup {
  static final _offline = OfflineDictionary();
  static String? _bookmarkMemberId;
  static final _bookmarkStates = <DictionaryBookmarkKey, bool>{};

  OfflineDictionary get offline => _offline;

  String? get memberId =>
      SupabaseUtils.getClientOrNull()?.auth.currentSession?.user.id;

  Future<List<Map<String, dynamic>>> search(String query,
          {required JLPTLevel level, required int offset}) =>
      offline.search(query, level: level, offset: offset);

  Future<List<Map<String, dynamic>>> semanticSearch(
      String query, JLPTLevel level) async {
    final client = _memberClient();
    final response = await client.functions.invoke('dictionary-semantic',
        body: {
          'query': query,
          'level': level.nameString
        }).timeout(const Duration(seconds: 20));
    if (response.data is! Map || response.data['entries'] is! List) {
      throw DictionaryFailure.serverUnavailable;
    }
    return (response.data['entries'] as List).cast<Map<String, dynamic>>();
  }

  /// Lists installed entries for the diary picker across all JLPT levels.
  /// The cursor advances over the raw dictionary rows, including filtered rows.
  Future<({List<Map<String, dynamic>> entries, int? nextOffset})>
      diaryPeekEntries(
    String query, {
    int offset = 0,
    Set<DictionaryBookmarkKey> hiddenKeys = const {},
    Set<String>? cachedBookmarkedWords,
  }) async {
    final member = memberId;
    var cursor = max(0, offset);
    var canSyncBookmarks = member != null;
    var wordbook = cachedBookmarkedWords;
    while (true) {
      final rows = await offline.search(query, offset: cursor);
      final candidates = [
        for (final entry in rows)
          (
            entry: entry,
            key: dictionaryBookmarkKey(entry['jmdict'] as Map<String, dynamic>),
          ),
      ].where((item) => !hiddenKeys.contains(item.key)).toList();
      final keys = candidates.map((item) => item.key).toSet();
      var states = const <DictionaryBookmarkKey, bool>{};
      if (canSyncBookmarks && keys.isNotEmpty) {
        try {
          states = await bookmarks(keys);
        } catch (error) {
          final failure = DictionaryFailure.fromRequest(
            error,
            fallback: DictionaryFailure.bookmarkFailed,
          );
          if (failure != DictionaryFailure.connection) throw failure;
          canSyncBookmarks = false;
        }
      }
      if (canSyncBookmarks && states.length < keys.length && wordbook == null) {
        // Older packs may contain keys no longer present in the server catalog.
        try {
          final bookmarks = await const VocabularyListRemoteDataSource()
              .fetchBookmarkedEntries();
          wordbook = {
            for (final entry in bookmarks)
              if (entry.type == VocabularyType.word) entry.word,
          };
        } catch (error) {
          throw DictionaryFailure.fromRequest(error,
              fallback: DictionaryFailure.bookmarkFailed);
        }
      }
      if (memberId != member) throw DictionaryFailure.signInRequired;

      // On a connection failure, fall back to known bookmarks for this member.
      // A spelling from the wordbook is used only when the exact state isn't
      // available, since older wordbook rows may not retain catalog variants.
      final cached = member == null
          ? const <DictionaryBookmarkKey, bool>{}
          : cachedBookmarks(keys);
      final entries = <Map<String, dynamic>>[];
      var needsBookmarkSync = false;
      for (final item in candidates) {
        if (member == null) {
          entries.add(item.entry);
          continue;
        }
        final saved = cached[item.key];
        final fallback =
            saved == true ? true : wordbook?.contains(item.key.word) ?? saved;
        final bookmarked = states[item.key] ?? fallback;
        if (bookmarked == false) entries.add(item.entry);
        if (bookmarked == null) needsBookmarkSync = true;
      }
      if (entries.isEmpty && needsBookmarkSync) {
        throw DictionaryFailure.connection;
      }
      if (rows.length < OfflineDictionary.pageSize) {
        return (entries: entries, nextOffset: null);
      }
      cursor += rows.length;
      if (entries.isNotEmpty) return (entries: entries, nextOffset: cursor);
    }
  }

  Future<List<Map<String, dynamic>>> relatedEntries(String kanji) async {
    final installed = await offline.installedEntriesContaining(kanji);
    if (installed != null) return installed;

    final client = _memberClient();
    final entries = <Map<String, dynamic>>[];
    var offset = 0;
    List<dynamic> rows;
    do {
      rows = await client.rpc<List<dynamic>>('search_dictionary', params: {
        'p_query': kanji,
        'p_offset': offset,
      }).timeout(const Duration(seconds: 5));
      for (final row in rows) {
        final entry = row['entry'] as Map<String, dynamic>;
        final key =
            dictionaryBookmarkKey(entry['jmdict'] as Map<String, dynamic>);
        if (key.word.contains(kanji)) entries.add(entry);
      }
      offset += rows.length;
    } while (rows.length == OfflineDictionary.pageSize);
    return entries;
  }

  Future<List<Map<String, dynamic>>> randomEntries({int limit = 12}) async {
    if (limit <= 0) return const [];
    final installed = await offline.randomInstalledEntries(limit);
    if (installed != null) return installed;

    final client = _memberClient();
    final entries = client.from('dictionary_lookup_entries');
    final count = await entries.count().timeout(const Duration(seconds: 5));
    if (count == 0) return const [];
    final size = min(count, min(limit, OfflineDictionary.pageSize));
    final random = Random();
    final start = random.nextInt(count);
    final query = entries
        .select('entry')
        .order('word', ascending: true)
        .order('reading', ascending: true)
        .order('pos', ascending: true);
    var rows = await query
        .range(start, min(start + size, count) - 1)
        .timeout(const Duration(seconds: 5));
    final wrappedCount = start + size - count;
    if (wrappedCount > 0) {
      rows = [
        ...rows,
        ...await query
            .range(0, wrappedCount - 1)
            .timeout(const Duration(seconds: 5)),
      ];
    }
    return rows.map((row) => row['entry'] as Map<String, dynamic>).toList()
      ..shuffle(random);
  }

  Map<DictionaryBookmarkKey, bool> cachedBookmarks(
    Iterable<DictionaryBookmarkKey> entries,
  ) {
    if (memberId == null || memberId != _bookmarkMemberId) return const {};
    return {
      for (final key in entries)
        if (_bookmarkStates.containsKey(key)) key: _bookmarkStates[key]!,
    };
  }

  Future<Map<DictionaryBookmarkKey, bool>> bookmarks(
    Iterable<DictionaryBookmarkKey> entries,
  ) async {
    final client = _memberClient();
    final member = client.auth.currentSession!.user.id;
    final rows =
        await client.rpc<List<dynamic>>('dictionary_bookmark_states', params: {
      'p_entries': [
        for (final key in entries)
          {'word': key.word, 'reading': key.reading, 'pos': key.pos},
      ],
    }).timeout(const Duration(seconds: 10));
    final states = {
      for (final row in rows.cast<Map<String, dynamic>>())
        dictionaryBookmarkKey(row): row['is_bookmarked'] == true,
    };
    _rememberBookmarks(member, states);
    return states;
  }

  Future<bool> setBookmark(DictionaryBookmarkKey key, bool bookmarked) async {
    final client = _memberClient();
    final member = client.auth.currentSession!.user.id;
    try {
      final saved = await client.rpc<bool>('set_dictionary_bookmark', params: {
        'p_word': key.word,
        'p_reading': key.reading,
        'p_pos': key.pos,
        'p_bookmarked': bookmarked,
      }).timeout(const Duration(seconds: 12));
      _rememberBookmarks(member, {key: saved});
      VocabularyListRemoteDataSource.invalidateBookmarksFor(member);
      return saved;
    } catch (error) {
      if (error is PostgrestException && error.code == 'P0001') {
        switch (error.message) {
          case 'dictionary_bookmark_limit':
            throw DictionaryFailure.bookmarkLimit;
          case 'dictionary_bookmark_variant_conflict':
            throw DictionaryFailure.bookmarkVariantConflict;
        }
      }
      throw DictionaryFailure.fromRequest(error,
          fallback: DictionaryFailure.bookmarkFailed);
    }
  }

  void _rememberBookmarks(
    String member,
    Map<DictionaryBookmarkKey, bool> states,
  ) {
    if (memberId != member) return;
    if (_bookmarkMemberId != member) {
      _bookmarkStates.clear();
      _bookmarkMemberId = member;
    }
    _bookmarkStates.addAll(states);
  }

  SupabaseClient _memberClient() {
    final client = SupabaseUtils.getClientOrNull();
    if (client == null) throw DictionaryFailure.serverUnavailable;
    if (client.auth.currentSession == null) {
      throw DictionaryFailure.signInRequired;
    }
    return client;
  }
}
