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
    expect(find.text('시험 종류'), findsOneWidget);
    expect(find.text('풀이 범위'), findsOneWidget);
    expect(find.text('전체 시험'), findsOneWidget);
    final examBounds = tester.getRect(_examFilter);
    final scopeBounds = tester.getRect(_scopeFilter);
    expect(examBounds.top, scopeBounds.top);
    expect(examBounds.width, closeTo(scopeBounds.width, .1));
    expect(examBounds.right, lessThan(scopeBounds.left));

    await _chooseFilter(tester, _examFilter, 'N5');
    expect(find.text('직전 대비 +40%p'), findsOneWidget);
    expect(find.text('9문제 중 7문제 정답'), findsNothing);
    _expectSelectedFilter(tester, _examFilter, 'N5');

    await _chooseFilter(tester, _scopeFilter, '전체 풀이');
    expect(find.text('직전 대비 +33%p'), findsOneWidget);
    expect(find.text('9문제 중 6문제 정답'), findsOneWidget);
    expect(find.text('5문제 중 3문제 정답'), findsNothing);

    await _chooseFilter(tester, _scopeFilter, '무료 풀이');
    expect(find.text('직전 대비 +33%p'), findsNothing);
    expect(find.text('5문제 중 3문제 정답'), findsOneWidget);
    expect(find.text('9문제 중 9문제 정답'), findsNothing);

    await _chooseFilter(tester, _examFilter, 'N4');
    _expectSelectedFilter(tester, _examFilter, 'N4');
    expect(find.text('무료 풀이'), findsOneWidget);
    expect(find.text('응시 기록 없음'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);

    await _chooseFilter(tester, _scopeFilter, '모든 풀이');
    expect(find.text('9문제 중 7문제 정답'), findsOneWidget);
    expect(find.text('5문제 중 3문제 정답'), findsNothing);

    await _chooseFilter(tester, _examFilter, '전체 시험');
    expect(find.text('직전 대비 +22%p'), findsOneWidget);
    expect(find.text('5문제 중 3문제 정답'), findsOneWidget);

    await _chooseFilter(tester, _examFilter, 'N1');
    _expectSelectedFilter(tester, _examFilter, 'N1');
    expect(find.text('응시 기록 없음'), findsOneWidget);

    final l10n = AppLocalizations.of(
      tester.element(find.byType(MockExamHistoryPage)),
    );
    final csatLabel = l10n.mock_exam_csat_japanese;
    await _chooseFilter(tester, _examFilter, csatLabel);
    _expectSelectedFilter(tester, _examFilter, csatLabel);
    expect(
        find.text('$csatLabel · ${l10n.mock_exam_round(2)}'), findsOneWidget);
    expect(find.text('8문제 중 7문제 정답'), findsOneWidget);
  });

  testWidgets('compact filters remain usable at narrow widths and large text',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await _pumpHistoryPage(tester, 'member',
        size: const Size(320, 568), textScale: 1.6, locale: const Locale('en'));

    final examBounds = tester.getRect(_examFilter);
    final scopeBounds = tester.getRect(_scopeFilter);
    expect(examBounds.bottom, lessThanOrEqualTo(scopeBounds.top));
    expect(examBounds.width, closeTo(scopeBounds.width, .1));
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MockExamHistoryPage)),
    );

    await _chooseFilter(tester, _examFilter, l10n.mock_exam_csat_japanese);
    _expectSelectedFilter(tester, _examFilter, l10n.mock_exam_csat_japanese);
    await _chooseFilter(tester, _scopeFilter, l10n.mock_exam_history_preview);
    _expectSelectedFilter(tester, _scopeFilter, l10n.mock_exam_history_preview);
    await _chooseFilter(tester, _examFilter, l10n.mock_exam_history_all_exams);

    expect(find.text(l10n.mock_exam_history_preview), findsOneWidget);
    expect(find.text(l10n.mock_exam_history_all_exams), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('history distinguishes revised round from the legacy round',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    const owner = 'revised-member';
    final store = MockExamHistoryStore.instance;
    await store.save(owner, _attempt(JLPTLevel.n5, 1, 7, 9));
    await store.save(
        owner, _attempt(JLPTLevel.n5, 2, 21, 25, round: 1001, total: 25));
    await _pumpHistoryPage(tester, owner);
    expect(find.text('N5 · 실전 유형 1회'), findsOneWidget);
    expect(find.text('N5 · 1회'), findsOneWidget);
    expect(find.text('25문제 중 21문제 정답'), findsOneWidget);
  });

  testWidgets('empty history retains chart and level choices', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await _pumpHistoryPage(tester, 'member');

    expect(find.text('정답률 추이'), findsOneWidget);
    expect(find.text('모든 풀이'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
    expect(_examFilter, findsOneWidget);
    expect(_scopeFilter, findsOneWidget);
    expect(
      tester.getTopLeft(find.text('응시 기록 없음')).dy,
      greaterThan(tester.getBottomLeft(find.text('응시 기록')).dy),
    );
  });
}

Future<void> _pumpHistoryPage(WidgetTester tester, String owner,
    {Size size = const Size(360, 860),
    double textScale = 1,
    Locale locale = const Locale('ko')}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(
    theme: Palette().theme(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home:
        MockExamHistoryPage(owner: owner, store: MockExamHistoryStore.instance),
  ));
  await tester.pumpAndSettle();
}

final _examFilter = find.byKey(const ValueKey('history-exam-filter'));
final _scopeFilter = find.byKey(const ValueKey('history-scope-filter'));

Future<void> _chooseFilter(
    WidgetTester tester, Finder filter, String next) async {
  await tester.tap(filter);
  await tester.pumpAndSettle();
  final option = find.descendant(
      of: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
      matching: find.text(next));
  expect(option, findsOneWidget);
  await tester.tap(option);
  await tester.pumpAndSettle();
}

void _expectSelectedFilter(WidgetTester tester, Finder filter, String label) {
  final value = find.descendant(of: filter, matching: find.text(label));
  expect(value, findsOneWidget);
  final text = tester.widget<Text>(value);
  expect(
      text.style?.color, Theme.of(tester.element(value)).colorScheme.primary);
}

MockExamAttempt _attempt(JLPTLevel level, int day, int correct, int answered,
        {int round = 1, int total = 9}) =>
    MockExamAttempt(
      level: level,
      round: round,
      completedAt: DateTime.utc(2026, 12, day),
      correct: correct,
      answered: answered,
      total: total,
    );
