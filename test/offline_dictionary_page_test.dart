import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kakikaki/app/widget/bottom_sheet/common_bottom_sheet.dart';
import 'package:kakikaki/app/widget/view/common_bottom_nav_bar.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_lookup.dart';
import 'package:kakikaki/features/dictionary/data/hidden_dictionary_words.dart';
import 'package:kakikaki/features/dictionary/data/offline_dictionary.dart';
import 'package:kakikaki/features/dictionary/presentation/offline_dictionary_page.dart';
import 'package:kakikaki/features/dictionary/presentation/dictionary_detail_page.dart';
import 'package:kakikaki/features/vocabulary/presentation/widget/vocabulary_list_item_card.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'meaning search is explicit and returns to offline keyword search',
      (tester) async {
    final dictionary = _DictionaryFixture(version: OfflineDictionary.version);
    final router = GoRouter(initialLocation: '/dictionary', routes: [
      GoRoute(
          path: '/dictionary',
          builder: (_, __) => OfflineDictionaryPage(dictionary: dictionary))
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ko')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('N5'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '고양이와 비슷한 표현');
    await tester.pumpAndSettle();
    expect(dictionary.semanticQueries, isEmpty);
    await tester.tap(find.text('의미로 검색 (온라인)'));
    await tester.pumpAndSettle();
    expect(dictionary.semanticQueries, ['고양이와 비슷한 표현']);
    expect(find.text('기본 검색'), findsOneWidget);
    await tester.tap(find.byType(VocabularyListItemCard));
    await tester.pumpAndSettle();
    expect(find.byType(DictionaryDetailPage), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('기본 검색'), findsOneWidget);
    await tester.tap(find.text('기본 검색'));
    await tester.pumpAndSettle();
    expect(find.text('기본 검색'), findsNothing);
  });

  testWidgets('downloads and selects a word inside the dictionary sheet',
      (tester) async {
    final dictionary = _DictionaryFixture();
    String? selected;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: Scaffold(
        body: Builder(builder: (context) {
          return TextButton(
            onPressed: () async {
              selected = await context.showModalCommonBottomSheet<String>(
                CommonBottomSheet(
                  heightFactor: 0.65,
                  child: OfflineDictionaryPage(
                    dictionary: dictionary,
                    onWordSelected: (word) => Navigator.pop(context, word),
                  ),
                ),
              );
            },
            child: const Text('Open'),
          );
        }),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byType(CommonBottomNavBar), findsNothing);
    await tester.tap(find.text('한일 사전 팩 다운로드'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('N5'));
    await tester.pumpAndSettle();
    final card = find.byType(VocabularyListItemCard);
    expect(tester.widget<VocabularyListItemCard>(card).showKanjiPopup, isFalse);
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(selected, '猫');
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets(
      'opens the download screen from tab two and opens an offline word detail by level',
      (tester) async {
    final dictionary = _DictionaryFixture();
    final router = GoRouter(initialLocation: '/home', routes: [
      GoRoute(
        path: '/home',
        builder: (_, __) =>
            const Scaffold(bottomNavigationBar: CommonBottomNavBar()),
      ),
      GoRoute(
        path: '/dictionary',
        builder: (_, __) => OfflineDictionaryPage(dictionary: dictionary),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
    ));

    expect(tester.getCenter(find.text('홈')).dx,
        lessThan(tester.getCenter(find.text('사전')).dx));
    expect(tester.getCenter(find.text('사전')).dx,
        lessThan(tester.getCenter(find.text('단어장')).dx));
    await tester.tap(find.text('사전'));
    await tester.pumpAndSettle();
    expect(find.byType(SegmentedButton<bool>), findsNothing);
    expect(find.text('N5'), findsNothing);

    await tester.tap(find.text('한일 사전 팩 다운로드'));
    await tester.pumpAndSettle();
    expect(find.text('N1'), findsOneWidget);
    expect(find.text('급수 미분류'), findsOneWidget);
    await tester.tap(find.text('N5'));
    await tester.pumpAndSettle();
    expect(dictionary.selectedLevel, JLPTLevel.n5);
    expect(find.byType(VocabularyListItemCard), findsOneWidget);
    expect(
        find.byType(VocabularyListItemCard).evaluate().single.widget,
        isA<VocabularyListItemCard>()
            .having((card) => card.onTap, 'onTap', isNotNull));
    await tester.tap(find.byType(VocabularyListItemCard));
    await tester.pumpAndSettle();
    expect(find.byType(DictionaryDetailPage), findsOneWidget);
    expect(find.text('단어 상세'), findsOneWidget);
    expect(find.text('고양이'), findsWidgets);
    expect(find.text('고양잇과 동물.'), findsNothing);
    final meaning = find.text('뜻');
    final examples = find.text('예문');
    expect(tester.widget<Text>(meaning).style,
        tester.widget<Text>(examples).style);
    expect(tester.getTopLeft(meaning).dx, tester.getTopLeft(examples).dx);
    final gloss = find.text('고양이');
    final sentence = find.text('猫が好きです。');
    expect(
        tester.widget<Text>(gloss).style, tester.widget<Text>(sentence).style);
    expect(tester.getTopLeft(gloss).dx, tester.getTopLeft(sentence).dx);
    expect(tester.getTopLeft(examples).dy - tester.getBottomLeft(gloss).dy,
        lessThanOrEqualTo(8));
    expect(find.byType(ExpansionTile), findsNothing);
    expect(find.text('猫が好きです。'), findsOneWidget);
    expect(find.text('猫が寝ています。'), findsOneWidget);
    expect(find.textContaining('JMdict'), findsNothing);
    expect(find.textContaining('Tatoeba'), findsNothing);
    expect(find.textContaining('위키낱말사전'), findsNothing);
    expect(find.textContaining('다른 예문들'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(VocabularyListItemCard), findsOneWidget);
  });

  testWidgets('uses an installed older pack while offering an update',
      (tester) async {
    final dictionary = _DictionaryFixture(version: 2);
    final router = GoRouter(initialLocation: '/dictionary', routes: [
      GoRoute(
        path: '/dictionary',
        builder: (_, __) => OfflineDictionaryPage(dictionary: dictionary),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
    ));
    await tester.pumpAndSettle();

    expect(find.text('한일 사전 팩 다운로드'), findsOneWidget);
    await tester.tap(find.text('N5'));
    await tester.pumpAndSettle();
    expect(dictionary.selectedLevel, JLPTLevel.n5);
    expect(find.byType(VocabularyListItemCard), findsOneWidget);
  });

  testWidgets('hides a dictionary card and restores it from the hidden list',
      (tester) async {
    final dictionary = _DictionaryFixture(version: 3);
    final router = GoRouter(initialLocation: '/dictionary', routes: [
      GoRoute(
        path: '/dictionary',
        builder: (_, __) => OfflineDictionaryPage(dictionary: dictionary),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('N5'));
    await tester.pumpAndSettle();
    final hide = find.byTooltip('숨기기');
    final bookmark = find.byTooltip('단어장에 저장');
    expect(tester.getCenter(hide).dx, lessThan(tester.getCenter(bookmark).dx));
    await tester.tap(hide);
    await tester.pumpAndSettle();
    expect(find.byType(VocabularyListItemCard), findsNothing);
    expect(dictionary.bookmarksChanged, isFalse);
    await tester.runAsync(() async {
      expect(
          (await HiddenDictionaryWords(dictionary.memberId).load()).length, 1);
      expect(await HiddenDictionaryWords('different-account').load(), isEmpty);
    });

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('숨긴 단어'));
    await tester.tap(find.text('숨긴 단어'));
    await tester.pumpAndSettle();
    expect(find.byType(VocabularyListItemCard), findsOneWidget);

    expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
    expect(find.text('보이기'), findsNothing);
    await tester.tap(find.byTooltip('보이기'));
    await tester.pumpAndSettle();
    expect(find.text('숨긴 단어가 없습니다.'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('N5'));
    await tester.pumpAndSettle();
    expect(find.byType(VocabularyListItemCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'continues to the next raw page when every first result is hidden',
      (tester) async {
    final firstPage = [
      for (var index = 0; index < OfflineDictionary.pageSize; index++)
        _entry('숨겨진 단어 $index'),
    ];
    final dictionary = _DictionaryFixture(
      version: 3,
      pages: {
        0: firstPage,
        OfflineDictionary.pageSize: [_entry('보이는 단어')]
      },
    );
    await tester.runAsync(() async {
      await HiddenDictionaryWords(dictionary.memberId).save({
        for (final entry in firstPage)
          dictionaryBookmarkKey(entry['jmdict'] as Map<String, dynamic>): entry,
      });
    });
    final router = GoRouter(initialLocation: '/dictionary', routes: [
      GoRoute(
        path: '/dictionary',
        builder: (_, __) => OfflineDictionaryPage(dictionary: dictionary),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('N5'));
    await tester.pumpAndSettle();
    expect(find.text('보이는 단어'), findsOneWidget);
    expect(find.byType(VocabularyListItemCard), findsOneWidget);
    expect(dictionary.requestedOffsets, [0, OfflineDictionary.pageSize]);
    expect(tester.takeException(), isNull);
  });
}

class _Pack extends Fake implements OfflineDictionary {
  _Pack(this.version);

  final int? version;

  @override
  bool get isSupported => true;

  @override
  Future<int?> installedVersion() async => version;

  @override
  Future<void> install() async {}
}

class _DictionaryFixture extends Fake implements DictionaryLookup {
  _DictionaryFixture({int? version, this.pages}) : offline = _Pack(version);

  final Map<int, List<Map<String, dynamic>>>? pages;
  final requestedOffsets = <int>[];
  final semanticQueries = <String>[];
  @override
  Future<List<Map<String, dynamic>>> semanticSearch(
      String query, JLPTLevel level) async {
    semanticQueries.add(query);
    return [_entry('猫')];
  }

  bool bookmarksChanged = false;
  @override
  String get memberId => 'dictionary-account';
  @override
  final _Pack offline;
  JLPTLevel? selectedLevel;

  @override
  Future<List<Map<String, dynamic>>> search(String query,
      {required JLPTLevel level, required int offset}) async {
    selectedLevel = level;
    requestedOffsets.add(offset);
    return pages?[offset] ?? [_entry('猫')];
  }

  @override
  Future<Map<DictionaryBookmarkKey, bool>> bookmarks(
          Iterable<DictionaryBookmarkKey> entries) async =>
      {};

  @override
  Future<bool> setBookmark(DictionaryBookmarkKey key, bool bookmarked) async {
    bookmarksChanged = true;
    return bookmarked;
  }
}

Map<String, dynamic> _entry(String word) => {
      'jmdict': {'word': word, 'reading': 'ねこ', 'pos': 'noun'},
      'wiktionary': {'gloss': '고양이'},
      'jlpt': 'N5',
      'krdict': [
        {'ko': '고양이', 'definition': '고양잇과 동물.'}
      ],
      'tatoeba_examples': [
        {
          'ja': {'id': 1, 'text': '猫が好きです。'},
          'ko': {'text': '고양이를 좋아합니다.'}
        },
        {
          'ja': {'id': 2, 'text': '猫が寝ています。'}
        },
      ],
    };
