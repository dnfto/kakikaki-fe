import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/widgets.dart' show WidgetsBinding, debugPrint;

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
    onWithoutAutoLoading<DiaryProcessingWatchRequested>(_onWatchRequested);
    onWithoutAutoLoading<DiaryProcessingWatchInterrupted>((event, emit) {
      emit(DiaryProcessingState(
          isError: true, interruptedDiaryId: event.diaryId));
    });
    onWithoutAutoLoading<DiaryProcessingCompleted>((event, emit) {
      emit(DiaryProcessingState(isDone: true, result: event.result));
      if (_timer != null) {
        WidgetsBinding.instance
            .addPostFrameCallback((_) => _mark('done_frame'));
      }
    });
    onWithoutAutoLoading<DiaryProcessingFailed>((event, emit) => emit(
        state.copyWith(
            isDone: false, isError: true, errorMessage: event.errorMessage)));
  }

  final DiaryRepository _diaryRepository;
  final GetDiaryFeedbackUseCase _getDiaryFeedback;
  final _localAi = LocalDiaryAi();
  StreamSubscription<DiaryListItem?>? _diaryUpdates;
  Timer? _feedbackPoll;
  bool _closing = false;
  String? _systemTaskId;
  String? _localRequestId;
  String? _unsavedLocalFeedbackLanguageCode;
  String? _onlineRequestId;
  Stopwatch? _timer;
  void _mark(String stage) {
    final timer = _timer;
    if (timer == null) return;
    debugPrint(jsonEncode({
      'event': 'diary_timing',
      'requestId': _onlineRequestId,
      'stage': stage,
      'elapsedMs': timer.elapsedMilliseconds,
    }));
  }

  String? _onlineLanguageCode;
  String? _userId;
  String? _savedLocalDiaryId;
  bool _started = false;
  bool _retainedForLocalJob = false;

  @override
  bool get autoClose => !_retainedForLocalJob;

  void retainForLocalJob() => _retainedForLocalJob = true;

  bool isCurrentUser(String userId) => _diaryRepository.currentUserId == userId;

  @override
  Future<void> close() async {
    _closing = true;
    _feedbackPoll?.cancel();
    final closing = super.close();
    if (_systemTaskId case final id?) {
      await _finishSystemTask(id, success: false);
    }
    await _diaryUpdates?.cancel();
    await closing;
    if (_retainedForLocalJob) await commonCubit.close();
  }

  Future<void> _onStarted(
      DiaryProcessingStarted event, Emitter<DiaryProcessingState> emit) async {
    final payload = event.payload;
    if (_started &&
        (!state.isError ||
            (!payload.useLocalAi && !state.canRetryOnlineSubmission))) {
      return;
    }
    if (!_started) {
      _userId = _diaryRepository.currentUserId;
      // Select a diary opened from a draft or the list once, before the user
      // can browse another day while the device is working.
      if (_retainedForLocalJob && _userId != null) {
        getIt<HomeBloc>().add(HomeEvent.dateChanged(payload.date));
      }
    }
    _started = true;

    final global = getIt<GlobalBloc>().state;
    final l10n = lookupAppLocalizations(global.locale);
    final limit = DiaryLengthLimit.maximum(hasPremiumAccess: global.isPremium);
    if (DiaryLengthLimit.count(event.payload.content) > limit) {
      add(DiaryProcessingEvent.failed(l10n.diary_length_limit(limit)));
      return;
    }

    if (payload.useLocalAi) {
      await _runLocalCorrection(payload, global.languageCode, l10n, emit);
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
          _onlineRequestId ??= newRequestId();
          if (const bool.fromEnvironment('DIARY_TIMING')) {
            _timer = Stopwatch()..start();
            _mark('submit');
          }
          diaryId = await _diaryRepository.submitForFeedback(
            payload,
            languageCode: _onlineLanguageCode ??= global.languageCode,
            requestId: _onlineRequestId!,
          );
          _mark('submit_ack');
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
        } catch (_) {
          // DB errors can contain submitted values. Keep them out of global reporters.
          _mark('submit_failed');
          throw Exception('Diary submission failed');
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
        await _watchFeedback(diaryId, userId, l10n);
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

  Future<void> _onWatchRequested(DiaryProcessingWatchRequested event,
      Emitter<DiaryProcessingState> emit) async {
    if (_started && state.interruptedDiaryId != event.diaryId) return;
    if (!_started) _userId = _diaryRepository.currentUserId;
    _started = true;
    final l10n = lookupAppLocalizations(getIt<GlobalBloc>().state.locale);
    final userId = _diaryRepository.currentUserId;
    if (userId == null || userId != _userId) {
      emit(DiaryProcessingState(
          isError: true, errorMessage: l10n.diary_processing_error));
      return;
    }
    emit(const DiaryProcessingState());
    await _watchFeedback(event.diaryId, userId, l10n);
  }

  Future<void> _watchFeedback(
      String diaryId, String userId, AppLocalizations l10n) async {
    var finished = false;
    var reading = false;
    var refresh = false;
    DiaryListItem? queued;
    var failures = 0;
    var checks = 0;
    bool stopped() => finished || _closing || isClosed;
    final failure = DiaryProcessingEvent.failed(l10n.diary_processing_error);

    void finish(DiaryProcessingEvent event) {
      if (stopped()) return;
      finished = true;
      _feedbackPoll?.cancel();
      _mark(event is DiaryProcessingCompleted
          ? 'result_ready'
          : event is DiaryProcessingWatchInterrupted
              ? 'watch_interrupted'
              : 'failed');
      unawaited(_diaryUpdates?.cancel());
      _diaryUpdates = null;
      add(event);
    }

    Future<void> checkFeedback([DiaryListItem? snapshot]) async {
      if (stopped()) return;
      if (reading) {
        // A completion may arrive during the initial read or a reconnect.
        refresh = true;
        queued = snapshot ?? queued;
        return;
      }
      _feedbackPoll?.cancel();
      if (_diaryRepository.currentUserId != userId) {
        finish(failure);
        return;
      }
      reading = true;
      try {
        _mark(snapshot == null ? 'read_start' : 'snapshot_start');
        final response = await (snapshot == null
                ? _getDiaryFeedback(diaryId)
                : _getDiaryFeedback.fromUpdate(diaryId, snapshot))
            .timeout(const Duration(seconds: 16));
        if (stopped()) return;
        failures = 0;
        checks++;
        _mark('read_end');
        if (_diaryRepository.currentUserId != userId) {
          finish(failure);
          return;
        }
        if (response.status != FeedbackProcessStatus.processing) {
          final result = response.result;
          final succeeded =
              response.status == FeedbackProcessStatus.completed &&
                  result != null &&
                  !result.analysisFailed;
          finish(succeeded ? DiaryProcessingEvent.completed(result) : failure);
        }
      } catch (_) {
        _mark('read_unavailable');
        failures++;
      } finally {
        reading = false;
      }
      if (stopped()) return;
      if (_diaryRepository.currentUserId != userId) {
        finish(failure);
      } else if (refresh && (queued != null || failures == 0)) {
        final next = queued;
        refresh = false;
        queued = null;
        unawaited(checkFeedback(next));
      } else if (failures >= 5) {
        finish(DiaryProcessingEvent.watchInterrupted(diaryId));
      } else {
        refresh = false;
        // Poll only this existing row. Never resubmit or charge on a lost
        // realtime notification, timeout or temporary network error.
        final seconds = failures > 0 ? 1 << failures : (checks < 4 ? 8 : 20);
        _feedbackPoll = Timer(Duration(seconds: seconds), () {
          unawaited(checkFeedback());
        });
      }
    }

    if (stopped()) return;
    try {
      _diaryUpdates = _diaryRepository.watchUpdates(diaryId: diaryId).listen(
        (diary) {
          _mark(diary == null ? 'subscribed' : 'realtime');
          if (diary == null ||
              GetDiaryFeedbackUseCase.statusFor(diary) !=
                  FeedbackProcessStatus.processing) {
            unawaited(checkFeedback(diary));
          }
        },
        onError: (Object _) => _mark('realtime_unavailable'),
      );
    } catch (_) {
      _mark('realtime_unavailable');
    }
    await checkFeedback();
  }

  Future<void> _runLocalCorrection(
    DiaryWritePayload payload,
    String languageCode,
    AppLocalizations l10n,
    Emitter<DiaryProcessingState> emit,
  ) async {
    final previous = state.unsavedLocalFeedback;
    emit(const DiaryProcessingState());
    String? systemTaskId;
    if (_retainedForLocalJob && defaultTargetPlatform == TargetPlatform.iOS) {
      final id = newRequestId();
      if (await _localAi.startBackgroundTask(
        id: id,
        title: l10n.diary_processing_analyzing_title,
        subtitle: l10n.diary_processing_local_analyzing_subtitle,
      )) {
        _systemTaskId = systemTaskId = id;
      }
    }
    try {
      if (emit.isDone) return;
      if (systemTaskId != null) {
        emit(const DiaryProcessingState(hasSystemBackgroundTask: true));
      }
      await _correctLocally(
        payload,
        languageCode,
        l10n,
        emit,
        previous,
        systemTaskId,
      );
    } finally {
      if (systemTaskId != null) {
        await _finishSystemTask(systemTaskId, success: state.isDone);
      }
    }
  }

  Future<void> _finishSystemTask(String id, {required bool success}) async {
    if (_systemTaskId != id) return;
    _systemTaskId = null;
    await _localAi.finishBackgroundTask(id, success: success);
  }

  Future<void> _correctLocally(
    DiaryWritePayload payload,
    String languageCode,
    AppLocalizations l10n,
    Emitter<DiaryProcessingState> emit,
    LocalDiaryFeedback? feedback,
    String? systemTaskId,
  ) async {
    final feedbackLanguageCode = feedback == null
        ? languageCode
        : _unsavedLocalFeedbackLanguageCode ?? languageCode;
    try {
      feedback ??= await _localAi.correct(
        payload.content,
        feedbackLanguageCode,
        backgroundTaskId: systemTaskId,
      );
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
          LocalDiaryAiFailure.backgroundInterrupted =>
            l10n.diary_ai_local_background_interrupted,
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
        languageCode: feedbackLanguageCode,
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
      _unsavedLocalFeedbackLanguageCode =
          sameMember ? feedbackLanguageCode : null;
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
    if (!_retainedForLocalJob) home.add(HomeEvent.dateChanged(date));
    home.add(const HomeEvent.refreshDiary());
  }
}
