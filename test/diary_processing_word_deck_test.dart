import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/features/diary/data/source/diary_processing_vocabulary.dart';
import 'package:kakikaki/features/diary/presentation/widgets/diary_processing_word_deck.dart';
import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_entry.dart';
import 'package:kakikaki/features/vocabulary/presentation/widget/vocabulary_list_item_card.dart';
import 'package:kakikaki/l10n/app_localizations.dart';

void main() {
  testWidgets('shows bookmark cards once, then rotates dictionary cards',
      (tester) async {
    final bookmarks = [_word('あさ', '아침'), _word('よる', '밤')];
    final dictionary = [_word('そら', '하늘'), _word('うみ', '바다')];
    var randomLoads = 0;
    await _showDeck(
      tester,
      DiaryProcessingWordDeck(
        load: () async => (words: bookmarks, bookmarked: true),
        loadRandom: () async {
          randomLoads++;
          return (words: dictionary, bookmarked: false);
        },
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    _expectCard(tester, bookmarks.first, bookmarked: true);

    await tester.pump(const Duration(milliseconds: 2699));
    _expectCard(tester, bookmarks.first, bookmarked: true);
    expect(randomLoads, 0);

    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    _expectCard(tester, bookmarks.last, bookmarked: true);
    expect(randomLoads, 1);

    await tester.pump(const Duration(seconds: 2));
    _expectCard(tester, bookmarks.last, bookmarked: true);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    _expectCard(tester, dictionary.first, bookmarked: false);

    await tester.pump(const Duration(seconds: 2));
    _expectCard(tester, dictionary.first, bookmarked: false);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    _expectCard(tester, dictionary.last, bookmarked: false);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    _expectCard(tester, dictionary.first, bookmarked: false);
    expect(randomLoads, 1);
  });

  testWidgets('keeps a single bookmark visible until the dictionary is ready',
      (tester) async {
    final bookmark = _word('はな', '꽃');
    final dictionary = _word('き', '나무');
    final random = Completer<DiaryProcessingVocabulary>();
    await _showDeck(
      tester,
      DiaryProcessingWordDeck(
        load: () async => (words: [bookmark], bookmarked: true),
        loadRandom: () => random.future,
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    _expectCard(tester, bookmark, bookmarked: true);

    random.complete((words: [dictionary], bookmarked: false));
    await tester.pumpAndSettle();
    _expectCard(tester, dictionary, bookmarked: false);
  });
}

VocabularyEntry _word(String word, String gloss) =>
    VocabularyEntry.fromDictionaryJson({
      'jmdict': {'word': word, 'reading': word, 'pos': 'noun'},
      'wiktionary': {'gloss': gloss},
    });

Future<void> _showDeck(WidgetTester tester, DiaryProcessingWordDeck deck) =>
    tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: deck),
    ));

void _expectCard(WidgetTester tester, VocabularyEntry word,
    {required bool bookmarked}) {
  final card = tester.widget<VocabularyListItemCard>(
    find.byType(VocabularyListItemCard),
  );
  expect(card.item, word);
  expect(card.isReadOnly, isTrue);
  expect(card.isBookmarked, bookmarked);
}
