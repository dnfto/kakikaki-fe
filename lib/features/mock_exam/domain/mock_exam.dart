import 'package:kakikaki/core/domain/model/jlpt_level.dart';

enum MockExamSkill { vocabulary, grammar, reading }

class MockExam {
  const MockExam(
      {required this.level, required this.questions, this.round = 1});

  final JLPTLevel level;
  final int round;
  final List<MockExamQuestion> questions;
}

class MockExamQuestion {
  const MockExamQuestion({
    required this.skill,
    required this.prompt,
    required this.options,
    required this.correctOption,
    required this.explanation,
    this.passage,
    this.source,
  });

  final MockExamSkill skill;
  final String? passage;
  final String prompt;
  final List<String> options;
  final int correctOption;
  final ({String ko, String en, String ja}) explanation;
  final ({String label, String url})? source;

  String explanationFor(String languageCode) => switch (languageCode) {
        'ko' => explanation.ko,
        'ja' => explanation.ja,
        _ => explanation.en,
      };
}
