import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/features/diary/data/source/local_diary_ai.dart';
import 'package:kakikaki/features/diary/domain/model/diary_length_limit.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/local_diary_feedback.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_item.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_recommendation_repository.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/domain/usecase/build_diary_feedback_result_usecase.dart';
import 'package:kakikaki/features/diary/domain/usecase/get_diary_feedback_usecase.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('limits count supplementary kanji as single characters', () {
    expect(DiaryLengthLimit.maximum(hasPremiumAccess: false), 100);
    expect(DiaryLengthLimit.maximum(hasPremiumAccess: true), 1000);
    expect(DiaryLengthLimit.count('日本語𠮷'), 4);
  });

  test('local feedback requires a correction and reason', () {
    final feedback = LocalDiaryFeedback.fromJson({
      'corrected': ' 友達と会いました。 ',
      'reason': '助詞を修正した',
      'terms': ['友達', ' 友達 ', '', '長' * 101, '会う', '映画', '明日'],
    });
    expect(feedback.corrected, '友達と会いました。');
    expect(feedback.terms, ['友達', '会う', '映画']);
    expect(
      () => LocalDiaryFeedback.fromJson({'corrected': '下書き'}),
      throwsFormatException,
    );
  });

  test('local AI reads native structured results and fenced JSON', () async {
    const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final ai = LocalDiaryAi();
    const feedback = {
      'corrected': '友達と映画を観に行きました。',
      'reason': '조사를 고쳤습니다.',
      'terms': ['映画'],
      'originalFurigana': '[友達](ともだち)が[映画](えいが)を観に行きました。',
      'correctedFurigana': '[友達](ともだち)と[映画](えいが)を観に行きました。',
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.arguments['language'], 'ko');
      if (call.method == 'correct') {
        expect(call.arguments['prompt'],
            contains('even if no correction was needed'));
        expect(call.arguments['prompt'], contains('correctedFurigana'));
        expect(call.arguments['structuredPrompt'], contains('[今日](きょう)'));
      }
      return switch (call.method) {
        'availability' => 'disabled',
        'correct' => feedback,
        _ => throw MissingPluginException(),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    expect(await ai.availability('ko'), LocalDiaryAiAvailability.disabled);
    final structured = await ai.correct('友達が映画を観に行きました。', 'ko');
    expect(structured.corrected, feedback['corrected']);
    expect(structured.reason, feedback['reason']);
    expect(structured.terms, feedback['terms']);
    expect(structured.originalFurigana, feedback['originalFurigana']);
    expect(structured.correctedFurigana, feedback['correctedFurigana']);

    messenger.setMockMethodCallHandler(
      channel,
      (_) async => '''```json
{"corrected":"友達と映画を観に行きました。","reason":"조사를 고쳤습니다.","terms":["映画"],"originalFurigana":"[友達](ともだち)が[映画](えいが)を観に行きました。","correctedFurigana":"[友達](ともだち)と[映画](えいが)を観に行きました。"}
```''',
    );
    final decoded = await ai.correct('友達が映画を観に行きました。', 'ko');
    expect(decoded.corrected, structured.corrected);
    expect(decoded.reason, structured.reason);
    expect(decoded.terms, structured.terms);
    expect(decoded.originalFurigana, structured.originalFurigana);
    expect(decoded.correctedFurigana, structured.correctedFurigana);
  });

  test('local AI keeps correction if optional annotated text changes it', () {
    final feedback = LocalDiaryFeedback.fromNativeResponse({
      'corrected': '本を読みました。\n楽しかったです。',
      'reason': '문장을 고쳤어요.',
      'originalFurigana': '[本](ほん)を読んだ。',
      'correctedFurigana': '[本](ほん)を[読](よ)みました。楽しかったです。',
    }, original: '本を読む。');
    expect(feedback.originalFurigana, isNull);
    expect(feedback.correctedFurigana, isNull);
    expect(feedback.corrected, '本を読みました。\n楽しかったです。');

    final invalidReading = LocalDiaryFeedback.fromNativeResponse({
      'corrected': '本を読んだ。',
      'reason': '표현을 정리했어요.',
      'originalFurigana': '[本](book)を読んだ。',
      'correctedFurigana': '[本](ほん)を[読](よ)んだ。',
    }, original: '本を読んだ。');
    expect(invalidReading.originalFurigana, isNull);
    expect(invalidReading.correctedFurigana, '[本](ほん)を[読](よ)んだ。');
  });

  test('local AI ignores prose while preserving braces and quotes in JSON', () {
    const response = r'''
Example: {"corrected":"example"}
Result: {"corrected":"今日は「{春}」を読みました。","reason":"\"春\"の表記を整えました。"}
End.
''';
    final feedback = LocalDiaryFeedback.fromNativeResponse(response);
    expect(feedback.corrected, '今日は「{春}」を読みました。');
    expect(feedback.reason, '"春"の表記を整えました。');
    expect(feedback.terms, isEmpty);
  });

  for (final code in [
    'local_ai_invalid_response',
    'local_correction_failed',
    'local_ai_input_too_long',
  ]) {
    test('local AI retries $code in plain-text mode', () async {
      const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var callCount = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'correct');
        callCount++;
        if (callCount == 1) {
          expect(call.arguments['structuredPrompt'], isA<String>());
          expect(call.arguments['structuredPrompt'], isNot(contains('JSON')));
          throw PlatformException(code: code);
        }
        expect(call.arguments['structuredPrompt'], isNull);
        expect(call.arguments['prompt'], contains('CORRECTED:'));
        return 'CORRECTED: 私の好きな本です。\n読み直しました。\nREASON: 조사를 바로잡았어요.';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final feedback = await LocalDiaryAi().correct('私が好きな本です。', 'ko');
      expect(feedback.corrected, '私の好きな本です。\n読み直しました。');
      expect(feedback.reason, '조사를 바로잡았어요.');
      expect(callCount, 2);
    });
  }

  test('local AI fails when the retry also has no usable feedback', () async {
    const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var callCount = 0;
    messenger.setMockMethodCallHandler(channel, (_) async {
      callCount++;
      return 'CORRECTED: 私の好きな本です。';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await expectLater(
      LocalDiaryAi().correct('私が好きな本です。', 'ko'),
      throwsA(LocalDiaryAiFailure.invalidResponse),
    );
    expect(callCount, 2);
  });

  test('local AI preserves native failures without retrying', () async {
    const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var callCount = 0;
    messenger.setMockMethodCallHandler(channel, (_) async {
      callCount++;
      throw PlatformException(code: 'local_ai_rejected');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await expectLater(
      LocalDiaryAi().correct('私が好きな本です。', 'ko'),
      throwsA(LocalDiaryAiFailure.rejected),
    );
    expect(callCount, 1);
  });

  test('feedback reads the latest diary state on each request', () async {
    final diaryRepository = _DiaryRepository();
    final recommendations = _Recommendations();
    final getFeedback = GetDiaryFeedbackUseCase(
      BuildDiaryFeedbackResultUseCase(recommendations),
      diaryRepository,
    );

    final pending = await getFeedback('diary');
    expect(pending.status, FeedbackProcessStatus.processing);
    expect(pending.result, isNull);
    expect(recommendations.reads, 0);

    diaryRepository.diary = diaryRepository.diary.copyWith(
      feedbackStatus: 'completed',
      correctedContent: '今日は暑かった。',
    );
    final completed = await getFeedback('diary');
    expect(completed.status, FeedbackProcessStatus.completed);
    expect(completed.result?.correctedText, '今日は暑かった。');
    expect(completed.result?.analysisFailed, false);
    expect(completed.result?.recommendationsUnavailable, false);
    expect(recommendations.reads, 1);

    diaryRepository.diary = diaryRepository.diary.copyWith(
      feedbackStatus: 'failed',
      correctedContent: null,
    );
    final failed = await getFeedback('diary');
    expect(failed.status, FeedbackProcessStatus.failed);
    expect(failed.result?.correctedText, diaryRepository.diary.content);
    expect(failed.result?.analysisFailed, true);
    expect(recommendations.reads, 1);
  });

  test('feedback requires a completed status and usable correction', () {
    final diary = _DiaryRepository().diary;
    for (final status in ['completed', 'failed', 'unknown', null]) {
      expect(
        GetDiaryFeedbackUseCase.statusFor(
            diary.copyWith(feedbackStatus: status)),
        FeedbackProcessStatus.failed,
      );
    }
    expect(
      GetDiaryFeedbackUseCase.statusFor(diary.copyWith(
        feedbackStatus: null,
        correctedContent: '今日は暑かった。',
      )),
      FeedbackProcessStatus.completed,
    );
  });

  test('completed correction is usable if recommendations cannot load',
      () async {
    final repository = _DiaryRepository();
    repository.diary = repository.diary.copyWith(
      feedbackStatus: 'completed',
      correctedContent: '今日は暑かった。',
    );
    final recommendations = _Recommendations()..unavailable = true;
    final load = GetDiaryFeedbackUseCase(
        BuildDiaryFeedbackResultUseCase(recommendations), repository);

    final response = await load('diary');
    expect(response.status, FeedbackProcessStatus.completed);
    expect(response.result?.correctedText, '今日は暑かった。');
    expect(response.result?.recommendations, isEmpty);
    expect(response.result?.recommendationsUnavailable, true);
  });
}

class _DiaryRepository extends Fake implements DiaryRepository {
  var diary = DiaryListItem(
    id: 'diary',
    createdAt: DateTime.utc(2026, 12, 2),
    content: '今日暑かった。',
    feedbackStatus: 'pending',
  );

  @override
  Future<DiaryListItem> getDiary(String diaryId) async => diary;
}

class _Recommendations extends Fake implements DiaryRecommendationRepository {
  int reads = 0;
  bool unavailable = false;

  @override
  Future<List<DiaryRecommendationItem>> fetchRecommendationsByDiaryId({
    required String diaryId,
  }) async {
    reads++;
    if (unavailable) throw TimeoutException('Could not load recommendations');
    return [];
  }
}
