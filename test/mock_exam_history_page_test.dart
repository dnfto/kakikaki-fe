import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/app/constants/palette.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/mock_exam/data/mock_exam_history_store.dart';
import 'package:kakikaki/features/mock_exam/presentation/page/mock_exam_history_page.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
      'starts with all attempts and changes scope and level independently',
      (tester) async {
    const owner = 'member';
    final store = MockExamHistoryStore.instance;
    SharedPreferences.setMockInitialValues({});
    await store.save(owner, _attempt(JLPTLevel.etc, 1, 7, 8, round: 2));
    await store.save(owner, _attempt(JLPTLevel.n5, 1, 6, 9));
    await store.save(owner, _attempt(JLPTLevel.n5, 2, 3, 5));
    await store.save(owner, _attempt(JLPTLevel.n4, 3, 7, 9));
    await store.save(owner, _attempt(JLPTLevel.n5, 4, 9, 9));

    await _pumpHistoryPage(tester, owner);

    expect(find.text('모든 풀이'), findsOneWidget);
    expect(find.text('직전 대비 +22%p'), findsOneWidget);
    expect(find.text('9문제 중 9문제 정답'), findsOneWidget);
    expect(find.text('9문제 중 7문제 정답'), findsOneWidget);
    expect(find.text('5문제 중 3문제 정답'), findsOneWidget);
    final scopeMenu =
        find.byWidgetPredicate((widget) => widget is PopupMenuButton);
    expect(tester.widget<PopupMenuButton>(scopeMenu).initialValue, isNull);
    expect(
        tester
            .widgetList<ChoiceChip>(find.byType(ChoiceChip))
            .any((chip) => chip.selected),
        isFalse);
    final levelBounds = <Rect>[];
    for (var level = 5; level >= 1; level--) {
      final chip = find.widgetWithText(ChoiceChip, 'N$level');
      expect(tester.widget<ChoiceChip>(chip).selected, isFalse);
      levelBounds.add(tester.getRect(chip));
    }
    final levelRow = tester.getRect(find.ancestor(
      of: find.widgetWithText(ChoiceChip, 'N5'),
      matching: find.byType(Wrap),
    ));
    final edgeGap = levelBounds.first.left - levelRow.left;
    expect(edgeGap, greaterThan(0));
    expect(levelRow.right - levelBounds.last.right, closeTo(edgeGap, 0.1));
    for (var i = 1; i < levelBounds.length; i++) {
      expect(levelBounds[i].top, levelBounds.first.top);
      expect(levelBounds[i].left - levelBounds[i - 1].right,
          closeTo(edgeGap, 0.1));
    }

    await tester.tap(find.widgetWithText(ChoiceChip, 'N5'));
    await tester.pumpAndSettle();
    expect(find.text('직전 대비 +40%p'), findsOneWidget);
    expect(find.text('9문제 중 7문제 정답'), findsNothing);
    _expectSelectedChipLabel(tester, 'N5');

    await _chooseScope(tester, '모든 풀이', '전체 풀이');
    expect(find.text('직전 대비 +33%p'), findsOneWidget);
    expect(find.text('9문제 중 6문제 정답'), findsOneWidget);
    expect(find.text('5문제 중 3문제 정답'), findsNothing);

    await _chooseScope(tester, '전체 풀이', '무료 풀이');
    expect(find.text('직전 대비 +33%p'), findsNothing);
    expect(find.text('5문제 중 3문제 정답'), findsOneWidget);
    expect(find.text('9문제 중 9문제 정답'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'N4'));
    await tester.pumpAndSettle();
    _expectSelectedChipLabel(tester, 'N4');
    expect(find.text('무료 풀이'), findsOneWidget);
    expect(find.text('응시 기록 없음'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);

    await _chooseScope(tester, '무료 풀이', '모든 풀이');
    expect(tester.widget<PopupMenuButton>(scopeMenu).initialValue, isNull);
    expect(find.text('9문제 중 7문제 정답'), findsOneWidget);
    expect(find.text('5문제 중 3문제 정답'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'N4'));
    await tester.pumpAndSettle();
    expect(find.text('직전 대비 +22%p'), findsOneWidget);
    expect(find.text('5문제 중 3문제 정답'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'N1'));
    await tester.pumpAndSettle();
    _expectSelectedChipLabel(tester, 'N1');
    expect(find.text('응시 기록 없음'), findsOneWidget);

    final l10n = AppLocalizations.of(
      tester.element(find.byType(MockExamHistoryPage)),
    );
    final csatLabel = l10n.mock_exam_csat_japanese;
    await tester.tap(find.widgetWithText(ChoiceChip, csatLabel));
    await tester.pumpAndSettle();
    _expectSelectedChipLabel(tester, csatLabel);
    expect(
        find.text('$csatLabel · ${l10n.mock_exam_round(2)}'), findsOneWidget);
    expect(find.text('8문제 중 7문제 정답'), findsOneWidget);
  });

  testWidgets('empty history retains chart and level choices', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await _pumpHistoryPage(tester, 'member');

    expect(find.text('정답률 추이'), findsOneWidget);
    expect(find.text('모든 풀이'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
    expect(find.byType(ChoiceChip), findsNWidgets(6));
    expect(
      tester.getTopLeft(find.text('응시 기록 없음')).dy,
      greaterThan(tester.getBottomLeft(find.text('응시 기록')).dy),
    );
  });
}

Future<void> _pumpHistoryPage(WidgetTester tester, String owner) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 860);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(
    theme: Palette().theme(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('ko'),
    home:
        MockExamHistoryPage(owner: owner, store: MockExamHistoryStore.instance),
  ));
  await tester.pumpAndSettle();
}

Future<void> _chooseScope(
    WidgetTester tester, String current, String next) async {
  await tester.tap(find.text(current));
  await tester.pumpAndSettle();
  await tester.tap(find.text(next));
  await tester.pumpAndSettle();
}

void _expectSelectedChipLabel(WidgetTester tester, String label) {
  final chip = find.widgetWithText(ChoiceChip, label);
  final labelContext = tester.element(find.descendant(
    of: chip,
    matching: find.text(label),
  ));
  final style = DefaultTextStyle.of(labelContext).style;
  final colorScheme = Theme.of(labelContext).colorScheme;
  final choiceChip = tester.widget<ChoiceChip>(chip);
  expect(choiceChip.selected, isTrue);
  expect(choiceChip.selectedColor, colorScheme.secondaryContainer);
  expect(style.color, colorScheme.primary);
  expect(style.fontWeight, FontWeight.bold);
}

MockExamAttempt _attempt(JLPTLevel level, int day, int correct, int answered,
        {int round = 1}) =>
    MockExamAttempt(
      level: level,
      round: round,
      completedAt: DateTime.utc(2026, 12, day),
      correct: correct,
      answered: answered,
      total: 9,
    );
