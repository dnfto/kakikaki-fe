import 'package:kakikaki/core/domain/model/jlpt_level.dart';

enum MockExamSkill { vocabulary, grammar, reading }

class MockExam {
  /// Revised content uses a disjoint identity range, so previous scores never
  /// mark changed question sets as already completed.
  static const revisedRoundOffset = 1000;

  bool get isRevised => round > revisedRoundOffset;

  /// Only full-length revised practice sets are shown as mock exams.
  bool get isFullPractice =>
      isRevised && questions.length >= (level == JLPTLevel.etc ? 30 : 25);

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
