import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_lookup.dart';
import 'package:kakikaki/features/dictionary/data/kanji_related_vocabulary.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ranks bookmarks, exact JMdict frequency buckets, then JLPT', () async {
    final dictionary = _DictionaryFixture([
      _entry(1206730, '学校', 'がっこう', 'N3'),
      _entry(1206900, '学生', 'がくせい', 'N5'),
      _entry(1192700, '科学', 'かがく', 'N5'),
      _entry(1206540, '学位', 'がくい', 'N1'),
      _entry(1206730, '学校', 'まなびや', 'N4'),
      _entry(0, '学費', 'がくひ', null),
    ]);
    dictionary.remoteStates = {
      (word: '学位', reading: 'がくい', pos: 'noun'): true,
    };

    final related = await KanjiRelatedVocabulary(dictionary).find('学');

    expect(related.map((word) => word.item.reading), [
      'がくい',
      'がくせい',
      'がっこう',
      'かがく',
      'まなびや',
      'がくひ',
    ]);
    expect(related.where((word) => word.isBookmarked).single.item.word, '学位');
  });

  test('keeps known bookmarks when the server cannot be reached', () async {
    final dictionary = _DictionaryFixture([
      _entry(1206730, '学校', 'がっこう', 'N5'),
      _entry(1206540, '学位', 'がくい', 'N1'),
    ]);
    dictionary.cachedStates = {
      (word: '学位', reading: 'がくい', pos: 'noun'): true,
    };
    dictionary.connectionUnavailable = true;

    final related = await KanjiRelatedVocabulary(dictionary).find('学');

    expect(related.first.item.word, '学位');
    expect(related.first.isBookmarked, isTrue);
  });

  test('ignores bookmark responses after the account changes', () async {
    final dictionary = _DictionaryFixture([
      _entry(1206730, '学校', 'がっこう', 'N5'),
      _entry(1206540, '学位', 'がくい', 'N1'),
    ]);
    final pendingBookmarks = Completer<Map<DictionaryBookmarkKey, bool>>();
    dictionary.pendingBookmarks = pendingBookmarks;

    final response = KanjiRelatedVocabulary(dictionary).find('学');
    await dictionary.bookmarkStarted.future;
    dictionary.memberId = 'another-member';
    pendingBookmarks.complete({
      (word: '学位', reading: 'がくい', pos: 'noun'): true,
    });

    expect((await response).where((word) => word.isBookmarked), isEmpty);
  });
}

Map<String, dynamic> _entry(
        int id, String word, String reading, String? level) =>
    {
      'jmdict': {'id': id, 'word': word, 'reading': reading, 'pos': 'noun'},
      'wiktionary': {'gloss': '뜻'},
      if (level != null) 'jlpt': level,
    };

class _DictionaryFixture extends Fake implements DictionaryLookup {
  _DictionaryFixture(this.entries);

  final List<Map<String, dynamic>> entries;
  @override
  String? memberId = 'member';
  bool connectionUnavailable = false;
  Map<DictionaryBookmarkKey, bool> remoteStates = {};
  Map<DictionaryBookmarkKey, bool> cachedStates = {};
  Completer<Map<DictionaryBookmarkKey, bool>>? pendingBookmarks;
  final bookmarkStarted = Completer<void>();

  @override
  Future<List<Map<String, dynamic>>> relatedEntries(String kanji) async =>
      entries;

  @override
  Future<Map<DictionaryBookmarkKey, bool>> bookmarks(
    Iterable<DictionaryBookmarkKey> entries,
  ) async {
    bookmarkStarted.complete();
    if (connectionUnavailable) throw TimeoutException('offline');
    final pending = pendingBookmarks;
    if (pending != null) return pending.future;
    return remoteStates;
  }

  @override
  Map<DictionaryBookmarkKey, bool> cachedBookmarks(
    Iterable<DictionaryBookmarkKey> entries,
  ) =>
      cachedStates;
}
