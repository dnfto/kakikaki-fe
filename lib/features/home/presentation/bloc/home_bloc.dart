import 'dart:async';
import 'package:flutter/material.dart' show DateUtils;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/core/base/base.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/features/diary/domain/model/diary_feedback_result.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/shared_diary.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/domain/usecase/get_diary_feedback_usecase.dart';
import 'package:kakikaki/l10n/app_localizations.dart';

part 'home_bloc.freezed.dart';
part 'home_event.dart';
part 'home_state.dart';

@lazySingleton
class HomeBloc extends BaseBloc<HomeEvent, HomeState> {
  HomeBloc(
    this._diaryRepository,
    this._getDiaryFeedbackUseCase,
  ) : super(HomeState.initial(), autoClose: false) {
    onWithoutAutoLoading<HomeStarted>(_onStarted);
    onWithoutAutoLoading<HomeDateChanged>(_onDateChanged);

    // [Guideline 9] on -> onWithoutAutoLoading으로 변경! (화면 전체 딤처리 로딩 방지)
    onWithoutAutoLoading<HomeLoadDiaryForDate>(_onLoadDiaryForDate);
    onWithoutAutoLoading<HomeRefreshDiary>(_onRefreshDiary);
    onWithoutAutoLoading<HomeRefreshSharedDiaries>(_onRefreshSharedDiaries);

    onWithoutAutoLoading<HomeResetOnLogout>(_onResetOnLogout);
    onWithoutAutoLoading<HomeDiaryClicked>(_onDiaryClicked);
    onWithoutAutoLoading<HomeResetSelectedDiaryFeedback>(
        _onResetSelectedDiaryFeedback);
    onWithoutAutoLoading<HomeClearFailedDiary>(_onClearFailedDiary);
  }

  final DiaryRepository _diaryRepository;
  final GetDiaryFeedbackUseCase _getDiaryFeedbackUseCase;

  static const _writtenDatesCacheDuration = Duration(minutes: 5);
  StreamSubscription<DiaryListItem?>? _diaryUpdates;
  int _sharedDiaryRequest = 0;

  @override
  Future<void> close() async {
    await _diaryUpdates?.cancel();
    return super.close();
  }

  Future<void> _onStarted(HomeStarted event, Emitter<HomeState> emit) async {
    final writtenDates = await _loadWrittenDates(emit);
    emit(state.copyWith(writtenDates: writtenDates));

    await _diaryUpdates?.cancel();
    if (_resolveUserId() == null || isClosed) return;
    _diaryUpdates = _diaryRepository.watchUpdates().listen((_) {
      if (!isClosed) add(const HomeEvent.refreshDiary());
    });
  }

  Future<Set<DateTime>> _loadWrittenDates(Emitter<HomeState> emit,
      {bool forceRefresh = false}) async {
    if (!forceRefresh &&
        state.cachedWrittenDates != null &&
        state.writtenDatesCacheTime != null &&
        DateTime.now().difference(state.writtenDatesCacheTime!) <
            _writtenDatesCacheDuration) {
      return state.cachedWrittenDates!;
    }

    final userId = _resolveUserId();
    if (userId == null) return {};

    Set<DateTime> result = {};

    // [Guideline 9] 수동 try-catch를 걷어내고 runBlocCatching 사용!
    await runBlocCatching(
      handleLoading: false,
      handleError: false,
      action: () async =>
          await _diaryRepository.getWrittenDates(userId: userId),
      doOnSuccess: (dates) {
        result = dates;
        emit(state.copyWith(
            cachedWrittenDates: dates, writtenDatesCacheTime: DateTime.now()));
      },
    );

    return result;
  }

  String? _resolveUserId() {
    return _diaryRepository.currentUserId;
  }

  bool _stillSelected(DateTime date, String userId) =>
      DateUtils.isSameDay(state.selectedDay, date) &&
      _resolveUserId() == userId;

