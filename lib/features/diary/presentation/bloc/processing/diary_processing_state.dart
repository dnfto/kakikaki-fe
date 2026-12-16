part of 'diary_processing_bloc.dart';

@freezed
class DiaryProcessingState with _$DiaryProcessingState {
  const factory DiaryProcessingState({
    @Default(false) bool isDone,
    @Default(false) bool isError,
    @Default(false) bool needsPoints,
    @Default(false) bool feedbackCostChanged,
    @Default(false) bool hasSystemBackgroundTask,
    @Default(false) bool canRetryOnlineSubmission,
    String? interruptedDiaryId,
    @Default('') String errorMessage,
    DiaryFeedbackResult? result,
    LocalDiaryFeedback? unsavedLocalFeedback,
  }) = _DiaryProcessingState;
}
