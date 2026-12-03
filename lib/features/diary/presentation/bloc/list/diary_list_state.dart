part of 'diary_list_bloc.dart';

@freezed
class DiaryListState with _$DiaryListState {
  const factory DiaryListState({
    @Default([]) List<DiaryListItem> diaries,
    @Default(false) bool isLoadingFeedback,
    String? processingDiaryId,
    DiaryFeedbackResult? navigateToFeedbackPayload,
  }) = _DiaryListState;
}
