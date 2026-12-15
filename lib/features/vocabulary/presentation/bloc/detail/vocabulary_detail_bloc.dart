import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/core/base/bloc/base_bloc.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/core/domain/model/part_of_speech.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/diary/domain/model/diary_feedback_result.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/domain/usecase/get_diary_feedback_usecase.dart';
import 'package:kakikaki/features/study/domain/repository/study_repository.dart';
import 'package:kakikaki/features/vocabulary/data/source/vocabulary_list_remote_data_source.dart';
import 'package:kakikaki/features/vocabulary/domain/enum/vocabulary_type.dart';
import 'package:kakikaki/features/vocabulary/domain/repository/vocabulary_detail_repository.dart';
import 'package:kakikaki/features/vocabulary/presentation/bloc/list/vocabulary_list_bloc.dart';
import 'package:kakikaki/l10n/app_localizations.dart';

part 'vocabulary_detail_bloc.freezed.dart';
part 'vocabulary_detail_event.dart';
part 'vocabulary_detail_state.dart';

@injectable
class VocabularyDetailBloc
    extends BaseBloc<VocabularyDetailEvent, VocabularyDetailState> {
  VocabularyDetailBloc(
    this._repository,
    this._getDiaryFeedbackUseCase,
    this._diaryRepository,
    this._vocabularyBloc,
    this._studyRepository,
  ) : super(const VocabularyDetailState()) {
    onWithoutAutoLoading<VocabularyDetailLoaded>(_onDetailLoaded);
    onWithoutAutoLoading<VocabularyDetailDiaryFeedbackRequested>(
        _onDiaryFeedbackRequested);
    onWithoutAutoLoading<VocabularyDetailRealtimeUpdated>(_onRealtimeUpdated);
    onWithoutAutoLoading<VocabularyDetailDiaryFeedbackReset>(
        (e, emit) => emit(state.copyWith(readyDiaryFeedback: null)));
    onWithoutAutoLoading<VocabularyDetailBookmarkChanged>(
        (e, emit) => emit(state.copyWith(hasBookmarkChanged: true)));
    on<VocabularyDetailMoveToFolderRequested>(_onMoveToFolderRequested);
    on<VocabularyDetailUnbookmarkRequested>(_onUnbookmarkRequested);
    onWithoutAutoLoading<VocabularyDetailExcludedPopupShown>(
        (e, emit) => emit(state.copyWith(showExcludedPopup: false)));
  }

  final VocabularyDetailRepository _repository;
  final GetDiaryFeedbackUseCase _getDiaryFeedbackUseCase;
  final DiaryRepository _diaryRepository;
  final VocabularyListBloc _vocabularyBloc;
  final StudyRepository _studyRepository;

  StreamSubscription<DiaryListItem?>? _realtimeSubscription;
  Timer? _fallbackTimer;
  int _detailRequestVersion = 0;

  void _cleanupRealtimeAndTimer() {
    _realtimeSubscription?.cancel();
    _realtimeSubscription = null;
    _fallbackTimer?.cancel();
    _fallbackTimer = null;
  }

  @override
  Future<void> close() {
    _detailRequestVersion++;
    _cleanupRealtimeAndTimer();
    return super.close();
  }

  Future<void> _onDetailLoaded(
      VocabularyDetailLoaded event, Emitter<VocabularyDetailState> emit) async {
    final requestVersion = ++_detailRequestVersion;
    _cleanupRealtimeAndTimer();

    final currentList = _vocabularyBloc.state.filteredItems;
    final currentIndex = currentList.indexWhere(
        (item) => item.id == event.targetId && item.type == event.type);

    if (currentIndex == -1) {
      emit(state.copyWith(
          isLoading: false,
          errorMessage: lookupAppLocalizations(getIt<GlobalBloc>().state.locale)
              .vocabulary_toast_word_removed));
      return;
    }

    final wordIds = currentList.map((e) => e.id).toList();
    final switchingItem =
        state.targetId != event.targetId || state.type != event.type.name;

    if (switchingItem) {
      emit(state.copyWith(
        diaryId: null,
        readyDiaryFeedback: null,
        isDiaryFetching: false,
        isDiaryProcessing: false,
      ));
    }

    if (event.showLoading) {
      emit(state.copyWith(
          isLoading: true,
          errorMessage: '',
          currentIndex: currentIndex,
          wordIds: wordIds));
    }

    await runBlocCatching(
      handleLoading: false,
      action: () async {
        final userId = getIt<GlobalBloc>().state.user?.id;
        final detail = await _repository.fetchDetailById(event.targetId,
            userId: userId, type: event.type, forceRefresh: !event.showLoading);
        if (detail == null) throw Exception('단어 정보를 찾을 수 없어요.');
        return detail;
      },
      doOnSuccess: (detail) {
        if (requestVersion != _detailRequestVersion) return;
        final isSameWord = state.word.isNotEmpty &&
            state.word == detail.word &&
            state.type == detail.type;
        final isExcluded = isSameWord &&
            (state.diaryId != null && state.diaryId!.isNotEmpty) &&
            (detail.diaryId == null || detail.diaryId!.isEmpty);

        emit(state.copyWith(
          targetId: event.targetId,
          word: detail.word,
          reading: detail.reading,
          ruby: detail.ruby,
          pos: detail.pos,
          meaningTranslated: detail.meaningTranslated,
          exampleJp: detail.exampleJp,
          exampleTranslated: detail.exampleTranslated,
          exampleEn: detail.exampleEn,
          examples: detail.examples,
          level: detail.level,
          diaryId: detail.diaryId,
          type: detail.type,
          studyItemId: detail.studyItemId,
          folderId: detail.folderId,
          isLoading: false,
          errorMessage: '',
          currentIndex: currentIndex,
          wordIds: wordIds,
          isInitialLoad: false,
          isDiaryFetching: false,
          isDiaryProcessing: false,
          showExcludedPopup: isExcluded,
        ));
      },
      doOnError: (e) {
        if (requestVersion != _detailRequestVersion) return;
        emit(state.copyWith(
            isLoading: false,
            errorMessage:
                lookupAppLocalizations(getIt<GlobalBloc>().state.locale)
                    .vocabulary_toast_load_failed));
      },
    );
  }

  Future<void> _onDiaryFeedbackRequested(
      VocabularyDetailDiaryFeedbackRequested event,
      Emitter<VocabularyDetailState> emit) async {
    final diaryId = state.diaryId;
    if (diaryId == null ||
        diaryId.isEmpty ||
        state.isDiaryFetching ||
        state.isDiaryProcessing) {
      return;
    }
    final requestVersion = _detailRequestVersion;

    emit(state.copyWith(isDiaryFetching: true));

    await runBlocCatching(
      handleLoading: false,
      handleToast: true,
      action: () async {
        return _getDiaryFeedbackUseCase(diaryId);
      },
      doOnSuccess: (response) async {
        if (requestVersion != _detailRequestVersion ||
            state.diaryId != diaryId) {
          return;
        }
        if (response.status == FeedbackProcessStatus.processing) {
          emit(state.copyWith(isDiaryFetching: false, isDiaryProcessing: true));
          _cleanupRealtimeAndTimer();

          void report(DiaryListItem diary) {
            if (!isClosed &&
                requestVersion == _detailRequestVersion &&
                state.diaryId == diaryId &&
                state.isDiaryProcessing) {
              add(VocabularyDetailEvent.realtimeUpdated(diary.toJson()));
            }
          }

          Future<void> check() async {
            try {
              report(await _diaryRepository.getDiary(diaryId));
            } catch (_) {}
          }

          _realtimeSubscription =
              _diaryRepository.watchUpdates(diaryId: diaryId).listen((diary) {
            if (diary == null) {
              unawaited(check());
            } else {
              report(diary);
            }
          });

          int attempts = 0;
          _fallbackTimer = Timer.periodic(const Duration(seconds: 3), (timer) {
            attempts++;
            if (attempts >= 6) {
              _cleanupRealtimeAndTimer();
              if (!isClosed &&
                  requestVersion == _detailRequestVersion &&
                  state.diaryId == diaryId) {
                add(VocabularyDetailEvent.realtimeUpdated({
                  'id': diaryId,
                  'feedback_status': 'timeout',
                }));
              }
              return;
            }
            unawaited(check());
          });

          return;
        }

        if (response.status == FeedbackProcessStatus.failed) {
          addToastMessage(
              lookupAppLocalizations(getIt<GlobalBloc>().state.locale)
                  .home_ai_correct_failed_toast);
        }

        emit(state.copyWith(
          isDiaryFetching: false,
          isDiaryProcessing: false,
          readyDiaryFeedback: response.result,
        ));
      },
      doOnError: (e) {
        if (requestVersion != _detailRequestVersion) return;
        _cleanupRealtimeAndTimer();
        emit(state.copyWith(isDiaryFetching: false, isDiaryProcessing: false));
      },
    );
  }

  // [핵심 수정] 백그라운드 감지 이벤트에서 pending/processing 상태도 UI에 반영하도록 수정
  Future<void> _onRealtimeUpdated(VocabularyDetailRealtimeUpdated event,
      Emitter<VocabularyDetailState> emit) async {
    final diaryData = event.diaryData;
    if (state.diaryId == null || diaryData['id'] != state.diaryId) return;
    final status = diaryData['feedback_status']?.toString() ?? '';

    // 아직 진행 중이라면 UI만 '처리중'으로 업데이트하고 구독 유지
    if (status == 'pending' || status == 'processing') {
      emit(state.copyWith(isDiaryProcessing: true, isDiaryFetching: false));
      return;
    }

    // 처리가 완료되었거나 실패했다면 구독 취소 및 최종 결과 반영
    if (status == 'completed' || status == 'failed' || status == 'timeout') {
      _cleanupRealtimeAndTimer();
      emit(state.copyWith(isDiaryFetching: false, isDiaryProcessing: false));

      if (status == 'completed' && state.wordIds.isNotEmpty) {
        final list = _vocabularyBloc.state.filteredItems;
        if (state.currentIndex >= 0 && state.currentIndex < list.length) {
          final item = list[state.currentIndex];
          if (!isClosed) {
            add(VocabularyDetailEvent.detailLoaded(item.id,
                type: item.type, showLoading: false));
          }
        }
      }
    }
  }

  Future<void> _onMoveToFolderRequested(
      VocabularyDetailMoveToFolderRequested event,
      Emitter<VocabularyDetailState> emit) async {
    if (state.studyItemId == null) return;

    emit(state.copyWith(folderId: event.folderId));

    getIt<VocabularyListBloc>().add(
        VocabularyListEvent.updateItemFolderOptimistically(
            state.studyItemId!, event.folderId));

    await runBlocCatching(
      handleLoading: false,
      handleToast: true,
      action: () async {
        await _studyRepository.updateStudyItemFolder(
            itemId: state.studyItemId!, folderId: event.folderId);
      },
      doOnSuccess: (_) {
        addToastMessage(lookupAppLocalizations(getIt<GlobalBloc>().state.locale)
            .study_toast_folder_changed);
      },
    );
  }

  Future<void> _onUnbookmarkRequested(VocabularyDetailUnbookmarkRequested event,
      Emitter<VocabularyDetailState> emit) async {
    final userId = getIt<GlobalBloc>().state.user?.id;
    final studyItemId = state.studyItemId;
    final targetId = state.targetId;
    final type = state.type;

    if (userId == null || studyItemId == null || targetId == null) return;

    await runBlocCatching(
      handleLoading: true,
      handleToast: true,
      action: () async {
        final client = SupabaseUtils.getClientOrNull();
        if (client == null) {
          throw Exception(
              lookupAppLocalizations(getIt<GlobalBloc>().state.locale)
                  .vocabulary_toast_server_init);
        }

        await client.rpc('remove_vocabulary_bookmarks', params: {
          'p_word_ids': type == 'word' ? [targetId] : <int>[],
          'p_grammar_ids': type == 'grammar' ? [targetId] : <int>[],
        });
        VocabularyListRemoteDataSource.invalidateBookmarksFor(userId);
      },
      doOnSuccess: (_) {
        _vocabularyBloc.add(const VocabularyListEvent.refresh());
        emit(state.copyWith(hasBookmarkChanged: true));
        addToastMessage(lookupAppLocalizations(getIt<GlobalBloc>().state.locale)
            .vocabulary_toast_removed);
      },
    );
  }
}
