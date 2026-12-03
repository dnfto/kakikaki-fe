import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/core/base/bloc/base_bloc.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/utils/request_id.dart';
import 'package:kakikaki/features/diary/data/source/local_ai_diagnostics.dart';
import 'package:kakikaki/features/diary/data/source/local_diary_ai.dart';
import 'package:kakikaki/features/diary/data/source/diary_draft_store.dart';
import 'package:kakikaki/features/diary/domain/model/diary_feedback_result.dart';
import 'package:kakikaki/features/diary/domain/model/diary_length_limit.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';
import 'package:kakikaki/features/diary/domain/model/local_diary_feedback.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/domain/usecase/get_diary_feedback_usecase.dart';
import 'package:kakikaki/features/home/presentation/bloc/home_bloc.dart';
import 'package:kakikaki/features/points/domain/points_summary.dart';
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
    onWithoutAutoLoading<DiaryProcessingCompleted>((event, emit) =>
        emit(DiaryProcessingState(isDone: true, result: event.result)));
    onWithoutAutoLoading<DiaryProcessingFailed>((event, emit) => emit(
        state.copyWith(
            isDone: false, isError: true, errorMessage: event.errorMessage)));
  }

  final DiaryRepository _diaryRepository;
  final GetDiaryFeedbackUseCase _getDiaryFeedback;
  StreamSubscription<DiaryListItem?>? _diaryUpdates;
  String? _localRequestId;
  String? _onlineRequestId;
  String? _onlineLanguageCode;
  String? _userId;
  String? _savedLocalDiaryId;
  bool _started = false;

  @override
  Future<void> close() async {
    final closing = super.close();
    await _diaryUpdates?.cancel();
    await closing;
  }

  Future<void> _onStarted(
      DiaryProcessingStarted event, Emitter<DiaryProcessingState> emit) async {
    final payload = event.payload;
    if (_started &&
        (!state.isError ||
            (!payload.useLocalAi && !state.canRetryOnlineSubmission))) {
      return;
    }
    if (!_started) _userId = _diaryRepository.currentUserId;
    _started = true;

    final global = getIt<GlobalBloc>().state;
    final l10n = lookupAppLocalizations(global.locale);
    final limit = DiaryLengthLimit.maximum(hasPremiumAccess: global.isPremium);
    if (DiaryLengthLimit.count(event.payload.content) > limit) {
      add(DiaryProcessingEvent.failed(l10n.diary_length_limit(limit)));
      return;
    }

    if (payload.useLocalAi) {
      await _correctLocally(payload, global.languageCode, l10n, emit);
      return;
    }

    final userId = _userId;
    if (userId == null || _diaryRepository.currentUserId != userId) {
      emit(DiaryProcessingState(
          isError: true, errorMessage: l10n.diary_processing_save_failed));
      return;
    }
    emit(const DiaryProcessingState());
    await runBlocCatching(
      handleLoading: false,
      handleError: false,
      action: () async {
        final String diaryId;
        try {
          diaryId = await _diaryRepository.submitForFeedback(
            payload,
            languageCode: _onlineLanguageCode ??= global.languageCode,
            requestId: _onlineRequestId ??= newRequestId(),
          );
        } on DiaryFeedbackCostChanged {
          if (emit.isDone) return;
          emit(DiaryProcessingState(
            isError: true,
            feedbackCostChanged: true,
            errorMessage: l10n.diary_feedback_cost_changed,
          ));
          return;
        } on InsufficientDiaryPoints {
          if (emit.isDone) return;
          emit(DiaryProcessingState(
            isError: true,
            needsPoints: true,
            canRetryOnlineSubmission: true,
            errorMessage: l10n.diary_points_insufficient_title,
          ));
          return;
        }
        if (_diaryRepository.currentUserId == userId) {
          unawaited(DiaryDraftStore.instance.discardSubmitted(userId, payload));
        }
        if (emit.isDone) return;
        if (_diaryRepository.currentUserId != userId) {
          emit(DiaryProcessingState(
              isError: true, errorMessage: l10n.diary_processing_save_failed));
          return;
        }

        _refreshHome(payload.date);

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
                result != null &&
                !result.analysisFailed) {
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
        if (!emit.isDone) {
          emit(DiaryProcessingState(
            isError: true,
            canRetryOnlineSubmission: true,
            errorMessage: l10n.diary_processing_save_failed,
          ));
        }
      },
    );
  }

  Future<void> _correctLocally(
    DiaryWritePayload payload,
    String languageCode,
    AppLocalizations l10n,
    Emitter<DiaryProcessingState> emit,
  ) async {
    var feedback = state.unsavedLocalFeedback;
    emit(const DiaryProcessingState());
    try {
      feedback ??= await LocalDiaryAi().correct(payload.content, languageCode);
    } catch (error) {
      if (!emit.isDone) {
        final message = switch (error) {
          LocalDiaryAiFailure.unavailable => l10n.diary_ai_local_unavailable,
          LocalDiaryAiFailure.disabled => l10n.diary_ai_local_disabled,
          LocalDiaryAiFailure.modelNotReady => l10n.diary_ai_local_downloading,
          LocalDiaryAiFailure.simulatorUnavailable =>
            l10n.diary_ai_local_simulator_unavailable,
          LocalDiaryAiFailure.unsupportedLanguage =>
            l10n.diary_ai_local_unsupported_language,
          LocalDiaryAiFailure.inputTooLong =>
            l10n.diary_ai_local_input_too_long,
          LocalDiaryAiFailure.busy => l10n.diary_ai_local_busy,
          LocalDiaryAiFailure.deviceLimit => l10n.diary_ai_local_device_limit,
          LocalDiaryAiFailure.rejected => l10n.diary_ai_local_rejected,
          LocalDiaryAiFailure.invalidResponse =>
            l10n.diary_ai_local_invalid_response,
          _ => l10n.diary_ai_local_error,
        };
        emit(DiaryProcessingState(isError: true, errorMessage: message));
      }
      return;
    }
    if (emit.isDone) return;
    final userId = _userId;
    if (userId == null || _diaryRepository.currentUserId != userId) {
      emit(DiaryProcessingState(
          isError: true, errorMessage: l10n.diary_processing_save_failed));
      return;
    }

    try {
      final alreadySaved = _savedLocalDiaryId != null;
      final diaryId =
          _savedLocalDiaryId ??= await _diaryRepository.saveLocalFeedback(
        payload,
        feedback,
        languageCode: languageCode,
        requestId: _localRequestId ??= newRequestId(),
      );
      if (!alreadySaved && _diaryRepository.currentUserId == userId) {
        unawaited(DiaryDraftStore.instance.discardSubmitted(userId, payload));
      }
      if (emit.isDone) return;
      if (_diaryRepository.currentUserId != userId) {
        emit(DiaryProcessingState(
            isError: true, errorMessage: l10n.diary_processing_save_failed));
        return;
      }
      _refreshHome(payload.date);
      final response =
          await _getDiaryFeedback(diaryId).timeout(const Duration(seconds: 12));
      if (emit.isDone) return;
      final result = response.result;
      if (_diaryRepository.currentUserId == userId &&
          response.status == FeedbackProcessStatus.completed &&
          result != null &&
          !result.analysisFailed) {
        emit(DiaryProcessingState(isDone: true, result: result));
        return;
      }
      if (_diaryRepository.currentUserId == userId) {
        unawaited(LocalAiDiagnostics.instance.record(
          LocalAiDiagnosticPhase.save,
          LocalAiDiagnosticCode.failed,
        ));
      }
    } catch (error) {
      // Keep the device correction for viewing and saving again.
      if (_diaryRepository.currentUserId == userId) {
        unawaited(LocalAiDiagnostics.instance.record(
          LocalAiDiagnosticPhase.save,
          LocalAiDiagnosticCode.fromException(error),
        ));
      }
    }
    if (!emit.isDone) {
      final sameMember = _diaryRepository.currentUserId == userId;
      emit(
        DiaryProcessingState(
          isError: true,
          errorMessage: sameMember
              ? l10n.diary_processing_local_save_failed
              : l10n.diary_processing_save_failed,
          unsavedLocalFeedback: sameMember ? feedback : null,
        ),
      );
    }
  }

  void _refreshHome(DateTime date) {
    final home = getIt<HomeBloc>();
    home.add(HomeEvent.dateChanged(date));
    home.add(const HomeEvent.refreshDiary());
  }
}
