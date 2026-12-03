import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/constants/palette.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/error/error_reporter.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/domain/usecase/get_diary_feedback_usecase.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 앱 전역에서 일기 피드백 완료/실패를 감지해 스낵바를 표시한다.
class DiaryFeedbackRealtimeNotificationService {
  DiaryFeedbackRealtimeNotificationService._();

  static final DiaryFeedbackRealtimeNotificationService instance =
      DiaryFeedbackRealtimeNotificationService._();

  bool _started = false;
  String? _subscribedUserId;
  GlobalKey<ScaffoldMessengerState>? _messengerKey;
  StreamSubscription<DiaryListItem?>? _diaryUpdates;
  StreamSubscription<AuthState>? _authStateSub;

  void start({
    required GlobalKey<ScaffoldMessengerState> messengerKey,
  }) {
    _messengerKey = messengerKey;
    if (_started) return;
    _started = true;

    _bindRealtimeChannelForCurrentUser();

    final client = SupabaseUtils.getClientOrNull();
    if (client == null) return;

    _authStateSub = client.auth.onAuthStateChange.listen((_) {
      _bindRealtimeChannelForCurrentUser();
    });
  }

  void stop() {
    _authStateSub?.cancel();
    _authStateSub = null;
    unawaited(_diaryUpdates?.cancel());
    _diaryUpdates = null;
    _subscribedUserId = null;
    _started = false;
  }

  void _bindRealtimeChannelForCurrentUser() {
    final client = SupabaseUtils.getClientOrNull();
    final userId = getIt<DiaryRepository>().currentUserId;
    if (client == null || userId == null || userId.isEmpty) {
      unawaited(_diaryUpdates?.cancel());
      _diaryUpdates = null;
      _subscribedUserId = null;
      return;
    }

    if (_subscribedUserId == userId && _diaryUpdates != null) return;

    unawaited(_diaryUpdates?.cancel());
    _subscribedUserId = userId;

    final repository = getIt<DiaryRepository>();
    final processingDiaries = <String>{};
    Set<String>? changesDuringSeed;
    bool isCurrentUser() =>
        _subscribedUserId == userId && repository.currentUserId == userId;

    Future<void> seedProcessingDiaries() async {
      final changes = <String>{};
      changesDuringSeed = changes;
      try {
        final ids = await repository.getProcessingDiaryIds(userId: userId);
        if (isCurrentUser() && identical(changesDuringSeed, changes)) {
          // Events seen while the query was in flight supersede its snapshot.
          processingDiaries.addAll(ids.difference(changes));
        }
      } on Exception catch (error) {
        ErrorReporter.ignoreExpected(error, context: 'load processing diaries');
      } finally {
        if (identical(changesDuringSeed, changes)) changesDuringSeed = null;
      }
    }

    _diaryUpdates = repository.watchUpdates().listen((diary) {
      if (!isCurrentUser()) return;
      if (diary == null) {
        // Old pending entries may have finished while Realtime was disconnected.
        processingDiaries.clear();
        unawaited(seedProcessingDiaries());
        return;
      }
      changesDuringSeed?.add(diary.id);
      if (diary.feedbackStatus == 'pending' ||
          diary.feedbackStatus == 'processing') {
        processingDiaries.add(diary.id);
        return;
      }
      if (!processingDiaries.remove(diary.id) ||
          (diary.feedbackStatus != 'completed' &&
              diary.feedbackStatus != 'failed')) {
        return;
      }
      final status = GetDiaryFeedbackUseCase.statusFor(diary);
      final l10n = lookupAppLocalizations(getIt<GlobalBloc>().state.locale);
      final completed = status == FeedbackProcessStatus.completed;
      _showSnackBar(
        SnackBar(
          content: Text(completed
              ? l10n.diary_feedback_realtime_completed
              : l10n.diary_feedback_realtime_failed),
          backgroundColor: Palette.black,
          duration: const Duration(seconds: 4),
        ),
      );
    });
  }

  void _showSnackBar(SnackBar snackBar) {
    final messenger = _messengerKey?.currentState;
    if (messenger == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(snackBar);
  }
}
