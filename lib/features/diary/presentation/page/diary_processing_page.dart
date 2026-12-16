import 'package:kakikaki/app/service/analytics_service.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kakikaki/app/constants/constants.dart';
import 'package:kakikaki/app/router/router.dart';
import 'package:kakikaki/app/widget/widget.dart';
import 'package:kakikaki/core/base/base_page_state.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/diary/domain/model/diary_flow_models.dart';
import 'package:kakikaki/features/diary/presentation/bloc/processing/diary_processing_bloc.dart';
import 'package:kakikaki/features/diary/presentation/bloc/processing/retained_diary_job.dart';
import 'package:kakikaki/features/diary/presentation/widgets/diary_processing_word_deck.dart';
import 'package:kakikaki/features/points/presentation/feedback_points_dialog.dart';

class DiaryProcessingPage extends StatefulWidget {
  const DiaryProcessingPage({
    super.key,
    required DiaryWritePayload this.payload,
    this.retainedBloc,
    this.fromStatusCard = false,
  }) : diaryId = null;
  const DiaryProcessingPage.watching({super.key, required String this.diaryId})
      : payload = null,
        fromStatusCard = true,
        retainedBloc = null;

  final DiaryWritePayload? payload;
  final String? diaryId;
  final DiaryProcessingBloc? retainedBloc;
  final bool fromStatusCard;

  @override
  State<DiaryProcessingPage> createState() => _DiaryProcessingState();
}

