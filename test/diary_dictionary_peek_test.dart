import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_failure.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_lookup.dart';
import 'package:kakikaki/features/dictionary/data/offline_dictionary.dart';

void main() {
  test('skips filtered pages and advances the raw dictionary cursor', () async {
    final bookmarkedPage = [
      for (var index = 0; index < OfflineDictionary.pageSize; index++)
        _entry('保存$index', 'ほぞん', 'noun'),
    ];
    final savedVariant = _entry('開く', 'あく', 'verb');
    final unsavedVariant = _entry('開く', 'ひらく', 'verb');
    final hidden = _entry('隠す', 'かくす', 'verb');
    final nextPage = [
      savedVariant,
      hidden,
      unsavedVariant,
      for (var index = 3; index < OfflineDictionary.pageSize; index++)
        _entry('語$index', 'ご', 'noun'),
    ];
    final lastPage = [_entry('最後', 'さいご', 'noun')];
    final dictionary = _DictionaryFixture(
      {
        0: bookmarkedPage,
        OfflineDictionary.pageSize: nextPage,
        2 * OfflineDictionary.pageSize: lastPage,
      },
      bookmarked: {
        for (final entry in [...bookmarkedPage, savedVariant]) _key(entry),
      },
    );

    final first = await dictionary.diaryPeekEntries(
      'open',
      hiddenKeys: {_key(hidden)},
      cachedBookmarkedWords: {'開く'},
    );
    expect(first.entries, nextPage.skip(2));
    expect(first.nextOffset, 2 * OfflineDictionary.pageSize);
    expect(dictionary.offline.offsets, [0, OfflineDictionary.pageSize]);
    expect(dictionary.offline.queries, ['open', 'open']);

    final last = await dictionary.diaryPeekEntries(
      'open',
      offset: first.nextOffset!,
      hiddenKeys: {_key(hidden)},
    );
    expect(last.entries, lastPage);
    expect(last.nextOffset, isNull);
  });

  test('still reads local entries with known bookmarks filtered when offline',
      () async {
    final exactBookmark = _entry('読む', 'よむ', 'verb');
    final wordbookBookmark = _entry('勉強', 'べんきょう', 'noun');
    final unbookmarked = _entry('話す', 'はなす', 'verb');
    final dictionary = _DictionaryFixture({
      0: [exactBookmark, wordbookBookmark, unbookmarked],
    }, cached: {
      _key(exactBookmark): true
    })
      ..lookupError = const SocketException('Offline');

    final result = await dictionary.diaryPeekEntries(
      '',
      cachedBookmarkedWords: {'勉強'},
    );
    expect(result.entries, [unbookmarked]);
    expect(result.nextOffset, isNull);
  });

  test('does not return a page when the current account has changed', () async {
    final dictionary = _DictionaryFixture({
      0: [_entry('話す', 'はなす', 'verb')],
    })
      ..switchAccountOnLookup = true;

    await expectLater(
      dictionary.diaryPeekEntries(''),
      throwsA(DictionaryFailure.signInRequired),
    );
  });

  test('does not treat unknown bookmark states as unsaved when offline',
      () async {
    final dictionary = _DictionaryFixture({
      0: [_entry('話す', 'はなす', 'verb')],
    })
      ..lookupError = const SocketException('Offline');

    await expectLater(
        dictionary.diaryPeekEntries(''), throwsA(DictionaryFailure.connection));
  });
}

Map<String, dynamic> _entry(String word, String reading, String pos) => {
      'jmdict': {'word': word, 'reading': reading, 'pos': pos},
    };

DictionaryBookmarkKey _key(Map<String, dynamic> entry) =>
    dictionaryBookmarkKey(entry['jmdict'] as Map<String, dynamic>);

class _DictionaryFixture extends DictionaryLookup {
  _DictionaryFixture(
    Map<int, List<Map<String, dynamic>>> pages, {
    this.bookmarked = const {},
    this.cached = const {},
  }) : offline = _OfflineFixture(pages);

  @override
  final _OfflineFixture offline;
  final Set<DictionaryBookmarkKey> bookmarked;
  final Map<DictionaryBookmarkKey, bool> cached;
  String _member = 'member';
  Object? lookupError;
  bool switchAccountOnLookup = false;

  @override
  String get memberId => _member;

  @override
  Map<DictionaryBookmarkKey, bool> cachedBookmarks(
    Iterable<DictionaryBookmarkKey> entries,
  ) =>
      {
        for (final key in entries)
          if (cached.containsKey(key)) key: cached[key]!,
      };

  @override
  Future<Map<DictionaryBookmarkKey, bool>> bookmarks(
    Iterable<DictionaryBookmarkKey> entries,
  ) async {
    if (switchAccountOnLookup) _member = 'different member';
    if (lookupError case final error?) throw error;
    return {for (final key in entries) key: bookmarked.contains(key)};
  }
}

class _OfflineFixture extends Fake implements OfflineDictionary {
  _OfflineFixture(this.pages);

  final Map<int, List<Map<String, dynamic>>> pages;
  final offsets = <int>[];
  final queries = <String>[];

  @override
  Future<List<Map<String, dynamic>>> search(String query,
      {int offset = 0, JLPTLevel? level}) async {
    expect(level, isNull);
    offsets.add(offset);
    queries.add(query);
    return pages[offset] ?? const [];
  }
}
