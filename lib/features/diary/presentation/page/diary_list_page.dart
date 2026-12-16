import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/constants/constants.dart';
import 'package:kakikaki/app/router/router.dart';
import 'package:kakikaki/app/widget/card/diary_card.dart';
import 'package:kakikaki/app/widget/view/empty_state_widget.dart';
import 'package:kakikaki/core/base/base_page_state.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/diary/domain/model/diary_length_limit.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';
import 'package:kakikaki/features/diary/presentation/bloc/processing/retained_diary_job.dart';
import 'package:kakikaki/features/diary/presentation/widgets/retained_diary_status.dart';
import 'package:kakikaki/features/points/presentation/feedback_points_dialog.dart';
import 'package:kakikaki/features/diary/presentation/bloc/list/diary_list_bloc.dart';

class DiaryListPage extends StatefulWidget {
  const DiaryListPage({super.key});

  @override
  State<DiaryListPage> createState() => _DiaryListPageState();
}

class _DiaryListPageState
    extends BaseScaffoldPageState<DiaryListPage, DiaryListBloc, DiaryListState>
    with WidgetsBindingObserver {
  _DiaryListPageState()
      : super(
          backgroundColor: Palette.gray10,
          horizontalMargin: 0,
          verticalMargin: 0,
        );

  DiaryListState? _handledProcessingNavigation;

  @override
  bool get showDefaultError => true;

  @override
  VoidCallback? get onRetry =>
      () => bloc.add(const DiaryListEvent.loadRequested());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    bloc.add(const DiaryListEvent.started());
    bloc.add(const DiaryListEvent.loadRequested());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      bloc.add(const DiaryListEvent.loadRequested());
    }
  }

  @override
  void handleBlocStateListener(BuildContext context, DiaryListState state) {
    super.handleBlocStateListener(context, state);

    if (state.processingDiaryId case final diaryId?) {
      if (!identical(bloc.state, state) ||
          identical(_handledProcessingNavigation, state)) {
        return;
      }
      _handledProcessingNavigation = state;
      bloc.add(const DiaryListEvent.navigationHandled());
      if (ModalRoute.of(context)?.isCurrent == false) return;
      DiaryProcessingRoute(diaryId: diaryId).push<bool>(context).then((_) {
        if (context.mounted) bloc.add(const DiaryListEvent.loadRequested());
      });
      return;
    }
    if (identical(bloc.state, state)) _handledProcessingNavigation = null;
    if (state.navigateToFeedbackPayload != null) {
      // push 뒤에 <bool>을 명시하고, .then()으로 돌아왔을 때의 결과를 받음
      context
          .push<bool>(
        '/diary/feedback',
        extra: jsonEncode(state.navigateToFeedbackPayload!.toJson()),
      )
          .then((isModified) {
        // 삭제나 수정이 일어나서 pop(true)로 돌아왔다면 리스트 새로고침
        if (isModified == true && context.mounted) {
          bloc.add(const DiaryListEvent.loadRequested());
        }
      });

      bloc.add(const DiaryListEvent.navigationHandled());
    }
  }

  @override
  bool get enablePullToRefresh => true;

  @override
  Future<void> onRefresh() async =>
      bloc.add(const DiaryListEvent.loadRequested());

  @override
  String get appBarTitle => context.l10n.diary_list_title;

  @override
  Widget buildPage(BuildContext context, DiaryListState state) {
    return RetainedDiaryBuilder(
      onSaved: () => bloc.add(const DiaryListEvent.loadRequested()),
      builder: (context, job) => _buildList(context, state, job),
    );
  }

  Widget _buildList(
      BuildContext context, DiaryListState state, RetainedDiaryJob? job) {
    if (job == null &&
        !commonState.isLoading &&
        state.diaries.isEmpty &&
        !commonState.isError) {
      return EmptyStateWidget(
        icon: Icons.edit_note_outlined,
        text: context.l10n.diary_list_empty,
        topPadding: 180,
      );
    }

    final diaries = job == null
        ? state.diaries
        : state.diaries.where((diary) => !job.replaces(diary)).toList();
    // The repository returns the newest entries first, including future dates.
    final position = job == null
        ? -1
        : diaries
            .takeWhile((diary) => diary.createdAt.isAfter(job.payload.date))
            .length;
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: diaries.length + (job == null ? 0 : 1),
      itemBuilder: (context, index) {
        if (job != null && index == position) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: RetainedDiaryCard(job: job),
          );
        }
        final offset = job != null && index > position ? 1 : 0;
        return _buildDiaryCard(context, diaries[index - offset]);
      },
    );
  }

  Widget _buildDiaryCard(BuildContext context, DiaryListItem diary) {
    final localDate = diary.createdAt.toLocal();
    final dateText = context.l10n.diary_list_date_format(
      localDate.year,
      localDate.month,
      localDate.day,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DiaryCard(
        diary: diary,
        date: dateText,
        onTap: () async {
          if (diary.feedbackStatus == 'failed') {
            final maximumLength = DiaryLengthLimit.maximum(
              hasPremiumAccess: getIt<GlobalBloc>().state.isPremium,
            );
            if (DiaryLengthLimit.count(diary.content) > maximumLength) {
              final saved = await DiaryWriteRoute(
                dateMillis: diary.createdAt.millisecondsSinceEpoch,
                initialContent: diary.content,
                diaryId: diary.id,
              ).push<bool>(context);
              if (saved == true && context.mounted) {
                bloc.add(const DiaryListEvent.loadRequested());
              }
              return;
            }

            final feedbackCost = await confirmOnlineFeedbackRetry(context);

            if (feedbackCost != null && context.mounted) {
              final payload = DiaryWritePayload(
                date: localDate,
                topic: '',
                content: diary.content,
                diaryId: diary.id,
                expectedOnlineFeedbackCost: feedbackCost,
              );
              context
                  .push<bool>('/diary/processing',
                      extra: jsonEncode(payload.toJson()))
                  .then((_) {
                if (context.mounted) {
                  bloc.add(const DiaryListEvent.loadRequested());
                }
              });
            }
          } else {
            bloc.add(DiaryListEvent.feedbackRequested(diary));
          }
        },
        isProcessing: diary.feedbackStatus == 'pending' ||
            diary.feedbackStatus == 'processing',
        isFailed: diary.feedbackStatus == 'failed',
      ),
    );
  }
}
