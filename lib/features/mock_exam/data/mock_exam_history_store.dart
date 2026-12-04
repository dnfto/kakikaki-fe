import 'dart:convert';

import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockExamAttempt {
  const MockExamAttempt({
    required this.level,
    required this.completedAt,
    required this.correct,
    required this.answered,
    required this.total,
    this.round = 1,
  });

  final JLPTLevel level;
  final DateTime completedAt;
  final int correct;
  final int answered;
  final int total;
  final int round;

  bool get isPreview => answered < total;

  Map<String, Object> toJson() => {
        'level': level == JLPTLevel.etc ? 'CSAT_JAPANESE' : level.nameString,
        'round': round,
        'completedAt': completedAt.toUtc().toIso8601String(),
        'correct': correct,
        'answered': answered,
        'total': total,
      };

  static MockExamAttempt? tryDecode(String encoded) {
    try {
      final json = jsonDecode(encoded);
      if (json
          case {
            'level': final String levelCode,
            'completedAt': final String timestamp,
            'correct': final int correct,
            'answered': final int answered,
            'total': final int total,
          }) {
        final level = JLPTLevel.fromString(levelCode);
        final round = json['round'] ?? 1;
        final completedAt = DateTime.tryParse(timestamp);
        if ((level != JLPTLevel.etc || levelCode == 'CSAT_JAPANESE') &&
            completedAt != null &&
            round is int &&
            round > 0 &&
            correct >= 0 &&
            correct <= answered &&
            answered > 0 &&
            answered <= total) {
          return MockExamAttempt(
            level: level,
            completedAt: completedAt,
            correct: correct,
            answered: answered,
            total: total,
            round: round,
          );
        }
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

class MockExamHistoryStore {
  MockExamHistoryStore._();

  static final instance = MockExamHistoryStore._();

  Future<void>? _pendingWrite;

  String _key(String owner) => 'mock_exam.history.v1.$owner';

  Future<List<MockExamAttempt>> load(String owner) async {
    await _pendingWrite;
    final preferences = await SharedPreferences.getInstance();
    final history = preferences.getStringList(_key(owner)) ?? const <String>[];
    return history
        .map(MockExamAttempt.tryDecode)
        .whereType<MockExamAttempt>()
        .toList()
      ..sort((a, b) => b.completedAt.compareTo(a.completedAt));
  }

  Future<void> save(String owner, MockExamAttempt attempt) {
    final write = (_pendingWrite ?? Future<void>.value()).then((_) async {
      final preferences = await SharedPreferences.getInstance();
      final key = _key(owner);
      final history = preferences.getStringList(key) ?? const <String>[];
      if (!await preferences.setStringList(key, [
        ...history,
        jsonEncode(attempt.toJson()),
      ])) {
        throw StateError('Unable to save the mock exam score.');
      }
    });
    late final Future<void> pending;
    void clearPending() {
      if (identical(_pendingWrite, pending)) _pendingWrite = null;
    }

    pending = write.then<void>((_) => clearPending(),
        onError: (Object _) => clearPending());
    _pendingWrite = pending;
    return write;
  }
}
