import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/features/dictionary/presentation/dictionary_entry.dart';
import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_entry.dart';
import 'package:kakikaki/features/vocabulary/presentation/widget/vocabulary_list_item_card.dart';
import 'package:kakikaki/l10n/app_localizations.dart';

const _entry = <String, dynamic>{
  'jmdict': {'word': '花', 'reading': 'はな', 'pos': 'noun'},
  'wiktionary': {'page': '花', 'gloss': '꽃'},
};

void main() {
  testWidgets('shows an entry and its sources without a Tatoeba example',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: DictionaryEntry(
          initiallyExpanded: true,
          entry: _entry,
        ),
      ),
    ));

    expect(find.text('はな · 꽃'), findsOneWidget);
    expect(find.textContaining('JMdict'), findsOneWidget);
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
