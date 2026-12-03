import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/core/base/bloc/base_bloc.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/domain/model/diary_feedback_result.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/usecase/get_diary_feedback_usecase.dart';
import 'package:kakikaki/l10n/app_localizations.dart';

part 'diary_list_bloc.freezed.dart';
part 'diary_list_event.dart';
part 'diary_list_state.dart';

@injectable
class DiaryListBloc extends BaseBloc<DiaryListEvent, DiaryListState> {
  DiaryListBloc(this._getDiaryFeedbackUseCase, this._diaryRepository)
      : super(const DiaryListState()) {
    onWithoutAutoLoading<DiaryListStarted>(_onStarted);
    on<DiaryListLoadRequested>(_onLoadRequested);
    onWithoutAutoLoading<DiaryListFeedbackRequested>(_onFeedbackRequested);
    onWithoutAutoLoading<DiaryListNavigationHandled>((event, emit) {
      emit(state.copyWith(
          navigateToFeedbackPayload: null, processingDiaryId: null));
    });
  }

  final GetDiaryFeedbackUseCase _getDiaryFeedbackUseCase;
  final DiaryRepository _diaryRepository;
  StreamSubscription<DiaryListItem?>? _diaryUpdates;

  Future<void> _onStarted(
      DiaryListStarted event, Emitter<DiaryListState> emit) async {
    await _diaryUpdates?.cancel();
    if (isClosed) return;
    _diaryUpdates = _diaryRepository.watchUpdates().listen((_) {
      if (!isClosed) add(const DiaryListEvent.loadRequested());
    });
  }

  @override
  Future<void> close() async {
    await _diaryUpdates?.cancel();
    return super.close();
  }

  Future<void> _onLoadRequested(
      DiaryListLoadRequested event, Emitter<DiaryListState> emit) async {
    await runBlocCatching(
      handleLoading: true,
      handleError: true,
      action: () async {
        final userId = _diaryRepository.currentUserId;
        if (userId == null) {
          throw StateError(
            lookupAppLocalizations(getIt<GlobalBloc>().state.locale)
                .login_error,
          );
        }
        return _diaryRepository.getDiaries(userId: userId);
      },
      doOnSuccess: (list) => emit(state.copyWith(diaries: list)),
    );
  }

  Future<void> _onFeedbackRequested(
      DiaryListFeedbackRequested event, Emitter<DiaryListState> emit) async {
    if (state.isLoadingFeedback ||
        state.processingDiaryId != null ||
        state.navigateToFeedbackPayload != null) {
      return;
    }
    await runBlocCatching(
      handleLoading: true,
      handleToast: true,
      doOnEventStart: () => emit(state.copyWith(isLoadingFeedback: true)),
      action: () async {
        return _getDiaryFeedbackUseCase(event.diary.id);
      },
      doOnSuccess: (response) {
        if (response.status == FeedbackProcessStatus.processing) {
          emit(state.copyWith(
              isLoadingFeedback: false, processingDiaryId: event.diary.id));
          return;
        }
        if (response.status == FeedbackProcessStatus.failed) {
          addToastMessage(
              lookupAppLocalizations(getIt<GlobalBloc>().state.locale)
                  .home_ai_correct_failed_toast);
        }
        emit(state.copyWith(
            isLoadingFeedback: false,
            navigateToFeedbackPayload: response.result));
      },
      doOnEventCompleted: () {
        if (!emit.isDone && state.isLoadingFeedback) {
          emit(state.copyWith(isLoadingFeedback: false));
        }
      },
    );
  }
}
