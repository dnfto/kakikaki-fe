import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/app/widget/input/inline_search_field.dart';
import 'package:kakikaki/app/widget/widget.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/diary/presentation/widgets/diary_vocabulary_peek_sheet.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_lookup.dart';
import 'package:kakikaki/features/dictionary/data/offline_dictionary.dart';
import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_entry.dart';
import 'package:kakikaki/features/vocabulary/presentation/widget/vocabulary_list_item_card.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('both peek sheets share search and insert the selected word',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final dictionary = _DictionaryFixture(OfflineDictionary.version);
    await _open(tester, dictionary);

    await tester.tap(find.text('Open bookmarks'));
    await tester.pumpAndSettle();
    _expectSearchUnderBubble(tester);
    expect(find.text('고양이'), findsOneWidget);
    expect(find.text('사과'), findsOneWidget);
    expect(find.text('개'), findsNothing);

    await _search(tester, '고양');
    expect(find.byType(VocabularyListItemCard), findsOneWidget);
    expect(find.text('사과'), findsNothing);
    await tester.tap(find.byType(VocabularyListItemCard));
    await tester.pumpAndSettle();
    expect(find.text('Inserted 猫'), findsOneWidget);

    await tester.tap(find.text('Open dictionary'));
    await tester.pumpAndSettle();
    _expectSearchUnderBubble(tester);
    expect(find.text('고양이'), findsNothing);
    expect(find.text('사과'), findsNothing);
    expect(find.text('개'), findsOneWidget);
    expect(find.text('역'), findsOneWidget);

    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    await tester.pumpAndSettle();
    expect(
      tester.getBottomLeft(find.byType(InlineSearchField)).dy,
      lessThan(
          tester.view.physicalSize.height / tester.view.devicePixelRatio - 240),
    );
    await _search(tester, 'えき');
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.byType(VocabularyListItemCard), findsOneWidget);
    expect(find.text('개'), findsNothing);
    await tester.tap(find.byType(VocabularyListItemCard));
    await tester.pumpAndSettle();
    expect(find.text('Inserted 駅'), findsOneWidget);
  });

  testWidgets('missing pack can install inside the same searchable sheet',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final dictionary = _DictionaryFixture(null);
    await _open(tester, dictionary);
    await tester.tap(find.text('Open dictionary'));
    await tester.pumpAndSettle();

    _expectSearchUnderBubble(tester);
    expect(find.byType(VocabularyListItemCard), findsNothing);
    await tester.tap(find.text('한일 사전 팩 다운로드'));
    await tester.pumpAndSettle();
    expect(dictionary.offline.installs, 1);
    expect(find.byType(VocabularyListItemCard), findsNWidgets(2));
    expect(find.text('고양이'), findsNothing);
    expect(find.text('한일 사전 팩 다운로드'), findsNothing);
  });

  for (final source in DiaryPeekSource.values) {
    testWidgets('${source.name} peek keeps its header fixed while loading more',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final entries = [
        for (var index = 0; index <= OfflineDictionary.pageSize; index++)
          _entry('語$index', 'ご', '단어 $index'),
      ];
      final dictionary =
          _DictionaryFixture(OfflineDictionary.version, entries: entries);
      await _open(tester, dictionary, bookmarkEntries: entries);
      await tester.tap(find.text(switch (source) {
        DiaryPeekSource.bookmarks => 'Open bookmarks',
        DiaryPeekSource.dictionary => 'Open dictionary',
      }));
      await tester.pumpAndSettle();

      final bubble = find.byType(BubbleContainer);
      final search = find.byType(InlineSearchField);
      final results = find.byType(CustomScrollView);
      final scrollable =
          find.descendant(of: results, matching: find.byType(Scrollable));
      final bubblePosition = tester.getTopLeft(bubble);
      final searchPosition = tester.getTopLeft(search);
      expect(tester.getTopLeft(results).dy,
          greaterThan(tester.getBottomLeft(search).dy));
      expect(find.text('단어 0'), findsOneWidget);

      final lastWord = find.text('단어 ${OfflineDictionary.pageSize}');
      await tester.scrollUntilVisible(lastWord, 300, scrollable: scrollable);
      await tester.pumpAndSettle();

      expect(lastWord.hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(bubble), bubblePosition);
      expect(tester.getTopLeft(search), searchPosition);
    });
  }
}

