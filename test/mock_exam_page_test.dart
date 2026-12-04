import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/app/constants/palette.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/mock_exam/data/mock_exam_history_store.dart';
import 'package:kakikaki/features/mock_exam/data/practice_exams.dart';
import 'package:kakikaki/features/mock_exam/domain/mock_exam.dart';
import 'package:kakikaki/features/mock_exam/presentation/page/mock_exam_history_page.dart';
import 'package:kakikaki/features/mock_exam/presentation/page/mock_exam_page.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('each exam has a unique round and valid items for every skill', () {
    expect(
      practiceExams.map((exam) => exam.level).toSet(),
      unorderedEquals(JLPTLevel.values),
    );
    final roundIds = <(JLPTLevel, int)>{};
    for (final exam in practiceExams) {
      expect(exam.round, greaterThan(0));
      expect(roundIds.add((exam.level, exam.round)), isTrue);
      expect(exam.questions.length, greaterThan(5));
      expect(exam.questions.map((question) => question.skill).toSet(),
          MockExamSkill.values.toSet());
      for (final question in exam.questions) {
        final optionCount = exam.level == JLPTLevel.etc ? 5 : 4;
        expect(question.options, hasLength(optionCount));
        expect(question.options.toSet(), hasLength(optionCount));
        expect(question.correctOption, inInclusiveRange(0, optionCount - 1));
        for (final language in ['ko', 'en', 'ja']) {
          expect(question.explanationFor(language), isNotEmpty);
        }
      }
    }
  });

  testWidgets('opens a chosen round from its level or CSAT category',
      (tester) async {
    await _showExamSelector(tester, checkPaidAccess: () async => true);
    expect(find.text('1회'), findsNothing);

    final n5 = find.text('N5');
    await tester.tap(n5);
    await tester.pumpAndSettle();
    expect(find.text('1회'), findsOneWidget);
    expect(find.text('2회'), findsOneWidget);
    expect(find.byType(RadioListTile<int>), findsNothing);

    final secondRound = practiceExams
        .firstWhere((exam) => exam.level == JLPTLevel.n5 && exam.round == 2);
    await tester.tap(find.text('2회'));
    await tester.pumpAndSettle();
    expect(find.text('N5 모의고사 · 2회'), findsOneWidget);
    expect(find.text(secondRound.questions.first.prompt), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(n5);
    await tester.pumpAndSettle();

    final csat = find.text('수능 일본어Ⅰ');
    await tester.scrollUntilVisible(csat, 140);
    await tester.tap(csat);
    await tester.pumpAndSettle();
    final firstRound = find.text('1회');
    await tester.ensureVisible(firstRound);
    await tester.tap(firstRound);
    await tester.pumpAndSettle();
    expect(find.text('수능 일본어Ⅰ · 1회'), findsOneWidget);
    expect(find.byType(RadioListTile<int>), findsNWidgets(5));
  });

  testWidgets('keeps answers on back, scores the attempt, and resets on retry',
      (tester) async {
    var accessChecks = 0;
    await _openExam(tester, checkPaidAccess: () async {
      accessChecks++;
      return true;
    });
    expect(find.text('문제 1/9'), findsOneWidget);
    final appBar = find.byType(AppBar);
    final progress = find.byType(LinearProgressIndicator);
    expect(tester.getTopLeft(progress).dy,
        greaterThan(tester.getBottomLeft(appBar).dy));
    final indicator = tester.widget<LinearProgressIndicator>(progress);
    expect(indicator.color,
        Theme.of(tester.element(progress)).colorScheme.primary);
    expect(indicator.backgroundColor,
        Theme.of(tester.element(progress)).colorScheme.surfaceContainerHighest);
    expect(indicator.borderRadius, isNotNull);
    expect(indicator.stopIndicatorRadius, 0);
    final next = find.widgetWithText(ElevatedButton, '다음 문제');
    expect(tester.widget<ElevatedButton>(next).onPressed, isNull);

    final questions = _n5Questions;
    final firstQuestion = questions.first;
    final wrongOption = (firstQuestion.correctOption + 1) % 4;
    await _selectOption(tester, firstQuestion.options[wrongOption]);
    final selectedOption = find.text(firstQuestion.options[wrongOption]);
    final selectedStyle = tester.widget<Text>(selectedOption).style;
    expect(selectedStyle?.fontWeight, FontWeight.bold);
    expect(selectedStyle?.color,
        Theme.of(tester.element(selectedOption)).colorScheme.primary);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('작성 내용을 버릴까요?'), findsOneWidget);
    await tester.tap(find.text('계속 작성'));
    await tester.pumpAndSettle();
    expect(
        tester.widget<RadioGroup<int>>(find.byType(RadioGroup<int>)).groupValue,
        wrongOption);

    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('문제 2/9'), findsOneWidget);
    await tester.tap(find.text('이전 문제'));
    await tester.pumpAndSettle();
    expect(
        tester.widget<RadioGroup<int>>(find.byType(RadioGroup<int>)).groupValue,
        wrongOption);

    await tester.tap(next);
    await tester.pumpAndSettle();
    for (var index = 1; index < questions.length; index++) {
      final question = questions[index];
      await _selectOption(tester, question.options[question.correctOption]);
      await tester.tap(
          find.text(index == questions.length - 1 ? '제출하고 채점하기' : '다음 문제'));
      await tester.pumpAndSettle();
    }

    expect(accessChecks, 1);
    expect(find.text('9문제 중 8문제 정답'), findsOneWidget);
    final score = (await MockExamHistoryStore.instance.load('guest')).single;
    expect((score.correct, score.answered, score.total), (8, 9, 9));
    expect(score.isPreview, isFalse);
    await tester.tap(find.text('문제 1 · 어휘'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget);
    final prompt = tester.widget<Text>(find.text(firstQuestion.prompt));
    final skill = tester.widget<Text>(
      find.descendant(of: sheet, matching: find.text('문제1 어휘')),
    );
    final colors = Theme.of(tester.element(sheet)).colorScheme;
    expect(prompt.style?.fontWeight, FontWeight.w400);
    expect(skill.style?.color, colors.primary);
    expect(skill.style?.fontSize, greaterThan(14));
    expect(skill.style?.fontSize, lessThan(prompt.style!.fontSize!));
    expect(find.text('문제 1 · 오답'), findsNothing);
    for (final option in firstQuestion.options) {
      expect(find.text(option), findsOneWidget);
      final optionText = tester.widget<Text>(find.text(option));
      expect(optionText.style?.fontSize,
          inExclusiveRange(13, prompt.style!.fontSize!));
    }
    expect(
        find.descendant(of: sheet, matching: find.byIcon(Icons.check_rounded)),
        findsNWidgets(2));
    final answer = tester.widget<Text>(
      find.text(firstQuestion.options[firstQuestion.correctOption]),
    );
    expect(answer.style?.color, colors.primary);
    expect(answer.style?.fontWeight, FontWeight.w700);
    expect(_reviewCheckColor(tester, firstQuestion.options[wrongOption]),
        colors.onSurface);
    expect(
      _reviewCheckColor(
          tester, firstQuestion.options[firstQuestion.correctOption]),
      colors.primary,
    );
    expect(find.text(firstQuestion.explanation.ko), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);

    final historyButton =
        find.widgetWithIcon(FloatingActionButton, Icons.insights_outlined);
    expect(tester.getBottomRight(historyButton).dy,
        lessThan(tester.getTopRight(find.text('재시도')).dy));
    await tester.tap(historyButton);
    await tester.pumpAndSettle();
    expect(find.byType(MockExamHistoryPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.text('재시도'));
    await tester.pumpAndSettle();
    expect(find.text('문제 1/9'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(next).onPressed, isNull);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('N4'), findsOneWidget);
  });

  testWidgets('confirmed full access opens question six without rendering blur',
      (tester) async {
    final access = Completer<bool>();
    await _openExam(tester, checkPaidAccess: () => access.future);
    await _answerFreeQuestions(tester, count: 4);
    final question = _n5Questions[4];
    await _selectOption(tester, question.options[question.correctOption]);
    await tester.tap(find.text('다음 문제'));
    await tester.pump();

    expect(find.text('문제 5/9'), findsOneWidget);
    expect(find.text('문제 6/9'), findsNothing);
    expect(find.byType(ImageFiltered), findsNothing);

    access.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('문제 6/9'), findsOneWidget);
    expect(find.byType(ImageFiltered), findsNothing);
    expect(find.text('프리미엄 안내'), findsNothing);
  });

  testWidgets('free attempt blurs question six and scores five answers',
      (tester) async {
    var accessChecks = 0;
    await _openExam(tester, checkPaidAccess: () async {
      accessChecks++;
      return false;
    });
    await _answerFreeQuestions(tester);

    expect(find.text('프리미엄 안내'), findsOneWidget);
    final blur = find.byType(ImageFiltered);
    expect(blur, findsOneWidget);
    expect(
      find.descendant(of: blur, matching: find.text(_n5Questions[5].prompt)),
      findsOneWidget,
    );
    final progress = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(progress.value, 6 / _n5Questions.length);

    expect(find.text('취소'), findsNothing);
    await tester.tap(find.text('결과 확인'));
    await tester.pumpAndSettle();
    expect(accessChecks, 1);
    expect(find.text('5문제 중 5문제 정답'), findsOneWidget);
    final score = (await MockExamHistoryStore.instance.load('guest')).single;
    expect((score.correct, score.answered, score.total), (5, 5, 9));
    expect(score.isPreview, isTrue);
    expect(find.byIcon(Icons.check_circle_outline), findsNWidgets(5));
    await tester.tap(find.text('문제 5 · 문법'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('문제5 문법')),
        findsOneWidget);
    expect(
        find.descendant(of: sheet, matching: find.byIcon(Icons.check_rounded)),
        findsOneWidget);
    final fifthQuestion = _n5Questions[4];
    expect(
        _reviewCheckColor(
            tester, fifthQuestion.options[fifthQuestion.correctOption]),
        Theme.of(tester.element(sheet)).colorScheme.onSurface);
    expect(find.text(fifthQuestion.explanation.ko), findsOneWidget);
    expect(find.text(_n5Questions[5].explanation.ko), findsNothing);
  });

  testWidgets('continues question six if paid access becomes active',
      (tester) async {
    var hasPaidAccess = false;
    await _openExam(tester, checkPaidAccess: () async => hasPaidAccess);
    await _answerFreeQuestions(tester);

    await tester.tap(find.text('결제하러 가기'));
    await tester.pumpAndSettle();
    hasPaidAccess = true;
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(find.text('문제 6/9'), findsOneWidget);
    expect(find.byType(ImageFiltered), findsNothing);
    await _selectOption(tester, _n5Questions[5].options.first);
    await tester.tap(find.text('다음 문제'));
    await tester.pumpAndSettle();
    expect(find.text('문제 7/9'), findsOneWidget);
  });
}

