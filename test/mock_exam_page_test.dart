import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/app/constants/palette.dart';
import 'package:kakikaki/features/mock_exam/data/practice_exams.dart';
import 'package:kakikaki/features/mock_exam/domain/mock_exam.dart';
import 'package:kakikaki/features/mock_exam/presentation/page/mock_exam_page.dart';
import 'package:kakikaki/l10n/app_localizations.dart';

void main() {
  test('both levels include valid multiple-choice items for every skill', () {
    expect(practiceExams, hasLength(2));
    for (final exam in practiceExams) {
      expect(exam.questions, hasLength(9));
      expect(exam.questions.map((question) => question.skill).toSet(),
          MockExamSkill.values.toSet());
      for (final question in exam.questions) {
        expect(question.options.toSet(), hasLength(4));
        expect(question.correctOption, inInclusiveRange(0, 3));
        for (final language in ['ko', 'en', 'ja']) {
          expect(question.explanationFor(language), isNotEmpty);
        }
      }
    }
  });

  testWidgets('keeps answers on back, scores the attempt, and resets on retry',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: Palette().theme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: const MockExamPage(),
    ));

    await tester.tap(find.text('N5'));
    await tester.pumpAndSettle();
    expect(find.text('문제 1/9'), findsOneWidget);
    final next = find.widgetWithText(ElevatedButton, '다음 문제');
    expect(tester.widget<ElevatedButton>(next).onPressed, isNull);

    final questions = practiceExams.first.questions;
    final firstQuestion = questions.first;
    final wrongOption = (firstQuestion.correctOption + 1) % 4;
    await _selectOption(tester, firstQuestion.options[wrongOption]);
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

    expect(find.text('9문제 중 8문제 정답'), findsOneWidget);
    await tester.tap(find.text('문제 1 · 오답'));
    await tester.pumpAndSettle();
    expect(find.text('내 답안 · ${firstQuestion.options[wrongOption]}'),
        findsOneWidget);
    expect(
        find.text('정답 · ${firstQuestion.options[firstQuestion.correctOption]}'),
        findsOneWidget);
    expect(find.text(firstQuestion.explanation.ko), findsOneWidget);

    await tester.tap(find.text('재시도'));
    await tester.pumpAndSettle();
    expect(find.text('문제 1/9'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(next).onPressed, isNull);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('N4'), findsOneWidget);
  });
}

Future<void> _selectOption(WidgetTester tester, String text) async {
  final tile = find.widgetWithText(RadioListTile<int>, text);
  await tester.ensureVisible(tile);
  await tester.tap(tile);
  await tester.pumpAndSettle();
}
