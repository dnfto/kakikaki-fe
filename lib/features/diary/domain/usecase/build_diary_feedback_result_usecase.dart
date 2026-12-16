import 'package:injectable/injectable.dart';
import 'package:kakikaki/core/error/error_reporter.dart';
import 'package:kakikaki/features/diary/domain/model/diary_feedback_result.dart';
import 'package:kakikaki/features/diary/domain/model/diary_markup.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_item.dart';
import 'package:kakikaki/features/diary/domain/model/spelling_feedback_item.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_recommendation_repository.dart';

/// 일기 피드백 결과를 조립하는 Use Case
@injectable
class BuildDiaryFeedbackResultUseCase {
  final DiaryRecommendationRepository _recommendationRepository;

  BuildDiaryFeedbackResultUseCase(this._recommendationRepository);

  Future<DiaryFeedbackResult> call({
    required String diaryId,
    required DateTime createdAt,
    required String content,
    required String correctedContent,
    required String contentFurigana,
    required String correctedContentFurigana,
    required dynamic correctionNotes,
    required bool analysisFailed,
    bool generatedOffline = false,
  }) async {
    var recommendations = const <DiaryRecommendationItem>[];
    var recommendationsUnavailable = false;
    if (!analysisFailed) {
      try {
        recommendations = await _recommendationRepository
            .fetchRecommendationsByDiaryId(
              diaryId: diaryId,
              forOfflineFeedback: generatedOffline,
            )
            .timeout(const Duration(seconds: 8));
      } on Exception catch (error) {
        recommendationsUnavailable = true;
        ErrorReporter.ignoreExpected(error.runtimeType,
            context: 'load feedback recommendations');
      }
    }

    String clean(String text) => cleanDiaryMarkup(text, content);
    final spellings = <SpellingFeedbackItem>[];
    if (correctionNotes is List) {
      for (final note in correctionNotes.whereType<Map<String, dynamic>>()) {
        final from = note['original']?.toString() ?? '';
        final to = note['corrected']?.toString() ?? '';
        final before = clean(from);
        final after = clean(to);
        if (before.trim() == after.trim()) continue;
        spellings.add(SpellingFeedbackItem(
          original: before,
          corrected: after,
          reason: clean(note['reason']?.toString() ?? ''),
        ));
      }
    }

    return DiaryFeedbackResult(
      diaryId: diaryId,
      date: createdAt,
      originalText: content,
      correctedText: clean(correctedContent),
      analysisFailed: analysisFailed,
      generatedOffline: generatedOffline,
      recommendationsUnavailable: recommendationsUnavailable,
      contentFurigana: clean(contentFurigana),
      correctedContentFurigana: clean(correctedContentFurigana),
      spellingFeedback: spellings,
      recommendations: recommendations,
    );
  }
}