  void _onDateChanged(HomeDateChanged event, Emitter<HomeState> emit) {
    final date = DateUtils.dateOnly(event.date);
    emit(state.copyWith(
        selectedDay: date,
        isDateSelected: true,
        selectedDateDiary: state.diaryCache[date]));
  }

  Future<void> _onLoadDiaryForDate(
      HomeLoadDiaryForDate event, Emitter<HomeState> emit) async {
    final refreshedWrittenDates = event.forceRefresh
        ? await _loadWrittenDates(emit, forceRefresh: true)
        : null;
    final dateOnly =
        DateTime(event.date.year, event.date.month, event.date.day);
    if (!DateUtils.isSameDay(state.selectedDay, dateOnly)) return;

    if (!event.forceRefresh && state.diaryCache.containsKey(dateOnly)) {
      emit(state.copyWith(
          selectedDateDiary: state.diaryCache[dateOnly],
          isLoadingDiary: false,
          writtenDates: refreshedWrittenDates ?? state.writtenDates));
      return;
    }

    final userId = _resolveUserId();
    if (userId == null) {
      emit(state.copyWith(
          selectedDateDiary: null,
          isLoadingDiary: false,
          writtenDates: refreshedWrittenDates ?? state.writtenDates));
      return;
    }

    // [Guideline 9] 수동 try-catch를 걷어내고, doOnEventStart를 활용해 로컬 로딩(isLoadingDiary)만 켬!
    await runBlocCatching(
        handleLoading: false,
        doOnEventStart: () => emit(state.copyWith(isLoadingDiary: true)),
        action: () async => await _diaryRepository.getDiaryByDate(
            userId: userId, date: dateOnly),
        doOnSuccess: (response) {
          if (!_stillSelected(dateOnly, userId)) return;
          final newCache = Map<DateTime, DiaryListItem>.from(state.diaryCache);
          if (response != null) {
            newCache[dateOnly] = response;
          } else {
            newCache.remove(dateOnly);
          }

          emit(state.copyWith(
              selectedDateDiary: response,
              isLoadingDiary: false,
              writtenDates: refreshedWrittenDates ?? state.writtenDates,
              diaryCache: newCache));
        },
        doOnError: (_) {
          if (!_stillSelected(dateOnly, userId)) return;
          emit(state.copyWith(
              selectedDateDiary: null,
              isLoadingDiary: false,
              writtenDates: refreshedWrittenDates ?? state.writtenDates));
        });
  }

  void _onResetOnLogout(HomeResetOnLogout event, Emitter<HomeState> emit) {
    unawaited(_diaryUpdates?.cancel());
    _diaryUpdates = null;
    _sharedDiaryRequest++;
    emit(HomeState.initial());
  }

  Future<void> _onRefreshSharedDiaries(
    HomeRefreshSharedDiaries event,
    Emitter<HomeState> emit,
  ) async {
    final userId = _resolveUserId();
    if (userId == null) return;
    final request = ++_sharedDiaryRequest;
    bool isCurrentRequest() =>
        request == _sharedDiaryRequest && _resolveUserId() == userId;

    if (state.sharedDiariesLoadFailed) {
      emit(state.copyWith(sharedDiariesLoadFailed: false));
    }
    await runBlocCatching(
      handleLoading: false,
      handleError: false,
      action: () => _diaryRepository.getSharedDiaries(limit: 6),
      doOnSuccess: (entries) {
        if (isCurrentRequest()) {
          emit(state.copyWith(sharedDiaries: entries));
        }
      },
      doOnError: (_) {
        if (isCurrentRequest()) {
          emit(state.copyWith(
              sharedDiaries: null, sharedDiariesLoadFailed: true));
        }
      },
    );
  }

