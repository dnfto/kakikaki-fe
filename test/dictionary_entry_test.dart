import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/features/dictionary/presentation/dictionary_entry.dart';
import 'package:kakikaki/features/dictionary/presentation/dictionary_examples.dart';
import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_entry.dart';
import 'package:kakikaki/features/vocabulary/presentation/widget/vocabulary_list_item_card.dart';
import 'package:kakikaki/l10n/app_localizations.dart';

const _entry = <String, dynamic>{
  'jmdict': {'word': '花', 'reading': 'はな', 'pos': 'noun'},
  'wiktionary': {'page': '花', 'gloss': '꽃'},
};

void main() {
  testWidgets('shows one example and toggles the remaining reviewed examples',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale('ko'),
      home: Scaffold(
          body: SingleChildScrollView(
              child: DictionaryExamples(entry: {
        'jmdict': {'word': '公園', 'reading': 'こうえん', 'pos': 'noun'},
      }))),
    ));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(find.text('家の前は公園です。'), findsOneWidget);
    expect(find.textContaining('Tatoeba'), findsNothing);
    expect(find.text('夜に公園を散歩したらダメだよ！'), findsNothing);
    await tester.tap(find.text('다른 예문들 (2)'));
    await tester.pumpAndSettle();
    expect(find.text('夜に公園を散歩したらダメだよ！'), findsOneWidget);
    await tester.tap(find.text('다른 예문들 (2)'));
    await tester.pumpAndSettle();
    expect(find.text('夜に公園を散歩したらダメだよ！'), findsNothing);
  });
  testWidgets('shows an entry without source attribution', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: DictionaryEntry(
          initiallyExpanded: true,
          entry: _entry,
        ),
      ),
    ));

    expect(find.text('はな · 꽃'), findsOneWidget);
    expect(find.textContaining('JMdict'), findsNothing);
    expect(find.textContaining('위키낱말사전'), findsNothing);
    expect(find.textContaining('Tatoeba'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dictionary results can use the vocabulary card to save a word',
      (tester) async {
    var saved = false;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => VocabularyListItemCard(
            item: VocabularyEntry.fromDictionaryJson(_entry),
            isSelected: false,
            isSelectionMode: false,
            isBookmarked: saved,
            onBookmarkTapped: () => setState(() => saved = !saved),
            onTap: () {},
          ),
        ),
      ),
    ));

    expect(find.textContaining('JMdict'), findsNothing);
    expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
    await tester.tap(find.byTooltip('단어장에 저장'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.bookmark), findsOneWidget);
  });
}
