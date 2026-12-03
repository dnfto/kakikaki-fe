import 'package:injectable/injectable.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/domain/model/diary_feedback_result.dart';
import 'package:kakikaki/features/diary/domain/usecase/build_diary_feedback_result_usecase.dart';

enum FeedbackProcessStatus { processing, completed, failed }

class FeedbackProcessResponse {
  final FeedbackProcessStatus status;
  final DiaryFeedbackResult? result;

  FeedbackProcessResponse({required this.status, this.result});
}

@injectable
class GetDiaryFeedbackUseCase {
  final BuildDiaryFeedbackResultUseCase _buildResultUseCase;

  GetDiaryFeedbackUseCase(this._buildResultUseCase, this._diaryRepository);

  final DiaryRepository _diaryRepository;

  static FeedbackProcessStatus statusFor(DiaryListItem diary) =>
      switch (diary.feedbackStatus) {
        'pending' || 'processing' => FeedbackProcessStatus.processing,
        'completed' ||
        null when diary.correctedContent?.trim().isNotEmpty == true =>
          FeedbackProcessStatus.completed,
        _ => FeedbackProcessStatus.failed,
      };

  Future<FeedbackProcessResponse> call(String diaryId) async {
    final diary = await _diaryRepository.getDiary(diaryId);
    final status = statusFor(diary);
    if (status == FeedbackProcessStatus.processing) {
      return FeedbackProcessResponse(status: status);
    }

    final result = await _buildResultUseCase.call(
      diaryId: diary.id,
      createdAt: diary.createdAt,
      content: diary.content,
      correctedContent: diary.correctedContent ?? diary.content,
      contentFurigana: diary.contentFurigana ?? '',
      correctedContentFurigana: diary.correctedContentFurigana ?? '',
      correctionNotes: diary.correctionNotes,
      analysisFailed: status == FeedbackProcessStatus.failed,
      generatedOffline: diary.feedbackSource == 'offline',
    );
    return FeedbackProcessResponse(status: status, result: result);
  }
}
