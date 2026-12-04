import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/mock_exam/data/mock_exam_history_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('serializes overlapping writes and keeps history scoped to the owner',
      () async {
    SharedPreferences.setMockInitialValues({
      'mock_exam.history.v1.member.one': ['broken record'],
    });
    final store = MockExamHistoryStore.instance;
    final first = MockExamAttempt(
      level: JLPTLevel.n5,
      completedAt: DateTime.utc(2026, 12, 4, 12),
      correct: 3,
      answered: 5,
      total: 9,
    );
    final second = MockExamAttempt(
      level: JLPTLevel.n5,
      completedAt: DateTime.utc(2026, 12, 4, 13),
      correct: 8,
      answered: 9,
      total: 9,
    );

    await Future.wait([
      store.save('member.one', first),
      store.save('member.one', second),
      store.save('member.two', first),
    ]);

    final history = await store.load('member.one');
    expect(history.map((attempt) => attempt.correct), [8, 3]);
    expect(history.map((attempt) => attempt.isPreview), [false, true]);
    expect(history.last.completedAt, first.completedAt);
    expect(await store.load('member.two'), hasLength(1));
    expect(await store.load('guest'), isEmpty);
  });

  test('keeps existing records as round one and retains new exam identities',
      () async {
    const owner = 'member.rounds';
    SharedPreferences.setMockInitialValues({
      'mock_exam.history.v1.$owner': [
        '{"level":"N4","completedAt":"2026-12-04T12:00:00Z","correct":4,"answered":5,"total":9}',
      ],
    });
    final store = MockExamHistoryStore.instance;
    await store.save(
      owner,
      MockExamAttempt(
        level: JLPTLevel.etc,
        completedAt: DateTime.utc(2026, 12, 5),
        correct: 7,
        answered: 8,
        total: 8,
        round: 2,
      ),
    );

    final history = await store.load(owner);
    expect(history.map((attempt) => (attempt.level, attempt.round)), [
      (JLPTLevel.etc, 2),
      (JLPTLevel.n4, 1),
    ]);
  });
}
