import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kakikaki/app/constants/constants.dart';
import 'package:kakikaki/app/router/router.dart';
import 'package:kakikaki/app/widget/widget.dart';
import 'package:kakikaki/core/base/base_page_state.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/diary/domain/model/diary_flow_models.dart';
import 'package:kakikaki/features/diary/presentation/bloc/processing/diary_processing_bloc.dart';
import 'package:kakikaki/features/diary/presentation/widgets/diary_processing_word_deck.dart';
import 'package:kakikaki/features/points/presentation/feedback_points_dialog.dart';

class DiaryProcessingPage extends StatefulWidget {
  const DiaryProcessingPage({super.key, required this.payload});
  final DiaryWritePayload payload;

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

  @override
  void handleBlocStateListener(
      BuildContext context, DiaryProcessingState state) {
    super.handleBlocStateListener(context, state);
    if (!widget.payload.useLocalAi ||
        !state.isError ||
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
    bloc.add(DiaryProcessingEvent.started(widget.payload));
  }

  @override
  Widget buildPage(BuildContext context, DiaryProcessingState state) {
    final l10n = context.l10n;
    if (state.isDone && !state.isError) {
      return PopScope(
        canPop: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            children: [
              const SizedBox(height: 48),
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(l10n.diary_processing_done_title,
                          style: context.h2_700Style,
                          textAlign: TextAlign.center),
                      const SizedBox(height: 10),
                      Text(l10n.diary_processing_done_subtitle,
                          style: context.h4_400Style
                              .copyWith(color: Palette.gray50),
                          textAlign: TextAlign.center),
                    ],
                  ),
                ),
              ),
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
                        if (context.mounted && result == true) {
                          context.go('/home');
                        }
                      },
              ),
            ],
          ),
        ),
      );
    }
    final isProcessing = !state.isError && !state.isDone;
    final correction = state.unsavedLocalFeedback;
    final title = switch ((state.isError, state.isDone, correction)) {
      (true, _, null) => l10n.diary_processing_failed_title,
      (true, _, _) => l10n.diary_processing_local_save_failed_title,
      _ => l10n.diary_processing_analyzing_title,
    };
    return PopScope(
      canPop: false,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: const EdgeInsets.only(top: 36, bottom: 32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    children: [
                      Text(
                        title,
                        style: context.h2_700Style,
                        textAlign: TextAlign.center,
                      ),
                      if (!state.isError || !widget.payload.useLocalAi) ...[
                        const SizedBox(height: 10),
                        Text(
                          state.isError
                              ? state.errorMessage
                              : widget.payload.useLocalAi
                                  ? l10n
                                      .diary_processing_local_analyzing_subtitle
                                  : l10n.diary_processing_analyzing_subtitle,
                          style: context.h4_400Style.copyWith(
                            color:
                                state.isError ? Palette.red50 : Palette.gray50,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                      if (isProcessing) ...[
                        const SizedBox(height: 24),
                        const DiaryProcessingWordDeck(),
                      ],
                      if (correction != null) ...[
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
                                Text(l10n.diary_ai_local_reason,
                                    style: context.h6_700Style),
                                SelectableText(correction.reason),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 24),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isProcessing && !widget.payload.useLocalAi)
                        Column(
                          children: [
                            BubbleContainer(
                                arrowDirection: ArrowDirection.bottomCenter,
                                text: l10n.diary_processing_other_screen),
                            const SizedBox(height: 12),
                            CommonElevatedButton(
                                text: l10n.diary_processing_go_home,
                                onPressed: () => context.go('/home')),
                          ],
                        ),
                      if (state.isError &&
                          (widget.payload.useLocalAi ||
                              state.canRetryOnlineSubmission)) ...[
                        if (state.needsPoints) ...[
                          CommonElevatedButton(
                            text: l10n.points_title,
                            backgroundColor: Palette.black,
                            enabledTextColor: Palette.white,
                            onPressed: () =>
                                const PointsRoute().push<void>(context),
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (!state.needsPoints)
                          CommonElevatedButton(
                            text: feedbackButtonLabel(
                              context,
                              l10n.action_retry,
                              widget.payload.useLocalAi
                                  ? null
                                  : widget.payload.expectedOnlineFeedbackCost,
                            ),
                            backgroundColor: Palette.black,
                            enabledTextColor: Palette.white,
                            onPressed: () => bloc.add(
                                DiaryProcessingEvent.started(widget.payload)),
                          ),
                        const SizedBox(height: 8),
                        CommonOutlinedButton(
                          label: l10n.diary_processing_back_to_write,
                          onPressed: () => context.canPop()
                              ? context.pop(false)
                              : context.go('/home'),
                        ),
                      ],
                      if (state.isError &&
                          !widget.payload.useLocalAi &&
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
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
