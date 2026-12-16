import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/widget/card/diary_card.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/presentation/bloc/processing/diary_processing_bloc.dart';
import 'package:kakikaki/features/diary/presentation/bloc/processing/retained_diary_job.dart';

String? _account(GlobalState state) => state.isLoggedIn ? state.user?.id : null;

/// Local inference has no pending database row. Show the current account's
/// in-memory job until the saved diary can take its place.
class RetainedDiaryBuilder extends StatelessWidget {
  const RetainedDiaryBuilder({super.key, required this.builder, this.onSaved});

  final Widget Function(BuildContext, RetainedDiaryJob?) builder;
  final VoidCallback? onSaved;

  @override
  Widget build(BuildContext context) {
    final jobs = RetainedDiaryProcessing.instance;
    return ValueListenableBuilder(
      valueListenable: jobs.current,
      builder: (context, job, _) {
        if (job == null || job.bloc.state.isDone) return builder(context, null);
        return BlocSelector<GlobalBloc, GlobalState, String?>(
          bloc: getIt<GlobalBloc>(),
          selector: _account,
          builder: (context, account) {
            if (job.owner != account || !jobs.canOpen(job)) {
              return builder(context, null);
            }
            return BlocConsumer<DiaryProcessingBloc, DiaryProcessingState>(
              key: ObjectKey(job),
              bloc: job.bloc,
              listenWhen: (previous, next) => !previous.isDone && next.isDone,
              listener: (context, state) {
                if (jobs.canOpen(job) &&
                    _account(getIt<GlobalBloc>().state) == job.owner) {
                  onSaved?.call();
                }
              },
              builder: (context, state) => builder(
                context,
                state.isDone || !jobs.canOpen(job) ? null : job,
              ),
            );
          },
        );
      },
    );
  }
}

class RetainedDiaryCard extends StatefulWidget {
  const RetainedDiaryCard({super.key, required this.job});

  final RetainedDiaryJob job;

  @override
  State<RetainedDiaryCard> createState() => _RetainedDiaryCardState();
}

class _RetainedDiaryCardState extends State<RetainedDiaryCard> {
  bool _opening = false;

  Future<void> _open() async {
    final account = _account(getIt<GlobalBloc>().state);
    if (_opening ||
        RetainedDiaryProcessing.instance.forUser(account) != widget.job) {
      return;
    }
    _opening = true;
    try {
      await context.push<bool>('/diary/processing?watch=true',
          extra: widget.job);
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    final payload = job.payload;
    final date = payload.date.toLocal();
    return DiaryCard(
      diary: DiaryListItem(
        id: payload.diaryId ?? '',
        content: payload.content,
        createdAt: date,
      ),
      date:
          context.l10n.diary_list_date_format(date.year, date.month, date.day),
      isProcessing: job.isProcessing,
      isFailed: job.bloc.state.isError,
      onTap: _open,
    );
  }
}
