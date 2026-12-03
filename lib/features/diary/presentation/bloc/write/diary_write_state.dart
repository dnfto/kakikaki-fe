part of 'diary_write_bloc.dart';

@freezed
class DiaryWriteState with _$DiaryWriteState {
  const factory DiaryWriteState({
    @Default('') String topic,
    @Default('') String topicKo,
    @Default('') String topicEn,
  }) = _DiaryWriteState;
}