Future<void> _search(WidgetTester tester, String query) async {
  await tester.enterText(
    find.descendant(
        of: find.byType(InlineSearchField), matching: find.byType(TextField)),
    query,
  );
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}

void _expectSearchUnderBubble(WidgetTester tester) {
  final search = find.byType(InlineSearchField);
  final bubble = find.byType(BubbleContainer);
  expect(search, findsOneWidget);
  expect(bubble, findsOneWidget);
  expect(
      tester.getTopLeft(search).dy, greaterThan(tester.getTopLeft(bubble).dy));
}

Future<void> _open(WidgetTester tester, _DictionaryFixture dictionary,
    {List<Map<String, dynamic>>? bookmarkEntries}) {
  String? inserted;
  return tester.pumpWidget(MaterialApp(
    locale: const Locale('ko'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: StatefulBuilder(builder: (context, setState) {
        Future<void> open(DiaryPeekSource source) async {
          final word = await context.showModalCommonBottomSheet<String>(
            CommonBottomSheet(
              isDragHandle: true,
              heightFactor: 0.88,
              resizeToAvoidBottomInset: false,
              child: DiaryVocabularyPeekSheet(
                source: source,
                dictionary: dictionary,
                loadBookmarks: () async => (bookmarkEntries ?? [_cat, _apple])
                    .map(VocabularyEntry.fromDictionaryJson)
                    .toList(),
              ),
            ),
          );
          if (context.mounted && word != null) setState(() => inserted = word);
        }

        return Column(children: [
          TextButton(
            onPressed: () => open(DiaryPeekSource.bookmarks),
            child: const Text('Open bookmarks'),
          ),
          TextButton(
            onPressed: () => open(DiaryPeekSource.dictionary),
            child: const Text('Open dictionary'),
          ),
          if (inserted != null) Text('Inserted $inserted'),
        ]);
      }),
    ),
  ));
}

final _cat = _entry('猫', 'ねこ', '고양이');
final _apple = _entry('りんご', 'りんご', '사과');
final _dog = _entry('犬', 'いぬ', '개');
final _station = _entry('駅', 'えき', '역');

Map<String, dynamic> _entry(String word, String reading, String meaning) => {
      'jmdict': {'word': word, 'reading': reading, 'pos': 'noun'},
      'wiktionary': {'gloss': meaning},
      'jlpt': 'N5',
    };

class _DictionaryFixture extends DictionaryLookup {
  _DictionaryFixture(int? version, {List<Map<String, dynamic>>? entries})
      : offline =
            _OfflineFixture(version, entries ?? [_cat, _apple, _dog, _station]);

  @override
  final _OfflineFixture offline;

  @override
  String get memberId => 'diary-peek-member';

  @override
  Future<Map<DictionaryBookmarkKey, bool>> bookmarks(
          Iterable<DictionaryBookmarkKey> keys) async =>
      {for (final key in keys) key: key.word == '猫' || key.word == 'りんご'};
}

class _OfflineFixture extends Fake implements OfflineDictionary {
  _OfflineFixture(this.version, this.entries);

  final List<Map<String, dynamic>> entries;
  int? version;
  int installs = 0;

  @override
  bool get isSupported => true;

  @override
  Future<int?> installedVersion() async => version;

  @override
  Future<void> install() async {
    installs++;
    version = OfflineDictionary.version;
  }

  @override
  Future<List<Map<String, dynamic>>> search(String query,
          {JLPTLevel? level, int offset = 0}) async =>
      entries
          .where((entry) => VocabularyEntry.fromDictionaryJson(entry)
              .matchesSearchQuery(query))
          .skip(offset)
          .take(OfflineDictionary.pageSize)
          .toList();
}
