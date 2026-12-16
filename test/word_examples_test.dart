import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_content.dart';
import 'package:kakikaki/features/dictionary/data/word_examples.dart';
import 'package:kakikaki/features/dictionary/presentation/word_detail_content.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('unmarked examples do not collapse on a missing sentence ID', () {
    final rows = dictionaryExampleRows({
      'tatoeba_examples': [
        {
          'ja': {'text': '  '}
        },
        {
          'ja': {'text': '猫が好きだ。'}
        },
        {
          'ja': {'text': '猫が寝ている。'}
        },
      ],
      'generated_examples': [
        {'jp': '猫が遊ぶ。'}
      ],
    });
    expect(rows.map((r) => r['jp']), ['猫が好きだ。', '猫が寝ている。']);
    final merged = mergeExampleRows([
      ...rows,
      {'jp': '[猫](ねこ)が好きだ。', 'ko': '고양이를 좋아한다.'},
    ]);
    expect(merged, hasLength(2));
    expect(merged.first['ko'], '고양이를 좋아한다.');
    expect(merged.first['source']['name'], 'Tatoeba');
  });

  test(
      'an old bookmark and a diary word both use the bundled supplement offline',
      () async {
    final client = SupabaseClient('https://example.test', 'anon',
        httpClient:
            MockClient((_) async => fail('unexpected network request')));
    addTearDown(client.dispose);
    const row = {
      'word': '公園',
      'reading': 'コウエン',
      'pos': ['noun'],
      'examples': []
    };
    const entry = {
      'jmdict': {'word': '公園', 'reading': 'こうえん', 'pos': 'noun'}
    };
    final local = await WordExamples.forDictionary(entry);
    expect(local, hasLength(3));
    expect(await WordExamples.forBookmark(client, row, null), local);
    expect(await WordExamples.forBookmark(client, row, entry), local);
  });

  test(
      'the server fallback is shared in both directions and never crosses variants',
      () async {
    const entry = {
      'jmdict': {'word': '開く', 'reading': 'あく', 'pos': 'verb'}
    };
    const generated = {
      'jp': 'ドアが開く。',
      'ko': '문이 열린다.',
      'en': '',
      'source': {'name': 'AI', 'pos': 'verb'}
    };
    const vocabulary = {
      'word': '開く',
      'reading': 'あく',
      'pos': ['verb'],
      'examples': [generated]
    };
    var shared = false;
    final client = SupabaseClient('https://example.test', 'anon',
        httpClient: MockClient((request) async {
      final Object data;
      switch (request.url.path) {
        case '/rest/v1/dictionary_lookup_entries':
          data = [
            {
              'entry': {
                ...entry,
                if (shared) 'generated_examples': [generated]
              }
            },
            {
              'entry': {
                'jmdict': {'word': '開く', 'reading': 'ひらく', 'pos': 'verb'}
              }
            }
          ];
        case '/rest/v1/vocabulary':
          expect(shared, isFalse);
          data = vocabulary;
        default:
          fail('Unexpected request');
      }
      return http.Response(jsonEncode(data), 200,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: request);
    }));
    addTearDown(client.dispose);
    expect(await WordExamples.fromCatalog(client, entry), [generated]);
    expect(
        await WordExamples.fromCatalog(client, {
          'jmdict': {'word': '開く', 'reading': 'ひらく', 'pos': 'verb'}
        }),
        isEmpty);
    shared = true;
    expect(await WordExamples.fromCatalog(client, entry), [generated]);
    expect(
        await WordExamples.forBookmark(
            client, {...vocabulary, 'examples': []}, entry),
        [generated]);
    expect(
        await WordExamples.forBookmark(
            client, {...vocabulary, 'reading': '', 'examples': []}, null),
        isEmpty);
  });

  testWidgets(
      'empty examples leave no heading or reserved space below the gloss',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale('ko'),
      home: Scaffold(
          body: Column(children: [
        WordDetailContent(meaning: '고양이', examples: [
          {'jp': ' '}
        ]),
      ])),
    ));
    expect(find.text('예문'), findsNothing);
    expect(tester.getBottomLeft(find.byType(WordDetailContent)).dy,
        tester.getBottomLeft(find.text('고양이')).dy);
  });
}
