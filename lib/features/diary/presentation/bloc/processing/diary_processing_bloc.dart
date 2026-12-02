import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/core/base/bloc/base_bloc.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/features/diary/domain/model/diary_feedback_result.dart';
import 'package:kakikaki/features/diary/domain/model/diary_length_limit.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/domain/usecase/get_diary_feedback_usecase.dart';
import 'package:kakikaki/features/home/presentation/bloc/home_bloc.dart';
import 'package:kakikaki/l10n/app_localizations.dart';

part 'diary_processing_bloc.freezed.dart';
part 'diary_processing_event.dart';
part 'diary_processing_state.dart';

@injectable
class DiaryProcessingBloc
    extends BaseBloc<DiaryProcessingEvent, DiaryProcessingState> {
  DiaryProcessingBloc(this._diaryRepository, this._getDiaryFeedback)
      : super(const DiaryProcessingState()) {
    onWithoutAutoLoading<DiaryProcessingStarted>(_onStarted);
    onWithoutAutoLoading<DiaryProcessingCompleted>((event, emit) => emit(
        state.copyWith(isDone: true, isError: false, result: event.result)));
    onWithoutAutoLoading<DiaryProcessingFailed>((event, emit) => emit(
        state.copyWith(
            isDone: true, isError: true, errorMessage: event.errorMessage)));
  }

  final DiaryRepository _diaryRepository;
  final GetDiaryFeedbackUseCase _getDiaryFeedback;
  StreamSubscription<DiaryListItem?>? _diaryUpdates;

  @override
  Future<void> close() async {
    final closing = super.close();
    await _diaryUpdates?.cancel();
    await closing;
  }

  Future<void> _onStarted(
      DiaryProcessingStarted event, Emitter<DiaryProcessingState> emit) async {
    final global = getIt<GlobalBloc>().state;
    final l10n = lookupAppLocalizations(global.locale);
    final limit = DiaryLengthLimit.maximum(hasPremiumAccess: global.isPremium);
    if (DiaryLengthLimit.count(event.payload.content) > limit) {
      add(DiaryProcessingEvent.failed(l10n.diary_length_limit(limit)));
      return;
    }

    await runBlocCatching(
      handleLoading: false,
      handleError: false,
      action: () async {
        final payload = event.payload;
        final diaryId = await _diaryRepository.submitForFeedback(
          payload,
          languageCode: global.languageCode,
        );
        if (isClosed) return;

        final homeBloc = getIt<HomeBloc>();
        homeBloc.add(HomeEvent.dateChanged(payload.date));
        homeBloc.add(HomeEvent.loadDiaryForDate(payload.date, true));

        var finished = false;

        Future<void> checkFeedback() async {
          if (finished || isClosed) return;
          try {
            final response = await _getDiaryFeedback(diaryId);
            if (finished ||
                isClosed ||
                response.status == FeedbackProcessStatus.processing) {
              return;
            }
            finished = true;
            unawaited(_diaryUpdates?.cancel());
            final result = response.result;
            if (response.status == FeedbackProcessStatus.completed &&
                result != null) {
              add(DiaryProcessingEvent.completed(result));
            } else {
              add(DiaryProcessingEvent.failed(l10n.diary_processing_error));
            }
          } catch (_) {
            if (finished || isClosed) return;
            finished = true;
            unawaited(_diaryUpdates?.cancel());
            add(DiaryProcessingEvent.failed(l10n.diary_processing_error));
          }
        }

        _diaryUpdates = _diaryRepository.watchUpdates(diaryId: diaryId).listen(
          (diary) {
            if (diary == null ||
                GetDiaryFeedbackUseCase.statusFor(diary) !=
                    FeedbackProcessStatus.processing) {
              unawaited(checkFeedback());
            }
          },
        );
        await checkFeedback();
      },
      doOnError: (_) {
        if (!isClosed) {
          add(DiaryProcessingEvent.failed(l10n.diary_processing_save_failed));
        }
      },
    );
  }
}
