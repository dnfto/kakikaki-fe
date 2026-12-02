import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/features/dictionary/presentation/dictionary_entry.dart';

void main() {
  testWidgets('shows an entry and its sources without a Tatoeba example',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: DictionaryEntry(
          initiallyExpanded: true,
          entry: {
            'jmdict': {'word': '花', 'reading': 'はな'},
            'wiktionary': {'page': '花', 'gloss': '꽃'},
          },
        ),
      ),
    ));

    expect(find.text('はな · 꽃'), findsOneWidget);
    expect(find.textContaining('JMdict'), findsOneWidget);
    expect(find.textContaining('Tatoeba'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