  Future<void> _onDiaryClicked(
      HomeDiaryClicked event, Emitter<HomeState> emit) async {
    if (state.isLoadingFeedback ||
        state.processingDiaryId != null ||
        state.selectedDiaryFeedback != null) {
      return;
    }
    final diaryData = event.diary ?? state.selectedDateDiary;
    if (diaryData == null || diaryData.id.isEmpty) return;

    if (diaryData.feedbackStatus == 'failed') {
      emit(state.copyWith(failedDiaryToRetry: diaryData));
      return;
    }

    await runBlocCatching(
      handleLoading: false,
      handleToast: true,
      doOnEventStart: () => emit(state.copyWith(isLoadingFeedback: true)),
      action: () async => await _getDiaryFeedbackUseCase(diaryData.id),
      doOnSuccess: (response) {
        if (response.status == FeedbackProcessStatus.processing) {
          emit(state.copyWith(
              isLoadingFeedback: false, processingDiaryId: diaryData.id));
          return;
        }
        if (response.status == FeedbackProcessStatus.failed) {
          addToastMessage(
              lookupAppLocalizations(getIt<GlobalBloc>().state.locale)
                  .home_ai_correct_failed_toast);
        }
        emit(state.copyWith(
            selectedDiaryFeedback: response.result, isLoadingFeedback: false));
      },
      doOnEventCompleted: () {
        if (!emit.isDone && state.isLoadingFeedback) {
          emit(state.copyWith(isLoadingFeedback: false));
        }
      },
    );
  }

  void _onResetSelectedDiaryFeedback(
      HomeResetSelectedDiaryFeedback event, Emitter<HomeState> emit) {
    emit(state.copyWith(selectedDiaryFeedback: null, processingDiaryId: null));
  }

  void _onClearFailedDiary(
      HomeClearFailedDiary event, Emitter<HomeState> emit) {
    emit(state.copyWith(failedDiaryToRetry: null));
  }

  Future<void> _onRefreshDiary(
      HomeRefreshDiary event, Emitter<HomeState> emit) async {
    final writtenDates = await _loadWrittenDates(emit, forceRefresh: true);
    final dateOnly = DateTime(
        state.selectedDay.year, state.selectedDay.month, state.selectedDay.day);

    final newCache = Map<DateTime, DiaryListItem>.from(state.diaryCache);
    newCache.remove(dateOnly);

    final userId = _resolveUserId();
    if (userId == null) {
      emit(state.copyWith(
          selectedDateDiary: null,
          isLoadingDiary: false,
          writtenDates: writtenDates));
      return;
    }

    // 💡 픽스: 현재 일기 상태가 'completed'이거나 'failed'라면 강제로 pending으로 바꾸지 않습니다!
    final currentStatus = state.selectedDateDiary?.feedbackStatus;
    final shouldFakePending =
        currentStatus != 'completed' && currentStatus != 'failed';

    await runBlocCatching(
        handleLoading: false,
        doOnEventStart: () => emit(state.copyWith(
              isLoadingDiary: true,
              diaryCache: newCache,
              // 조건에 맞을 때만 스피너를 위한 가짜 pending 상태를 넣습니다.
              selectedDateDiary: shouldFakePending
                  ? state.selectedDateDiary?.copyWith(feedbackStatus: 'pending')
                  : state.selectedDateDiary,
            )),
        action: () async => await _diaryRepository.getDiaryByDate(
            userId: userId, date: dateOnly),
        doOnSuccess: (diaryItem) {
          if (!_stillSelected(dateOnly, userId)) return;
          if (diaryItem != null) {
            emit(state.copyWith(
                selectedDateDiary: diaryItem,
                isLoadingDiary: false,
                writtenDates: writtenDates,
                diaryCache: {...state.diaryCache, dateOnly: diaryItem}));
          } else {
            emit(state.copyWith(
                selectedDateDiary: null,
                isLoadingDiary: false,
                writtenDates: writtenDates));
          }
        },
        doOnError: (_) {
          if (!_stillSelected(dateOnly, userId)) return;
          emit(state.copyWith(
              selectedDateDiary: null,
              isLoadingDiary: false,
              writtenDates: writtenDates));
        });
  }
}
