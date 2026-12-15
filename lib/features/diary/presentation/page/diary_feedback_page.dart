import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kakikaki/app/constants/constants.dart';
import 'package:kakikaki/app/router/router.dart';
import 'package:kakikaki/app/widget/dialogue/premium_dialog_hleper.dart';
import 'package:kakikaki/app/widget/text/ruby_text.dart';
import 'package:kakikaki/app/widget/view/empty_state_widget.dart';
import 'package:kakikaki/app/widget/widget.dart';
import 'package:kakikaki/core/base/base_page_state.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/core/utils/weekday_utils.dart';
import 'package:kakikaki/features/diary/domain/model/diary_flow_models.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_language.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/presentation/bloc/feedback/diary_feedback_bloc.dart';
import 'package:kakikaki/features/diary/presentation/widgets/ruby_text_with_highlights.dart';

class DiaryFeedbackPage extends StatefulWidget {
  const DiaryFeedbackPage(
      {super.key,
      required this.result,
      this.fromHome = false,
      this.readOnly = false});

  final DiaryFeedbackResult result;
  final bool fromHome;
  final bool readOnly;

  @override
  State<DiaryFeedbackPage> createState() => _DiaryFeedbackPageState();
}

class _DiaryFeedbackPageState extends BaseScaffoldPageState<DiaryFeedbackPage,
    DiaryFeedbackBloc, DiaryFeedbackState> with SingleTickerProviderStateMixin {
  _DiaryFeedbackPageState()
      : super(
            backgroundColor: Palette.gray10,
            horizontalMargin: 0,
            verticalMargin: 0,
            isBottomNavigationBar: false,
            automaticallyImplyLeading: true);

  bool _hasPopped = false;
  bool _canPop = false;

  bool _showCorrected = false;
  bool _showFurigana = true;
  final _expandedExamples = <(String, String, String)>{};
  late final _diaryRepository = getIt<DiaryRepository>();
  String? _sharingOwner;
  bool? _shared;
  bool _sharingLoadFailed = false;
  bool _loadingSharing = false;
  bool _savingSharing = false;

  final ScrollController _recommendationScrollController = ScrollController();
  late final TabController _tabController;

  bool get _isFailed => widget.result.analysisFailed;
  bool get _hasCorrection =>
      !_isFailed &&
      widget.result.correctedText.isNotEmpty &&
      widget.result.correctedText != widget.result.originalText;

  bool get _canManageSharing =>
      _sharingOwner != null && _diaryRepository.currentUserId == _sharingOwner;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);

    _showCorrected = _hasCorrection;

    if (!widget.readOnly &&
        !widget.result.feedbackSkipped &&
        !_isFailed &&
        widget.result.correctedText.trim().isNotEmpty) {
      _sharingOwner = _diaryRepository.currentUserId;
      if (_sharingOwner != null) unawaited(_loadSharing());
    }

    bloc.add(DiaryFeedbackEvent.loadBookmarksRequested(
        diaryId: widget.result.diaryId,
        recommendations: widget.result.recommendations));
  }

  @override
  void dispose() {
    _tabController.dispose();
    _recommendationScrollController.dispose();
    super.dispose();
  }

  @override
  VoidCallback? get appBarLeadingActionGetter =>
      widget.readOnly ? null : () => _handleBackPressed();

  @override
  bool get enablePullToRefresh => !widget.readOnly;

  @override
  Future<void> onRefresh() async {
    bloc.add(DiaryFeedbackEvent.loadBookmarksRequested(
        diaryId: widget.result.diaryId,
        recommendations: widget.result.recommendations,
        forceRefresh: true));
    if (_canManageSharing && !_savingSharing) await _loadSharing();
  }

  Future<void> _loadSharing({bool clearValue = false}) async {
    final owner = _sharingOwner;
    if (!mounted || owner == null || !_canManageSharing || _loadingSharing) {
      return;
    }
    setState(() {
      _loadingSharing = true;
      _sharingLoadFailed = false;
      if (clearValue) _shared = null;
    });

    try {
      final shared = await _diaryRepository.getDiaryFeedbackSharing(
        diaryId: widget.result.diaryId,
        userId: owner,
      );
      if (!mounted || !_canManageSharing) return;
      setState(() => _shared = shared);
    } catch (_) {
      if (!mounted || !_canManageSharing) return;
      setState(() => _sharingLoadFailed = true);
    } finally {
      if (mounted) setState(() => _loadingSharing = false);
    }
  }

  Future<void> _setSharing(bool requested) async {
    final owner = _sharingOwner;
    if (owner == null ||
        !_canManageSharing ||
        _shared == null ||
        _loadingSharing ||
        _savingSharing ||
        requested == _shared) {
      return;
    }

    setState(() => _savingSharing = true);
    try {
      final shared = await _diaryRepository.setDiaryFeedbackSharing(
        diaryId: widget.result.diaryId,
        userId: owner,
        shared: requested,
      );
      if (!mounted || !_canManageSharing) return;
      setState(() => _shared = shared);
    } catch (_) {
      if (!mounted || !_canManageSharing) return;
      // Reconcile with the server if the update committed before the connection failed.
      await _loadSharing(clearValue: true);
      if (!mounted || !_canManageSharing || _shared == requested) return;
      if (ModalRoute.of(context)?.isCurrent == false) return;
      await CommonDialogue.showOneChoiceDialogue(
        context: context,
        content: context.l10n.diary_feedback_share_update_failed,
        onElevatedButtonPressed: () {},
      );
    } finally {
      if (mounted) setState(() => _savingSharing = false);
    }
  }

  Widget _buildSharingToggle() {
    final l10n = context.l10n;
    final shared = _shared;
    if (shared != null) {
      return _buildFeedbackToggle(
        l10n.diary_write_share,
        shared,
        _loadingSharing || _savingSharing ? null : _setSharing,
      );
    }
    return _buildFeedbackControl(
      l10n.diary_write_share,
      _sharingLoadFailed
          ? TextButton(onPressed: _loadSharing, child: Text(l10n.action_retry))
          : const SizedBox(
              height: kMinInteractiveDimension,
              child: Center(
                child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
    );
  }

  Widget _buildFeedbackControl(String label, Widget control) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label,
                textAlign: TextAlign.center, style: context.h7_600Style),
            control,
          ],
        ),
      );

  Widget _buildFeedbackToggle(
    String label,
    bool value,
    ValueChanged<bool>? onChanged,
  ) =>
      MergeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: onChanged == null ? null : () => onChanged(!value),
          child: _buildFeedbackControl(
            label,
            Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: context.palette.primary,
            ),
          ),
        ),
      );

  @override
  bool get centerAppBarTitle => false;

  @override
  String get appBarTitle {
    final localDate = widget.result.date.toLocal();

    return context.l10n.diary_write_appbar_date(
      localDate.month,
      localDate.day,
      WeekdayUtils.getFullWeekdayNameSync(localDate.weekday, context.l10n),
    );
  }

  @override
  Widget buildPage(BuildContext context, DiaryFeedbackState state) {
    if (widget.readOnly) {
      return CommonTabWidget(tabs: [
        TabItem(title: context.l10n.feedback, content: _buildGrammarTab(state)),
        TabItem(
            title: context.l10n.diary_feedback_tab_recommendation,
            content: _buildRecommendationTab(state)),
      ], tabController: _tabController);
    }
    return PopScope(
      canPop: _canPop,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        await _handleBackPressed();
      },
      child: Stack(
        children: [
          CommonTabWidget(
            tabs: [
              TabItem(
                  title: context.l10n.feedback,
                  content: _buildGrammarTab(state)),
              TabItem(
                  title: context.l10n.diary_feedback_tab_recommendation,
                  content: _buildRecommendationTab(state)),
            ],
            tabController: _tabController,
          ),
          Positioned(
            bottom: 24,
            left: 16,
            right: 16,
            child: CommonElevatedButton(
              text: context.l10n.diary_feedback_go_home,
              backgroundColor: Palette.black,
              enabledTextColor: Palette.white,
              onPressed: _goHome,
            ),
          ),
        ],
      ),
    );
  }

  @override
  void handleBlocStateListener(BuildContext context, DiaryFeedbackState state) {
    super.handleBlocStateListener(context, state);

    // 1. 프리미엄 단어 제한 팝업 (빌드/시맨틱 단계와 겹치면 parentDataDirty가 날 수 있어 프레임 이후 표시)
    if (state.isPremiumLimitReached) {
      bloc.add(const DiaryFeedbackEvent.premiumPopupShown());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        PremiumDialogHelper.showPremiumGuide(
          context,
          message: context.l10n.diary_feedback_free_limit_50,
        );
      });
    }

    // 일기 삭제가 완료되었을 때의 라우팅 처리
    if (state.isDeleted) {
      if (widget.fromHome) {
        context.go('/home');
      } else {
        context.pop(true); // true를 넘겨 홈 화면이 새로고침 되도록 유도할 수 있습니다.
      }
    }
  }

  @override
  List<Widget>? get rightAppBarActions => widget.readOnly
      ? null
      : [
          IconButton(
            icon: const Icon(Icons.edit, color: Colors.white),
            onPressed: () => _onEditPressed(context),
          ),
          IconButton(
            icon: const Icon(Icons.delete, color: Colors.white),
            onPressed: () => _onDeletePressed(context),
          ),
        ];

  Widget _buildGrammarTab(DiaryFeedbackState state) {
    final l10n = context.l10n;
    final spellings = widget.result.spellingFeedback;
    final originalDisplayText = _resolveDisplayText(
      widget.result.originalText,
      widget.result.contentFurigana,
      widget.result.correctedContentFurigana,
    );
    final correctedDisplayText = _resolveDisplayText(
      widget.result.correctedText,
      widget.result.correctedContentFurigana,
      widget.result.contentFurigana,
    );
    final generatedOffline = widget.result.generatedOffline;
    final canManageSharing = _canManageSharing;
    final controls = [
      if (!widget.result.feedbackSkipped)
        _buildFeedbackToggle(l10n.diary_feedback_furigana, _showFurigana,
            (value) => safeSetState(() => _showFurigana = value)),
      if (_hasCorrection || generatedOffline)
        _buildFeedbackToggle(
          l10n.diary_feedback_corrected,
          _showCorrected,
          _hasCorrection
              ? (value) => safeSetState(() => _showCorrected = value)
              : null,
        ),
      if (canManageSharing) _buildSharingToggle(),
    ];

    // 💡 변경: SingleChildScrollView 대신 CustomScrollView를 사용합니다.
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_isFailed)
                  Container(
                    padding: const EdgeInsets.all(16),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: context.palette.error.withExactOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: context.palette.error),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.error_outline, color: context.palette.error),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            context.l10n.diary_feedback_analysis_failed,
                            style: context.h7_600Style
                                .copyWith(color: context.palette.error),
                          ),
                        ),
                      ],
                    ),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 12,
                  children: [
                    for (final control in controls) Flexible(child: control),
                  ],
                ),
                if (canManageSharing && _shared == null && _sharingLoadFailed)
                  Text(
                    l10n.diary_write_share_load_failed,
                    style: context.h7_400Style
                        .copyWith(color: context.palette.onSurfaceVariant),
                  ),
                const SizedBox(height: 10),
                if (generatedOffline) ...[
                  Align(
                    alignment: Alignment.center,
                    child: Text(
                      l10n.diary_feedback_offline_generated,
                      style: context.h8_400Style
                          .copyWith(color: context.palette.onSurfaceVariant),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                      color: Palette.white,
                      borderRadius: BorderRadius.circular(14)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _showCorrected
                          ? RubyTextWithHighlights(
                              originalText: widget.result.originalText,
                              text: correctedDisplayText,
                              baseStyle: context.h6_400Style,
                              highlightColor: context.palette.error,
                              isFuriganaVisible: _showFurigana,
                            )
                          : RubyText(
                              text: originalDisplayText,
                              baseStyle: context.h6_400Style,
                              isFuriganaVisible: _showFurigana),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                    _isFailed
                        ? context.l10n.diary_feedback_grammar_title
                        : context.l10n
                            .diary_feedback_grammar_count(spellings.length),
                    style: context.h6_600Style),
                const SizedBox(height: 12),
                if (spellings.isNotEmpty)
                  ...spellings.map((spelling) => Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                            color: Palette.white,
                            borderRadius: BorderRadius.circular(14)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            RubyText(
                              text: spelling.original,
                              baseStyle: context.h5_400Style,
                              isFuriganaVisible: _showFurigana,
                            ),
                            if (spelling.original != spelling.corrected) ...[
                              const SizedBox(height: 6),
                              RubyTextWithHighlights(
                                originalText: spelling.original,
                                text: spelling.corrected,
                                baseStyle: context.h5_400Style,
                                highlightColor: context.palette.error,
                                isFuriganaVisible: _showFurigana,
                              ),
                            ],
                            const Divider(height: 22),
                            RubyText(
                              text: spelling.reason,
                              baseStyle: context.h6_400Style,
                              isFuriganaVisible: _showFurigana,
                            ),
                          ],
                        ),
                      ))
                else
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                        color: Palette.white,
                        borderRadius: BorderRadius.circular(14)),
                    child: Text(
                      _isFailed
                          ? context.l10n.diary_feedback_no_feedback
                          : widget.result.feedbackSkipped
                              ? context.l10n.diary_feedback_skipped
                              : context.l10n.diary_feedback_no_error_found,
                      style: context.h6_400Style,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRecommendationTab(DiaryFeedbackState state) {
    final languageCode = Localizations.localeOf(context).languageCode;
    final recommendations = widget.result.recommendations;

    // 💡 변경: Column과 Expanded를 제거하고 순수 ListView만 반환합니다.
    return ListView(
      controller: _recommendationScrollController,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      children: [
        ...recommendations.asMap().entries.map((entry) {
          final index = entry.key;
          final item = entry.value;
          final examples = diaryExamples(item.examples, languageCode);
          final first = examples.firstOrNull;
          final exampleJp =
              first == null ? item.exampleJp : (first['jp'] ?? '').toString();
          final translated = first == null
              ? diaryTranslation(
                  {'ko': item.exampleTranslated, 'en': item.exampleEn},
                  languageCode)
              : diaryTranslation(first, languageCode);
          final exampleKey = (item.type, item.word, item.reading);
          final examplesExpanded = _expandedExamples.contains(exampleKey);
          final isBookmarked = state.bookmarkedIndices.contains(index);
          return Container(
            key: ValueKey('diary_feedback_rec_${widget.result.diaryId}_$index'),
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: Palette.white, borderRadius: BorderRadius.circular(14)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CommonChip(
                        label: item.type == 'grammar'
                            ? context.l10n.diary_feedback_chip_grammar
                            : context.l10n.diary_feedback_chip_vocabulary,
                        labelColor: context.palette.onPrimary,
                        backgroundColor: context.palette.primary),
                    const SizedBox(width: 6),
                    CommonChip(label: item.level.nameString),
                    const Spacer(),
                    IconButton(
                      icon: Icon(
                          isBookmarked ? Icons.bookmark : Icons.bookmark_border,
                          color: isBookmarked
                              ? context.palette.primary
                              : Palette.gray50),
                      onPressed: () => bloc.add(
                          DiaryFeedbackEvent.bookmarkToggled(
                              index: index,
                              item: item,
                              diaryId: widget.result.diaryId,
                              shared: widget.readOnly)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                RubyText(
                    text: (item.ruby != null && item.ruby!.isNotEmpty)
                        ? item.ruby!
                        : item.word,
                    baseStyle: context.h4_700Style.copyWith(height: 1.2)),
                if (item.meaningTranslated.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  RubyText(
                      text: item.meaningTranslated,
                      baseStyle: context.h6_600Style),
                ],
                const SizedBox(height: 8),
                if (item.type == 'grammar' && item.connection.isNotEmpty) ...[
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                        color: Palette.gray10, borderRadius: Dimens.tagRadius),
                    child: Text(
                        context.l10n
                            .diary_feedback_connection_format(item.connection),
                        style: context.h7_600Style),
                  ),
                  const SizedBox(height: 8),
                ],
                if (exampleJp.isNotEmpty || examples.length > 1)
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                        child: RubyText(
                            text: exampleJp,
                            baseStyle: context.h6_400Style
                                .copyWith(color: Palette.gray70))),
                    if (examples.length > 1)
                      IconButton(
                        tooltip: context.l10n.study_card_other_examples_title,
                        isSelected: examplesExpanded,
                        icon: const Icon(Icons.keyboard_arrow_down_rounded),
                        selectedIcon:
                            const Icon(Icons.keyboard_arrow_up_rounded),
                        color: context.palette.primary,
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        onPressed: () => setState(() {
                          if (examplesExpanded) {
                            _expandedExamples.remove(exampleKey);
                          } else {
                            _expandedExamples.add(exampleKey);
                          }
                        }),
                      ),
                  ]),
                if (languageCode != 'ja' && translated.isNotEmpty)
                  Text(translated,
                      style:
                          context.h7_400Style.copyWith(color: Palette.gray60)),
                if (examplesExpanded) ...[
                  for (final ex in examples.skip(1))
                    Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              RubyText(
                                  text: (ex['jp'] ?? '').toString(),
                                  baseStyle: context.h6_400Style),
                              if (languageCode != 'ja' &&
                                  diaryTranslation(ex, languageCode).isNotEmpty)
                                Text(diaryTranslation(ex, languageCode))
                            ])),
                ],
              ],
            ),
          );
        }),
        if (!commonState.isLoading &&
            !commonState.isError &&
            recommendations.isEmpty)
          EmptyStateWidget(
            shrinkWrap: true,
            icon: Icons.lightbulb_outline,
            text: switch (widget.result) {
              DiaryFeedbackResult(feedbackSkipped: true) =>
                context.l10n.diary_feedback_skipped,
              DiaryFeedbackResult(analysisFailed: true) =>
                context.l10n.diary_feedback_no_recommendation_failed,
              DiaryFeedbackResult(recommendationsUnavailable: true) =>
                context.l10n.diary_feedback_recommendations_unavailable,
              DiaryFeedbackResult(generatedOffline: true) =>
                context.l10n.diary_feedback_no_recommendation_offline,
              _ => context.l10n.diary_feedback_no_recommendation,
            },
            topPadding: 160,
          ),
      ],
    );
  }

  Future<void> _onEditPressed(BuildContext context) async {
    final originalText = widget.result.originalText;
    final correctedText = widget.result.correctedText;
    final hasCorrected = !_isFailed &&
        correctedText.isNotEmpty &&
        correctedText != originalText &&
        widget.result.spellingFeedback.isNotEmpty;

    String selectedContent;
    if (hasCorrected) {
      final choice = await CommonDialogue.showTwoChoiceDialogue<String>(
        context: context,
        title: context.l10n.diary_feedback_edit_choice_title,
        content: context.l10n.diary_feedback_edit_choice_content,
        outlineButtonText: context.l10n.diary_feedback_edit_choice_original,
        elevatedButtonText: context.l10n.diary_feedback_edit_choice_corrected,
        outlineResult: 'original',
        elevatedResult: 'corrected',
        onOutlinedButtonPressed: () {},
        onElevatedButtonPressed: () {},
      );
      if (choice == null || !context.mounted) return;
      selectedContent = choice == 'original' ? originalText : correctedText;
    } else {
      selectedContent = originalText;
    }

    final result = await DiaryWriteRoute(
      dateMillis: widget.result.date.millisecondsSinceEpoch,
      topic: '',
      topicKo: '',
      initialContent: selectedContent,
      diaryId: widget.result.diaryId,
    ).push<bool>(context);

    if (result == true && mounted) _popWithResult(true);
  }

  Future<void> _onDeletePressed(BuildContext context) async {
    final confirmed = await CommonDialogue.showTwoChoiceConfirmDialogue(
      context: context,
      title: context.l10n.diary_feedback_delete_title,
      content: context.l10n.diary_feedback_delete_content,
      outlineButtonText: context.l10n.action_cancel,
      elevatedButtonText: context.l10n.action_delete,
    );
    if (confirmed != true || !mounted) return;
    bloc.add(DiaryFeedbackEvent.deleteRequested(
        diaryId: widget.result.diaryId, date: widget.result.date));
  }

  Future<bool> _handleBackPressed() async {
    if (widget.fromHome || bloc.state.hasBookmarkChanged) {
      _goHome();
      return false;
    }
    if (context.canPop()) {
      _popWithResult(false);
    } else {
      _goHome();
    }
    return false;
  }

  String _resolveDisplayText(String plain, String preferred, String alternate) {
    final rubyPattern = RegExp(r'\[([^\]]+)\]\(([^)]+)\)');
    final whitespace = RegExp(r'[\s\u3000]+');
    String normalize(String text) => text.replaceAll(whitespace, ' ').trim();
    final normalizedPlain = normalize(plain);
    for (final candidate in [preferred, alternate]) {
      if (rubyPattern.hasMatch(candidate) &&
          normalize(candidate.replaceAllMapped(
                  rubyPattern, (match) => match.group(1)!)) ==
              normalizedPlain) {
        return candidate.trim();
      }
    }
    return plain;
  }

  void _popWithResult(bool result) {
    if (!mounted || _hasPopped) return;
    _hasPopped = true;
    _canPop = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.pop(result);
    });
  }

  void _goHome() {
    if (!mounted || _hasPopped) return;
    _hasPopped = true;
    context.go('/home');
  }
}
