import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/features/diary/domain/model/diary_length_limit.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/local_diary_feedback.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_item.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_recommendation_repository.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/domain/usecase/build_diary_feedback_result_usecase.dart';
import 'package:kakikaki/features/diary/domain/usecase/get_diary_feedback_usecase.dart';

void main() {
  test('limits count supplementary kanji as single characters', () {
    expect(DiaryLengthLimit.maximum(hasPremiumAccess: false), 50);
    expect(DiaryLengthLimit.maximum(hasPremiumAccess: true), 1000);
    expect(DiaryLengthLimit.count('日本語𠮷'), 4);
  });

  test('local feedback requires a correction and reason', () {
    final feedback = LocalDiaryFeedback.fromJson({
      'corrected': ' 友達と会いました。 ',
      'reason': '助詞を修正した',
      'terms': ['友達', '友達', '会う', '映画', '明日'],
    });
    expect(feedback.corrected, '友達と会いました。');
    expect(feedback.terms, ['友達', '会う', '映画']);
    expect(
      () => LocalDiaryFeedback.fromJson({'corrected': '下書き'}),
      throwsFormatException,
    );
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

  @override
  Future<List<DiaryRecommendationItem>> fetchRecommendationsByDiaryId({
    required String diaryId,
  }) async {
    reads++;
    return [];
  }
}
