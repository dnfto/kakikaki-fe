import 'dart:math';

import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';
import 'package:kakikaki/core/base/bloc/base_bloc.dart';
import 'diary_writing_topics.dart';

part 'diary_write_bloc.freezed.dart';
part 'diary_write_event.dart';
part 'diary_write_state.dart';

@injectable
class DiaryWriteBloc extends BaseBloc<DiaryWriteEvent, DiaryWriteState> {
  DiaryWriteBloc() : super(const DiaryWriteState()) {
    onWithoutAutoLoading<DiaryWriteTopicInitialized>((event, emit) {
      emit(state.copyWith(topic: event.topic, topicKo: event.topicKo));
    });
    onWithoutAutoLoading<DiaryWriteTopicChangeRequested>((_, emit) {
      final current = diaryWritingTopics.indexWhere(
        (topic) => topic.ja == state.topic,
      );
      final count = diaryWritingTopics.length;
      final index = current < 0
          ? _random.nextInt(count)
          : (current + 1 + _random.nextInt(count - 1)) % count;
      final topic = diaryWritingTopics[index];
      emit(state.copyWith(
          topic: topic.ja, topicKo: topic.ko, topicEn: topic.en));
    });
  }

  final Random _random = Random();

  void setInitialTopic(String topic, String topicKo) =>
      add(DiaryWriteEvent.topicInitialized(topic, topicKo));
  void changeTopic() => add(const DiaryWriteEvent.topicChangeRequested());
}
