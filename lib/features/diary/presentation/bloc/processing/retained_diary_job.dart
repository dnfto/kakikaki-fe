import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';
import 'package:kakikaki/features/diary/presentation/bloc/processing/diary_processing_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Owns an iOS correction independently of the processing page.
class RetainedDiaryProcessing {
  RetainedDiaryProcessing._();

  static final instance = RetainedDiaryProcessing._();

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  final _current = ValueNotifier<RetainedDiaryJob?>(null);
  StreamSubscription<AuthState>? _authChanges;

  ValueListenable<RetainedDiaryJob?> get current => _current;

  RetainedDiaryJob? forUser(String? userId) {
    final job = _current.value;
    return job != null &&
            job.owner == userId &&
            job.bloc.isCurrentUser(job.owner)
        ? job
        : null;
  }

  bool canOpen(RetainedDiaryJob job) => identical(forUser(job.owner), job);

  RetainedDiaryJob start(String owner, DiaryWritePayload payload) {
    final running = forUser(owner);
    if (running != null && running.isProcessing) return running;

    final bloc = getIt<DiaryProcessingBloc>()..retainForLocalJob();
    final job = RetainedDiaryJob._(owner, payload, bloc);
    _replace(job);
    final client = SupabaseUtils.getClientOrNull();
    _authChanges = client?.auth.onAuthStateChange.listen((_) {
      if (identical(_current.value, job) &&
          client.auth.currentUser?.id != job.owner) {
        _replace(null);
      }
    });
    bloc.add(DiaryProcessingEvent.started(payload));
    return job;
  }

  void _replace(RetainedDiaryJob? job) {
    unawaited(_authChanges?.cancel());
    _authChanges = null;
    final old = _current.value;
    _current.value = job;
    if (old != null) unawaited(old.bloc.close());
  }
}

class RetainedDiaryJob {
  const RetainedDiaryJob._(this.owner, this.payload, this.bloc);

  final String owner;
  final DiaryWritePayload payload;
  final DiaryProcessingBloc bloc;

  bool get isProcessing => !bloc.state.isDone && !bloc.state.isError;
}