class _DiaryProcessingState extends BaseScaffoldPageState<DiaryProcessingPage,
    DiaryProcessingBloc, DiaryProcessingState> {
  _DiaryProcessingState()
      : super(
          isAppBar: false,
          backgroundColor: Palette.gray10,
          horizontalMargin: 0,
          verticalMargin: 0,
          automaticallyImplyLeading: false,
          isBottomNavigationBar: false,
        );

  DiaryProcessingState? _announcedFailure;
  bool _completionLogged = false;

  bool get _usesLocalAi => widget.payload?.useLocalAi ?? false;

  @override
  DiaryProcessingBloc? getProvidedBloc() => widget.retainedBloc;

  @override
  void handleBlocStateListener(
      BuildContext context, DiaryProcessingState state) {
    super.handleBlocStateListener(context, state);
    if (!_completionLogged &&
        state.isDone &&
        !state.isError &&
        widget.payload != null) {
      _completionLogged = true;
      unawaited(AnalyticsService.event('diary_created', {
        'editor_variant':
            AnalyticsService.compactEditor ? 'compact' : 'control',
        'feedback_mode': _usesLocalAi ? 'offline' : 'online',
      }));
    }
    if (!_usesLocalAi ||
        !state.isError ||
        ModalRoute.of(context)?.isCurrent == false ||
        !identical(bloc.state, state) ||
        identical(_announcedFailure, state)) {
      return;
    }
    _announcedFailure = state;
    unawaited(CommonDialogue.showOneChoiceDialogue(
      context: context,
      title: state.unsavedLocalFeedback == null
          ? context.l10n.diary_processing_failed_title
          : context.l10n.diary_processing_local_save_failed_title,
      content: state.errorMessage,
      onElevatedButtonPressed: () {},
    ));
  }

  @override
  void initState() {
    super.initState();
    if (widget.retainedBloc != null) {
      if (bloc.state.isError) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) handleBlocStateListener(context, bloc.state);
        });
      }
    } else if (widget.diaryId case final diaryId?) {
      bloc.add(DiaryProcessingEvent.watchRequested(diaryId));
    } else {
      bloc.add(DiaryProcessingEvent.started(widget.payload!));
    }
  }

  @override
  Widget buildPage(BuildContext context, DiaryProcessingState state) {
    final l10n = context.l10n;
    final payload = widget.payload;
    final isComplete = state.isDone && !state.isError;
    final isProcessing = !state.isError && !state.isDone;
    final canContinueInApp = widget.retainedBloc != null;
    final canGoHomeWhileProcessing = !_usesLocalAi || canContinueInApp;
    final waitingNote = !_usesLocalAi
        ? l10n.diary_processing_other_screen
        : switch (defaultTargetPlatform) {
            TargetPlatform.iOS when state.hasSystemBackgroundTask =>
              l10n.diary_processing_local_ios_background,
            _ when canContinueInApp => l10n.diary_processing_local_in_app,
            TargetPlatform.android =>
              l10n.diary_processing_local_android_keep_open,
            _ => null,
          };
    final correction = state.unsavedLocalFeedback;
    final interrupted = state.interruptedDiaryId;
    final title = switch ((isComplete, state.isError, correction)) {
      (true, _, _) => l10n.diary_processing_done_title,
      (_, true, _) when interrupted != null => l10n.network_error_title,
      (_, true, null) => l10n.diary_processing_failed_title,
      (_, true, _) => l10n.diary_processing_local_save_failed_title,
      _ => l10n.diary_processing_analyzing_title,
    };
    final subtitle = switch ((isComplete, state.isError, _usesLocalAi)) {
      (true, _, _) => l10n.diary_processing_done_subtitle,
      (_, true, _) when interrupted != null =>
        l10n.network_connection_exception,
      (_, true, true) => null,
      (_, true, false) => state.errorMessage,
      (_, _, true) => l10n.diary_processing_local_analyzing_subtitle,
      _ => l10n.diary_processing_analyzing_subtitle,
    };
    return _buildLayout(
      content: [
        Text(title, style: context.h2_700Style, textAlign: TextAlign.center),
        if (subtitle != null) ...[
          const SizedBox(height: 10),
          Text(
            subtitle,
            style: context.h4_400Style.copyWith(
              color: state.isError ? Palette.red50 : Palette.gray50,
            ),
            textAlign: TextAlign.center,
          ),
        ],
        if (isProcessing) ...[
          const SizedBox(height: 24),
          const DiaryProcessingWordDeck(),
          if (waitingNote != null && !canGoHomeWhileProcessing) ...[
            const SizedBox(height: 16),
            Text(
              waitingNote,
              textAlign: TextAlign.center,
              style: context.h7_400Style.copyWith(color: Palette.gray50),
            ),
          ],
        ],
        if (!isComplete && correction != null) ...[
          const SizedBox(height: 24),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l10n.diary_feedback_corrected,
                      style: context.h6_700Style),
                  SelectableText(correction.corrected),
                  const SizedBox(height: 12),
                  Text(l10n.diary_ai_local_reason, style: context.h6_700Style),
                  SelectableText(correction.reason),
                ],
              ),
            ),
          ),
        ],
      ],
      actions: [
        if (isComplete)
          CommonElevatedButton(
            height: 48,
            text: l10n.diary_processing_go_feedback,
            backgroundColor: Palette.black,
            enabledTextColor: Palette.white,
            onPressed: state.result == null
                ? null
                : () async {
                    final result = await context.push<bool>(
                        '/diary/feedback?fromHome=true',
                        extra: state.result);
                    if (context.mounted && result == true) context.go('/home');
                  },
          )
        else if (isProcessing && canGoHomeWhileProcessing) ...[
          if (waitingNote != null) ...[
            BubbleContainer(
              arrowDirection: ArrowDirection.bottomCenter,
              child: Text(
                waitingNote,
                textAlign: TextAlign.center,
                style: context.h7_600Style
                    .copyWith(color: context.palette.onPrimary),
              ),
            ),
            const SizedBox(height: 12),
          ],
          CommonElevatedButton(
            text: l10n.diary_processing_go_home,
            onPressed: () => context.go('/home'),
          ),
        ] else if (interrupted != null) ...[
          CommonElevatedButton(
            text: l10n.action_retry,
            onPressed: () =>
                bloc.add(DiaryProcessingEvent.watchRequested(interrupted)),
          ),
          const SizedBox(height: 8),
          CommonOutlinedButton(
            label: l10n.diary_processing_go_home,
            onPressed: () => context.go('/home'),
          ),
        ] else if (state.isError &&
            payload != null &&
            (_usesLocalAi || state.canRetryOnlineSubmission)) ...[
          if (state.needsPoints)
            CommonElevatedButton(
              text: l10n.points_title,
              backgroundColor: Palette.black,
              enabledTextColor: Palette.white,
              onPressed: () => const PointsRoute().push<void>(context),
            )
          else
            CommonElevatedButton(
              text: feedbackButtonLabel(context, l10n.action_retry,
                  _usesLocalAi ? null : payload.expectedOnlineFeedbackCost),
              backgroundColor: Palette.black,
              enabledTextColor: Palette.white,
              onPressed: () => bloc.add(DiaryProcessingEvent.started(payload)),
            ),
          const SizedBox(height: 8),
          CommonOutlinedButton(
            label: widget.fromStatusCard && correction != null
                ? MaterialLocalizations.of(context).backButtonTooltip
                : l10n.diary_processing_back_to_write,
            onPressed: () {
              if (widget.retainedBloc != null &&
                  (!widget.fromStatusCard || correction == null)) {
                RetainedDiaryProcessing.instance.leaveFailedJob(bloc);
              }
              if (widget.fromStatusCard && correction == null) {
                DiaryWriteRoute(
                  dateMillis: payload.date.millisecondsSinceEpoch,
                  diaryId: payload.diaryId,
                ).pushReplacement(context);
              } else if (context.canPop()) {
                context.pop(false);
              } else {
                context.go('/home');
              }
            },
          ),
        ] else if (state.isError &&
            !_usesLocalAi &&
            !state.canRetryOnlineSubmission)
          CommonElevatedButton(
            text: state.feedbackCostChanged
                ? MaterialLocalizations.of(context).backButtonTooltip
                : l10n.diary_processing_go_home,
            backgroundColor: Palette.black,
            enabledTextColor: Palette.white,
            onPressed: () {
              if (state.feedbackCostChanged && context.canPop()) {
                context.pop(false);
              } else {
                context.go('/home');
              }
            },
          ),
      ],
    );
  }

  Widget _buildLayout({
    required List<Widget> content,
    required List<Widget> actions,
  }) {
    return PopScope(
      canPop: widget.fromStatusCard,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints:
                        BoxConstraints(minHeight: constraints.maxHeight),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: content,
                    ),
                  ),
                ),
              ),
            ),
            if (actions.isNotEmpty) ...[const SizedBox(height: 24), ...actions],
          ],
        ),
      ),
    );
  }
}
