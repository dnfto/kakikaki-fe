import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/diary/data/repository/diary_recommendation_repository_impl.dart';
import 'package:kakikaki/features/diary/data/source/bookmark_remote_data_source.dart';
import 'package:kakikaki/features/diary/data/source/diary_recommendation_remote_data_source.dart';
import 'package:kakikaki/features/diary/data/source/diary_remote_data_source.dart';
import 'package:kakikaki/features/diary/data/source/local_diary_ai.dart';
import 'package:kakikaki/features/diary/domain/model/diary_length_limit.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';
import 'package:kakikaki/features/diary/domain/model/local_diary_feedback.dart';
import 'package:kakikaki/features/diary/domain/model/spelling_feedback_item.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_recommendation_repository.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/domain/usecase/build_diary_feedback_result_usecase.dart';
import 'package:kakikaki/features/diary/domain/usecase/get_diary_feedback_usecase.dart';
import 'package:kakikaki/features/points/domain/points_summary.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('skipped feedback is completed without loading recommendations',
      () async {
    final diaries = _DiaryRepository();
    diaries.diary = diaries.diary.copyWith(
      feedbackStatus: 'completed',
      feedbackSource: 'none',
    );
    final recommendations = _Recommendations();
    final load = GetDiaryFeedbackUseCase(
      BuildDiaryFeedbackResultUseCase(recommendations),
      diaries,
    );
    final response = await load('diary');
    expect(response.status, FeedbackProcessStatus.completed);
    expect(response.result!.feedbackSkipped, isTrue);
    expect(response.result!.analysisFailed, isFalse);
    expect(response.result!.originalText, diaries.diary.content);
    expect(recommendations.reads, 0);
  });

  test(
      'old feedback removes orphan kanji brackets without changing authored text or valid readings',
      () async {
    const input = '[日記] 今日は学校で本を読む。';
    final result = await BuildDiaryFeedbackResultUseCase(_Recommendations())(
      diaryId: 'diary',
      createdAt: DateTime(2026),
      content: input,
      correctedContent: '[日記] [今日]は［学校］で[本]を[読]む。',
      contentFurigana: '[日記] [今日](きょう)は[学校]で本を読む。',
      correctedContentFurigana: '[日記] [今日](きょう)は［学校］で[本]()を[読](よ)む。',
      correctionNotes: [
        {'original': '学校', 'corrected': '[学校]', 'reason': 'markup only'},
        {'original': '本', 'corrected': '本', 'reason': '[本]을 읽다'},
      ],
      analysisFailed: false,
    );
    expect(result.originalText, input);
    expect(result.correctedText, input);
    expect(result.contentFurigana, '[日記] [今日](きょう)は学校で本を読む。');
    expect(result.correctedContentFurigana, '[日記] [今日](きょう)は学校で本を[読](よ)む。');
    expect(result.spellingFeedback, isEmpty);
  });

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
      'spellingFeedback': [
        {'original': '友達が', 'corrected': '友達と', 'reason': '함께한 상대는 と로 표시해요.'},
      ],
      'recommendations': [
        {'type': 'word', 'word': '映画', 'reading': 'えいが', 'pos': 'noun'},
        {'type': 'grammar', 'word': '〜に行く', 'reading': 'にいく', 'pos': 'etc'},
      ],
      'originalFurigana': '[友達](ともだち)が[映画](えいが)を観に行きました。',
      'correctedFurigana': '[友達](ともだち)と[映画](えいが)を観に行きました。',
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.arguments['language'], 'ko');
      if (call.method == 'correct') {
        expect(call.arguments['prompt'], contains('Use N4 or N5 expressions'));
        expect(call.arguments['prompt'], contains('correctedFurigana'));
        expect(call.arguments['structuredPrompt'], contains('[今日](きょう)'));
        expect(call.arguments['structuredPrompt'],
            contains('Explain each meaningful change'));
        expect(
            call.arguments['structuredPrompt'], contains('N2, N3, N1, N4, N5'));
        expect(call.arguments['structuredPrompt'],
            contains('natural alternatives for a specific phrase'));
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
    expect(structured.terms, ['映画']);
    expect(structured.originalFurigana, feedback['originalFurigana']);
    expect(structured.correctedFurigana, feedback['correctedFurigana']);
    expect(structured.spellingFeedback.single.toJson(),
        (feedback['spellingFeedback'] as List).single);
    expect(structured.recommendations.last.word, '〜に行く');

    messenger.setMockMethodCallHandler(
      channel,
      (_) async => '```json\n${jsonEncode(feedback)}\n```',
    );
    final decoded = await ai.correct('友達が映画を観に行きました。', 'ko');
    expect(decoded.corrected, structured.corrected);
    expect(decoded.reason, structured.reason);
    expect(decoded.terms, structured.terms);
    expect(decoded.originalFurigana, structured.originalFurigana);
    expect(decoded.correctedFurigana, structured.correctedFurigana);
    expect(decoded.spellingFeedback, structured.spellingFeedback);
    expect(decoded.recommendations, structured.recommendations);
  });

  for (final (language, languageName, localizedReason, wrongReason) in [
    (
      'ko',
      'Korean',
      '시간 표현 뒤의 「に」를 뺐어요.',
      'The time expression needs no particle.'
    ),
    ('ja', 'Japanese', '時を表す「昨日」に助詞は不要です。', '시간 표현 뒤의 조사를 뺐어요.'),
    ('en', 'English', 'Remove 「に」 after 「昨日」.', '時を表す言葉の後ろの助詞を外しました。'),
  ]) {
    test('uses the selected $languageName for every local explanation',
        () async {
      const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
      const original = '昨日に本が読みました。';
      const corrected = '昨日本を読みました。';
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var callCount = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        callCount++;
        expect(call.arguments['language'], language);
        for (final key in ['prompt', 'structuredPrompt']) {
          expect(call.arguments[key],
              contains('change reason in $languageName only'));
          expect(call.arguments[key],
              contains('corrected diary in plain Japanese'));
        }
        return {
          'corrected': corrected,
          'reason': wrongReason,
          'spellingFeedback': [
            {'original': '昨日に', 'corrected': '昨日', 'reason': localizedReason},
            {'original': '本が', 'corrected': '本を', 'reason': wrongReason},
          ],
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final feedback = await LocalDiaryAi().correct(original, language);
      expect(feedback.corrected, corrected);
      expect(feedback.reason, localizedReason);
      expect(feedback.spellingFeedback.single.reason, localizedReason);
      expect(callCount, 1);
    });
  }

  test('keeps a compact correction if the explanation uses another language',
      () async {
    const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var callCount = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      callCount++;
      if (callCount == 1) {
        throw PlatformException(code: 'local_ai_invalid_response');
      }
      expect(call.arguments['language'], 'en');
      expect(call.arguments['basicStructuredPrompt'],
          contains('change reason in English only'));
      return 'CORRECTED: 昨日本を読みました。\nREASON: 文法を直しました。';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final feedback = await LocalDiaryAi().correct('昨日に本を読みました。', 'en');
    expect(feedback.corrected, '昨日本を読みました。');
    expect(feedback.reason,
        'On-device AI generated the correction. No detailed explanation was generated.');
    expect(callCount, 2);
  });

  test(
      'local AI keeps exact change fragments, including insertions and deletions',
      () {
    final feedback = LocalDiaryFeedback.fromNativeResponse({
      'corrected': '本を読む。',
      'spellingFeedback': [
        {'original': 'に', 'corrected': '', 'reason': '불필요한 조사를 뺐어요.'},
        {'original': '', 'corrected': 'を', 'reason': '목적격 조사예요.'},
        {'original': '猫', 'corrected': '犬', 'reason': '지어낸 수정입니다.'},
        {'original': '本', 'corrected': '本', 'reason': '같은 항목입니다.'},
      ],
      'recommendations': [
        {'type': 'word', 'word': '読む', 'reading': 'よむ', 'pos': 'verb'},
        {'type': 'grammar', 'word': '~を読む', 'reading': 'をよむ', 'pos': 'foo'},
        {'type': 'grammar', 'word': '〜を読む', 'reading': 'をよむ', 'pos': 'etc'},
        {'type': 'word', 'word': 'plain English', 'reading': 'x', 'pos': 'etc'},
      ],
    }, original: '本に読む。');
    expect(feedback.reason, '불필요한 조사를 뺐어요.');
    expect(
        feedback.spellingFeedback
            .map((note) => [note.original, note.corrected]),
        [
          ['に', ''],
          ['', 'を']
        ]);
    expect(feedback.recommendations.map((item) => item.word), ['読む', '〜を読む']);
    expect(feedback.recommendations.last.pos, 'etc');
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
        expect(call.arguments['basicStructuredPrompt'],
            isNot(contains('spellingFeedback')));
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

  test('keeps valid furigana from compact iOS correction', () async {
    const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
    const original = '昨日は本に読みました。';
    const corrected = '昨日は本を読みました。';
    const originalFurigana = '[昨日](きのう)は[本](ほん)に[読](よ)みました。';
    const correctedFurigana = '[昨日](きのう)は[本](ほん)を[読](よ)みました。';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var callCount = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      callCount++;
      if (callCount == 1) {
        throw PlatformException(code: 'local_correction_failed');
      }
      final compactPrompt = call.arguments['basicStructuredPrompt'];
      expect(compactPrompt, contains('originalFurigana'));
      expect(compactPrompt, contains('correctedFurigana'));
      expect(compactPrompt, isNot(contains('spellingFeedback')));
      expect(call.arguments['prompt'], isNot(contains('Furigana')));
      return {
        'corrected': corrected,
        'reason': '목적어의 조사를 を로 바꿨어요.',
        'originalFurigana': originalFurigana,
        'correctedFurigana': correctedFurigana,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final feedback = await LocalDiaryAi().correct(original, 'ko');
    expect(feedback.corrected, corrected);
    expect(feedback.originalFurigana, originalFurigana);
    expect(feedback.correctedFurigana, correctedFurigana);
    expect(callCount, 2);
  });

  test('keeps a complete correction when only the optional JSON tail is cut',
      () async {
    const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var callCount = 0;
    messenger.setMockMethodCallHandler(channel, (_) async {
      callCount++;
      return '{"corrected":"昨日は友達と映画を見ました。",'
          '"reason":"함께한 상대는 と를 써요.","recommendations":[{"type":';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final feedback = await LocalDiaryAi().correct('昨日は友達に映画を見ました。', 'ko');
    expect(feedback.corrected, '昨日は友達と映画を見ました。');
    expect(feedback.reason, '함께한 상대는 と를 써요.');
    expect(callCount, 1);
  });

  test('reads localized formatted labels without dropping diary lines', () {
    final feedback = LocalDiaryFeedback.fromNativeResponse('''
**교정문**：
昨日は友達と映画を見ました。

映画は面白かったです。
**수정 이유**：
조사와 형용사 활용을 수정했어요.
''', allowPlainText: true);

    expect(feedback.corrected, '昨日は友達と映画を見ました。\n\n映画は面白かったです。');
    expect(feedback.reason, '조사와 형용사 활용을 수정했어요.');
  });

  test('uses native plain text after both structured attempts fail', () async {
    const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
    const original = '昨日は友達に映画を見ました。\n映画は面白いでした';
    const corrected = '昨日は友達と映画を見ました。\n\n映画は面白かったです';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var callCount = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      callCount++;
      if (callCount == 1) {
        expect(call.arguments['structuredPrompt'], isA<String>());
        throw PlatformException(code: 'local_ai_invalid_response');
      }
      if (callCount == 2) {
        expect(call.arguments['basicStructuredPrompt'], isA<String>());
        return '{"corrected":"途中で';
      }
      expect(call.arguments['structuredPrompt'], isNull);
      expect(call.arguments['basicStructuredPrompt'], isNull);
      expect(
          call.arguments['prompt'], contains('<diary>\n$original\n</diary>'));
      return corrected;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final feedback = await LocalDiaryAi().correct(original, 'ko');
    expect(feedback.corrected, corrected);
    expect(feedback.reason, '기기 AI가 교정문을 만들었어요. 자세한 수정 이유는 생성되지 않았어요.');
    expect(callCount, 3);
  });

  test('rejects a text-only response missing a diary line', () {
    expect(
      () => LocalDiaryFeedback.fromNativeResponse(
        '昨日は友達と映画を見ました。',
        original: '昨日は友達に映画を見ました。\n映画は面白いでした。',
        allowUnlabelledCorrection: true,
        fallbackReason: '자세한 수정 이유는 생성되지 않았어요.',
      ),
      throwsFormatException,
    );
  });

  test('does not complete feedback from a plain echo of the source', () async {
    const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
    const original = '私が好きな本です。';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var callCount = 0;
    messenger.setMockMethodCallHandler(channel, (_) async {
      callCount++;
      return callCount < 3 ? 'CORRECTED: 私の好きな本です。' : original;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await expectLater(
      LocalDiaryAi().correct(original, 'ko'),
      throwsA(LocalDiaryAiFailure.invalidResponse),
    );
    expect(callCount, 3);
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

  test('partial and mismatched updates fall back to the current database row',
      () async {
    final repo = _DiaryRepository();
    final get = GetDiaryFeedbackUseCase(
        BuildDiaryFeedbackResultUseCase(_Recommendations()), repo);
    final partial = repo.diary.copyWith(
      feedbackStatus: 'completed',
      correctedContent: '今日は暑かった。',
    );
    final unrelated = partial.copyWith(
      id: 'other',
      correctionNotes: const [],
      contentFurigana: '',
      correctedContentFurigana: '',
    );
    for (final update in [partial, unrelated]) {
      final response = await get.fromUpdate('diary', update);
      expect(response.status, FeedbackProcessStatus.processing);
    }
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

  test('mixed recommendations use one read and two parallel bookmark reads',
      () async {
    final requests = <Uri>[];
    final supabase = await Supabase.initialize(
      url: 'https://example.test',
      publishableKey: 'test-key',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
      httpClient: MockClient((request) async {
        requests.add(request.url);
        final query = request.url.queryParameters;
        if (query.containsKey('is_bookmarked')) {
          final saved = query['item_type'] == 'eq.word';
          return http.Response(
            saved ? '[{"vocabulary":{"word":"車"}}]' : '[]',
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
            request: request,
          );
        }
        return http.Response(
          jsonEncode([
            {
              'word_id': 1,
              'vocabulary': {
                'word': '車',
                'level': ['N5']
              }
            },
            {
              'grammar_id': 2,
              'grammar': {'title': '〜に応じて', 'level': 'N2'}
            },
          ]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: request,
        );
      }),
    );
    addTearDown(() async {
      SupabaseUtils.isInitialized = false;
      await supabase.dispose();
    });
    final results = await DiaryRecommendationRepositoryImpl(
      DiaryRecommendationRemoteDataSource(),
    ).fetchRecommendationsByDiaryId(diaryId: 'diary');
    expect(requests.single.path, '/rest/v1/user_recommendations');
    expect(requests.single.queryParameters['diary_id'], 'eq.diary');
    final fields = requests.single.queryParameters['select'];
    expect(fields, contains('vocabulary('));
    expect(fields, contains('grammar('));
    expect(results.map((item) => item.word), ['〜に応じて', '車']);
    final bookmarks = BookmarkRemoteDataSource();
    requests.clear();
    expect(
        await bookmarks.fetchBookmarkedIndices(
          diaryId: 'diary',
          userId: 'owner',
          recommendations: [...results, results.last],
        ),
        {1, 2});
    expect(requests, hasLength(2));
    for (final uri in requests) {
      expect(uri.path, '/rest/v1/user_recommendations');
      final params = uri.queryParameters;
      expect(params['user_id'], 'eq.owner');
      expect(params['is_bookmarked'], 'eq.true');
      final word = params['item_type'] == 'eq.word';
      expect(params['select'],
          word ? 'vocabulary!inner(word)' : 'grammar!inner(title)');
      expect(params[word ? 'vocabulary.word' : 'grammar.title'],
          contains(word ? '車' : '〜に応じて'));
    }
    requests.clear();
    expect(
        await bookmarks.fetchBookmarkedIndices(
          diaryId: 'diary',
          userId: 'owner',
          recommendations: [results.last],
        ),
        {0});
    expect(requests, hasLength(1));
  });

  test('online and offline feedback rank N2, N3, N1, N4, then N5', () async {
    final diaryRepository = _DiaryRepository();
    diaryRepository.diary = diaryRepository.diary.copyWith(
      feedbackStatus: 'completed',
      correctedContent: '今日は友達と会いました。',
      feedbackSource: 'offline',
    );
    final getFeedback = GetDiaryFeedbackUseCase(
      BuildDiaryFeedbackResultUseCase(
        DiaryRecommendationRepositoryImpl(_RecommendationData()),
      ),
      diaryRepository,
    );

    final offline = await getFeedback('diary');
    expect(
      offline.result?.recommendations.map((item) => (item.word, item.level)),
      [
        ('きっかけ', JLPTLevel.n2),
        ('偶然', JLPTLevel.n3),
        ('機会', JLPTLevel.n3),
        ('〜を機に', JLPTLevel.n1),
        ('〜てから', JLPTLevel.n4),
        ('友達', JLPTLevel.n5),
      ],
    );

    diaryRepository.diary =
        diaryRepository.diary.copyWith(feedbackSource: 'online');
    final online = await getFeedback('diary');
    expect(
      online.result?.recommendations.map((item) => item.word),
      ['きっかけ', '偶然', '機会', '〜を機に', '〜てから', '友達', '話題'],
    );
  });

  test('an older offline diary can recover a known N5 recommendation',
      () async {
    final data = _RecommendationData(missing: true);
    final repository = DiaryRecommendationRepositoryImpl(data);

    final online =
        await repository.fetchRecommendationsByDiaryId(diaryId: 'diary');
    expect(online.single.level, JLPTLevel.etc);
    expect(data.repairs, 0);

    final offline = await repository.fetchRecommendationsByDiaryId(
      diaryId: 'diary',
      forOfflineFeedback: true,
    );
    expect(offline.single.word, '友達');
    expect(offline.single.level, JLPTLevel.n5);
    expect(data.repairs, 1);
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

  test('online submission sends the accepted cost and reports a changed price',
      () async {
    const userId = '00000000-0000-0000-0000-000000000001';
    const requestId = '00000000-0000-0000-0000-000000000002';
    var calls = 0;
    final supabase = await Supabase.initialize(
      url: 'https://example.test',
      publishableKey: 'test-key',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
      httpClient: MockClient((request) async {
        calls++;
        expect(request.url.path,
            '/rest/v1/rpc/submit_online_diary_feedback_at_cost');
        final params = jsonDecode(request.body) as Map<String, dynamic>;
        expect(params['p_expected_cost'], 3);
        expect(params['p_request_id'], requestId);
        expect(params['p_expected_user_id'], userId);
        return http.Response(
          '{"code":"P0001","message":"diary_feedback_cost_changed"}',
          400,
          request: request,
        );
      }),
    );
    addTearDown(() async {
      SupabaseUtils.isInitialized = false;
      await supabase.dispose();
    });
    await supabase.client.auth.setInitialSession(jsonEncode({
      'access_token': 'test-session',
      'token_type': 'bearer',
      'user': {
        'id': userId,
        'aud': 'authenticated',
        'created_at': '2026-12-03T00:00:00Z',
      },
    }));

    final payload = DiaryWritePayload(
      date: DateTime(2026, 12, 3),
      topic: '',
      content: '友達が映画を観に行きました。',
      expectedOnlineFeedbackCost: 3,
    );
    await expectLater(
      DiaryRemoteDataSource().submitForFeedback(
        DiaryWritePayload.fromJson(payload.toJson()),
        languageCode: 'ko',
        requestId: requestId,
      ),
      throwsA(isA<DiaryFeedbackCostChanged>()),
    );
    expect(calls, 1);
  });

  test('saves structured local feedback and supports the previous RPC',
      () async {
    const userId = '00000000-0000-0000-0000-000000000001';
    const requestId = '00000000-0000-0000-0000-000000000002';
    const diaryId = '00000000-0000-0000-0000-000000000003';
    final requests = <Map<String, dynamic>>[];
    var structuredAvailable = true;
    final supabase = await Supabase.initialize(
      url: 'https://example.test',
      publishableKey: 'test-key',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
      httpClient: MockClient((request) async {
        expect(request.url.path, '/rest/v1/rpc/save_local_diary_feedback');
        final params = jsonDecode(request.body) as Map<String, dynamic>;
        requests.add(params);
        if (!structuredAvailable && params.containsKey('p_spelling_feedback')) {
          return http.Response(
              '{"code":"PGRST202","message":"Unknown signature"}', 404,
              request: request);
        }
        return http.Response(jsonEncode(diaryId), 200, request: request);
      }),
    );
    addTearDown(() async {
      SupabaseUtils.isInitialized = false;
      await supabase.dispose();
    });
    await supabase.client.auth.setInitialSession(jsonEncode({
      'access_token': 'test-session',
      'token_type': 'bearer',
      'user': {
        'id': userId,
        'aud': 'authenticated',
        'created_at': '2026-12-03T00:00:00Z',
      },
    }));

    final source = DiaryRemoteDataSource();
    final payload = DiaryWritePayload(
      date: DateTime(2026, 12, 3),
      topic: '',
      content: '友達が映画を観に行きました。',
      isShared: true,
      useLocalAi: true,
    );
    const note = SpellingFeedbackItem(
      original: '友達が',
      corrected: '友達と',
      reason: '함께한 상대는 と로 표시해요.',
    );
    const feedback = LocalDiaryFeedback(
      corrected: '友達と映画を観に行きました。',
      reason: '조사를 고쳤습니다.',
      terms: ['映画'],
      originalFurigana: '[友達](ともだち)が[映画](えいが)を観に行きました。',
      spellingFeedback: [note],
      recommendations: [
        (type: 'grammar', word: '〜に行く', reading: 'にいく', pos: 'etc'),
      ],
    );

    expect(
        await source.saveLocalFeedback(payload, feedback,
            languageCode: 'ko', requestId: requestId),
        diaryId);
    final rich = requests.single;
    expect(rich['p_spelling_feedback'], [note.toJson()]);
    expect(rich['p_recommendations'], [
      {'type': 'grammar', 'word': '〜に行く', 'reading': 'にいく', 'pos': 'etc'},
    ]);
    expect(rich['p_share_feedback'], isTrue);
    expect(rich['p_original_furigana'], feedback.originalFurigana);

    structuredAvailable = false;
    expect(
        await source.saveLocalFeedback(payload, feedback,
            languageCode: 'ko', requestId: requestId),
        diaryId);
    expect(requests, hasLength(3));
    expect(requests[1], rich);
    expect(
        requests.last,
        Map.of(rich)
          ..remove('p_spelling_feedback')
          ..remove('p_recommendations'));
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
    bool forOfflineFeedback = false,
  }) async {
    reads++;
    if (unavailable) throw TimeoutException('Could not load recommendations');
    return [];
  }
}

class _RecommendationData extends Fake
    implements DiaryRecommendationRemoteDataSource {
  _RecommendationData({this.missing = false});

  final bool missing;
  int repairs = 0;

  @override
  Future<bool> fillMissingOfflineRecommendations(String diaryId) async {
    repairs++;
    return missing;
  }

  @override
  Future<List<Map<String, dynamic>>> fetchRecommendations(
      String diaryId) async {
    const words = <int, Map<String, dynamic>>{
      1: {
        'word': '偶然',
        'level': ['N3']
      },
      2: {
        'word': 'きっかけ',
        'level': ['N2', 'N5']
      },
      3: {
        'word': '友達',
        'level': ['N5', 'N2']
      },
      4: {
        'word': '機会',
        'level': ['N3', 'N4']
      },
      5: {
        'word': '話題',
        'level': ['ETC', 'N2']
      },
    };
    const grammar = <int, Map<String, dynamic>>{
      1: {'title': '〜を機に', 'level': 'N1'},
      2: {'title': '〜てから', 'level': 'N4'},
    };
    final wordIds = missing ? [repairs == 0 ? 5 : 3] : words.keys;
    return [
      for (final id in wordIds) {'word_id': id, 'vocabulary': words[id]},
      if (!missing)
        for (final id in grammar.keys)
          {'grammar_id': id, 'grammar': grammar[id]},
    ];
  }
}