List<MockExamQuestion> get _n5Questions => practiceExams
    .firstWhere((exam) => exam.level == JLPTLevel.n5 && exam.round == 1)
    .questions;

Future<void> _openExam(
  WidgetTester tester, {
  required Future<bool> Function() checkPaidAccess,
}) async {
  await _showExamSelector(tester, checkPaidAccess: checkPaidAccess);
  await tester.tap(find.text('N5'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('1회'));
  await tester.pumpAndSettle();
}

Future<void> _showExamSelector(
  WidgetTester tester, {
  required Future<bool> Function() checkPaidAccess,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(MaterialApp(
    theme: Palette().theme(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('ko'),
    home: MockExamPage(checkPaidAccess: checkPaidAccess),
  ));
  expect(find.widgetWithIcon(FloatingActionButton, Icons.insights_outlined),
      findsOneWidget);
  final historyButton = find.byType(FloatingActionButton);
  expect(tester.getSize(historyButton), const Size.square(54));
  expect(
    tester.getBottomRight(find.byType(Scaffold)).dy -
        tester.getBottomRight(historyButton).dy,
    24,
  );
}

Future<void> _answerFreeQuestions(WidgetTester tester, {int count = 5}) async {
  for (final question in _n5Questions.take(count)) {
    await _selectOption(tester, question.options[question.correctOption]);
    await tester.tap(find.text('다음 문제'));
    await tester.pumpAndSettle();
  }
}

Future<void> _selectOption(WidgetTester tester, String text) async {
  final tile = find.widgetWithText(RadioListTile<int>, text);
  await tester.ensureVisible(tile);
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

Color? _reviewCheckColor(WidgetTester tester, String option) {
  final tile = find.widgetWithText(ListTile, option);
  final check =
      find.descendant(of: tile, matching: find.byIcon(Icons.check_rounded));
  return tester.widget<Icon>(check).color;
}
