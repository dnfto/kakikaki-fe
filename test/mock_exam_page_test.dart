import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/app/constants/palette.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/mock_exam/data/mock_exam_history_store.dart';
import 'package:kakikaki/features/mock_exam/data/mock_exam_pack.dart';
import 'package:kakikaki/features/mock_exam/data/practice_exams.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_failure.dart';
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

  testWidgets('long round lists scroll internally and show saved attempts',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await MockExamHistoryStore.instance.save(
        'guest',
        MockExamAttempt(
          level: JLPTLevel.n5,
          round: 1001,
          completedAt: DateTime(2026, 12, 10),
          correct: 5,
          answered: 5,
          total: 25,
        ));
    final downloaded = [
      for (var round = 1001; round <= 1100; round++)
        MockExam(level: JLPTLevel.n5, round: round, questions: _n5Questions),
    ];
    await tester.pumpWidget(MaterialApp(
      theme: Palette().theme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: MockExamPage(pack: _ExamPack(downloaded)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('N5'));
    await tester.pumpAndSettle();
    final list =
        find.byKey(const PageStorageKey(('mock-exam-rounds', JLPTLevel.n5)));
    expect(tester.getSize(list).height, lessThanOrEqualTo(320));
    expect(
        find.descendant(
            of: find.widgetWithText(ListTile, '실전 유형 1회'),
            matching: find.text('응시 완료')),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.widgetWithText(ListTile, '실전 유형 2회'),
            matching: find.text('미응시')),
        findsOneWidget);
    final header = tester.getTopLeft(find.text('N5'));
    await tester.drag(list, const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('N5')), header);
    expect(
        tester
            .state<ScrollableState>(
                find.descendant(of: list, matching: find.byType(Scrollable)))
            .position
            .pixels,
        greaterThan(0));
    expect(find.byType(Scrollbar), findsOneWidget);
  });

  testWidgets('short legacy rounds are hidden, but old history is retained',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = MockExamHistoryStore.instance;
    await store.save(
        'guest',
        MockExamAttempt(
          level: JLPTLevel.n5,
          round: 1,
          completedAt: DateTime(2026, 12, 10),
          correct: 5,
          answered: 5,
          total: 9,
        ));
    final pack = _ExamPack([...practiceExams, ..._bank]);
    await _pumpSelector(tester, pack);
    await tester.tap(find.text('N5'));
    await tester.pumpAndSettle();
    final revised = find.widgetWithText(ListTile, '실전 유형 1회');
    expect(find.descendant(of: revised, matching: find.text('미응시')),
        findsOneWidget);
    expect(find.widgetWithText(ListTile, '1회'), findsNothing);
    expect(find.textContaining('기초 연습'), findsNothing);
    expect(await store.load('guest'), hasLength(1));
    expect(find.byKey(const ValueKey('mock-exam-download-all')), findsNothing);
    expect(find.byKey(const ValueKey(('mock-exam-download', JLPTLevel.n5))),
        findsNothing);
    await tester.tap(revised);
    await tester.pumpAndSettle();
    expect(find.text('N5 모의고사 · 실전 유형 1회'), findsOneWidget);
  });

  testWidgets('downloads only chosen category and hides installed actions',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final pack = _ExamPack([]);
    await _pumpSelector(tester, pack);
    final all = find.byKey(const ValueKey('mock-exam-download-all'));
    expect(all, findsOneWidget);
    await tester.tap(find.text('N5'));
    await tester.pumpAndSettle();
    final n5Action =
        find.byKey(const ValueKey(('mock-exam-download', JLPTLevel.n5)));
    expect(n5Action, findsOneWidget);
    await tester.tap(n5Action);
    await tester.pumpAndSettle();
    expect(pack.requests, [JLPTLevel.n5]);
    expect(n5Action, findsNothing);
    expect(find.text('실전 유형 1회'), findsOneWidget);
    expect(all, findsOneWidget);
    await tester.tap(find.text('N5'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('N4'));
    await tester.pumpAndSettle();
    final n4Action =
        find.byKey(const ValueKey(('mock-exam-download', JLPTLevel.n4)));
    expect(n4Action, findsOneWidget);
    pack.failures.add(JLPTLevel.n4);
    await tester.tap(n4Action);
    await tester.pumpAndSettle();
    expect(n4Action, findsOneWidget);
    expect(pack.requests, [JLPTLevel.n5, JLPTLevel.n4]);
    expect(pack.exams.where((e) => e.level == JLPTLevel.n5), hasLength(4));
    pack.failures.clear();
    // The global action must not download the installed N5 again.
    await tester.ensureVisible(all);
    await tester.pumpAndSettle();
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(pack.requests, [
      JLPTLevel.n5,
      JLPTLevel.n4,
      JLPTLevel.n4,
      JLPTLevel.n3,
      JLPTLevel.n2,
      JLPTLevel.n1,
      JLPTLevel.etc
    ]);
    expect(all, findsNothing);
    expect(n4Action, findsNothing);
    expect(pack.exams.length, 24);
    // Reopen a selector using the same installed cache; no download appears.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await _pumpSelector(tester, pack);
    expect(all, findsNothing);
    expect(find.text('다운로드 완료'), findsNWidgets(6));
  });

  testWidgets('downloaded CSAT round has 30 questions and five options',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    final bytes = gzip.decode(
        File('supabase/learning/mock-exams-v2.json.gz').readAsBytesSync());
    final bank = MockExamPack.decode(utf8.decode(bytes));
    final csat = bank.firstWhere((e) => e.level == JLPTLevel.etc);
    await tester.pumpWidget(MaterialApp(
      theme: Palette().theme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: MockExamPage(pack: _ExamPack(bank)),
    ));
    await tester.pumpAndSettle();
    final category = find.text('수능 일본어Ⅰ');
    await tester.scrollUntilVisible(category, 180,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(category);
    await tester.pumpAndSettle();
    await tester.tap(category);
    await tester.pumpAndSettle();
    final first = find.text('실전 유형 1회');
    await tester.scrollUntilVisible(first, 120,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(first);
    await tester.pumpAndSettle();
    await tester.tap(first);
    await tester.pumpAndSettle();
    expect(find.text('수능 일본어Ⅰ · 실전 유형 1회'), findsOneWidget);
    expect(find.text('문제 1/30'), findsOneWidget);
    expect(find.text(csat.questions.first.prompt), findsOneWidget);
    expect(find.byType(RadioListTile<int>), findsNWidgets(5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('bottom category opens fully and last round is reachable by drag',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    final bytes = gzip.decode(
        File('supabase/learning/mock-exams-v2.json.gz').readAsBytesSync());
    final bank = MockExamPack.decode(utf8.decode(bytes));
    await tester.pumpWidget(MaterialApp(
      theme: Palette().theme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: MockExamPage(pack: _ExamPack(bank)),
    ));
    await tester.pumpAndSettle();

    // Reach the last category with an ordinary drag on the outer page.
    final outer = find.byType(Scrollable).first;
    await tester.dragFrom(
        tester.getTopLeft(outer) + const Offset(8, 80), const Offset(0, -800));
    await tester.pumpAndSettle();
    final category = find.text('수능 일본어Ⅰ').hitTestable();
    expect(category, findsOneWidget);
    await tester.tap(category);
    await tester.pumpAndSettle();

    // Opening near the bottom must reveal the entire inner scroll viewport.
    // Test-driven ensureVisible/scrollUntilVisible would hide the bug.
    final list =
        find.byKey(const PageStorageKey(('mock-exam-rounds', JLPTLevel.etc)));
    final viewport = tester.getRect(outer);
    final rounds = tester.getRect(list);
    expect(rounds.top, greaterThanOrEqualTo(viewport.top - 1));
    expect(rounds.bottom, lessThanOrEqualTo(viewport.bottom - 70));
    final last = find
        .descendant(
          of: list,
          matching: find.widgetWithText(ListTile, '실전 유형 4회'),
        )
        .hitTestable();
    for (var i = 0; i < 5 && last.evaluate().isEmpty; i++) {
      await tester.dragFrom(
          rounds.centerLeft + const Offset(35, 0), const Offset(0, -160));
      await tester.pumpAndSettle();
    }
    expect(last, findsOneWidget);
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(find.text('수능 일본어Ⅰ · 실전 유형 4회'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens a chosen round from its level or CSAT category',
      (tester) async {
    await _showExamSelector(tester, checkPaidAccess: () async => true);
    expect(find.text('실전 유형 1회'), findsNothing);

    final n5 = find.text('N5');
    await tester.tap(n5);
    await tester.pumpAndSettle();
    expect(find.text('실전 유형 1회'), findsOneWidget);
    expect(find.text('실전 유형 2회'), findsOneWidget);
    expect(find.byType(RadioListTile<int>), findsNothing);

    final secondRound = _bank
        .firstWhere((exam) => exam.level == JLPTLevel.n5 && exam.round == 1002);
    await tester.tap(find.text('실전 유형 2회'));
    await tester.pumpAndSettle();
    expect(find.text('N5 모의고사 · 실전 유형 2회'), findsOneWidget);
    expect(find.text(secondRound.questions.first.prompt), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(n5);
    await tester.pumpAndSettle();

    final csat = find.text('수능 일본어Ⅰ');
    await tester.scrollUntilVisible(csat, 140,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(csat);
    await tester.pumpAndSettle();
    final firstRound = find.text('실전 유형 1회');
    await tester.ensureVisible(firstRound);
    await tester.tap(firstRound);
    await tester.pumpAndSettle();
    expect(find.text('수능 일본어Ⅰ · 실전 유형 1회'), findsOneWidget);
    expect(find.byType(RadioListTile<int>), findsNWidgets(5));
  });

  testWidgets('keeps answers on back, scores the attempt, and resets on retry',
      (tester) async {
    var accessChecks = 0;
    await _openExam(tester, checkPaidAccess: () async {
      accessChecks++;
      return true;
    });
    expect(find.text('문제 1/25'), findsOneWidget);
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
    expect(find.text('문제 2/25'), findsOneWidget);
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
    expect(find.text('25문제 중 24문제 정답'), findsOneWidget);
    final score = (await MockExamHistoryStore.instance.load('guest')).single;
    expect((score.correct, score.answered, score.total), (24, 25, 25));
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

    final sourcedQuestion = questions.last;
    expect(sourcedQuestion.source, isNull);
    final sourcedReview = find.text('문제 25 · 독해');
    await tester.scrollUntilVisible(sourcedReview, 200);
    await tester.tap(sourcedReview);
    await tester.pumpAndSettle();
    expect(find.text(sourcedQuestion.explanation.ko), findsOneWidget);
    expect(find.textContaining('출처'), findsNothing);
    expect(find.textContaining('OpenJLPT contributors'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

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
    expect(find.text('문제 1/25'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(next).onPressed, isNull);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('N4'), findsOneWidget);
    expect(
        find.descendant(
            of: find.widgetWithText(ListTile, '실전 유형 1회'),
            matching: find.text('응시 완료')),
        findsOneWidget);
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

    expect(find.text('문제 5/25'), findsOneWidget);
    expect(find.text('문제 6/25'), findsNothing);
    expect(find.byType(ImageFiltered), findsNothing);

    access.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('문제 6/25'), findsOneWidget);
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
    expect((score.correct, score.answered, score.total), (5, 5, 25));
    expect(score.isPreview, isTrue);
    expect(find.byIcon(Icons.check_circle_outline), findsNWidgets(5));
    await tester.tap(find.text('문제 5 · 어휘'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('문제5 어휘')),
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
    expect(find.text('문제 6/25'), findsOneWidget);
    expect(find.byType(ImageFiltered), findsNothing);
    await _selectOption(tester, _n5Questions[5].options.first);
    await tester.tap(find.text('다음 문제'));
    await tester.pumpAndSettle();
    expect(find.text('문제 7/25'), findsOneWidget);
  });
}

final _bank = MockExamPack.decode(utf8.decode(gzip.decode(
    File('supabase/learning/mock-exams-v2.json.gz').readAsBytesSync())));
List<MockExamQuestion> get _n5Questions => _bank
    .firstWhere((exam) => exam.level == JLPTLevel.n5 && exam.round == 1001)
    .questions;

Future<void> _openExam(
  WidgetTester tester, {
  required Future<bool> Function() checkPaidAccess,
}) async {
  await _showExamSelector(tester, checkPaidAccess: checkPaidAccess);
  await tester.tap(find.text('N5'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('실전 유형 1회'));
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
    home:
        MockExamPage(checkPaidAccess: checkPaidAccess, pack: _ExamPack(_bank)),
  ));
  await tester.pumpAndSettle();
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

Future<void> _pumpSelector(WidgetTester tester, _ExamPack pack) async {
  await tester.pumpWidget(MaterialApp(
    theme: Palette().theme(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('ko'),
    home: MockExamPage(pack: pack, checkPaidAccess: () async => false),
  ));
  await tester.pumpAndSettle();
}

class _ExamPack extends Fake implements MockExamPack {
  _ExamPack(List<MockExam> initial) : exams = [...initial];
  final List<MockExam> exams;
  final requests = <JLPTLevel?>[];
  final failures = <JLPTLevel>{};
  @override
  Future<List<MockExam>> load() async => [...exams];
  @override
  Future<List<MockExam>> install({JLPTLevel? level}) async {
    requests.add(level);
    if (failures.contains(level)) throw DictionaryFailure.downloadFailed;
    final installed =
        _bank.where((exam) => level == null || exam.level == level).toList();
    exams.removeWhere((exam) => level == null || exam.level == level);
    exams.addAll(installed);
    return installed;
  }
}
