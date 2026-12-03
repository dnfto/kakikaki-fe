import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/features/diary/presentation/widgets/diary_processing_word_deck.dart';
import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_entry.dart';
import 'package:kakikaki/features/vocabulary/presentation/widget/vocabulary_list_item_card.dart';
import 'package:kakikaki/l10n/app_localizations.dart';

void main() {
  testWidgets('rotates read-only bookmark cards in order every three seconds',
      (tester) async {
    final words = [
      for (final word in ['あさ', 'よる'])
        VocabularyEntry.fromDictionaryJson({
          'jmdict': {'word': word, 'reading': word, 'pos': 'noun'},
          'wiktionary': {'gloss': word == 'あさ' ? '아침' : '밤'},
        }),
    ];
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: DiaryProcessingWordDeck(
          load: () async => (words: words, bookmarked: true),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final card = tester.widget<VocabularyListItemCard>(
      find.byType(VocabularyListItemCard),
    );
    expect(card.item, words.first);
    expect(card.isReadOnly, isTrue);
    expect(card.isBookmarked, isTrue);

    await tester.pump(const Duration(milliseconds: 2699));
    expect(find.text('あさ'), findsOneWidget);
    expect(find.text('よる'), findsNothing);

    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('あさ'), findsNothing);
    expect(find.text('よる'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('あさ'), findsOneWidget);
    expect(find.text('よる'), findsNothing);
  });
}
