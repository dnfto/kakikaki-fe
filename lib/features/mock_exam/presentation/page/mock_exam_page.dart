import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kakikaki/app/service/analytics_service.dart';
import 'package:flutter/rendering.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/constants/palette.dart';
import 'package:kakikaki/app/widget/dialogue/premium_dialog_hleper.dart';
import 'package:kakikaki/app/widget/widget.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/mock_exam/data/mock_exam_access.dart';
import 'package:kakikaki/features/mock_exam/data/mock_exam_history_store.dart';
import 'package:kakikaki/features/mock_exam/data/mock_exam_pack.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_failure.dart';
import 'package:kakikaki/features/dictionary/presentation/dictionary_failure_message.dart';
import 'package:kakikaki/features/mock_exam/domain/mock_exam.dart';
import 'package:kakikaki/features/mock_exam/presentation/page/mock_exam_history_page.dart';
import 'package:kakikaki/features/mock_exam/presentation/mock_exam_round_label.dart';

String _historyOwner() {
  if (getIt.isRegistered<GlobalBloc>()) {
    final state = getIt<GlobalBloc>().state;
    final userId = state.user?.id;
    if (state.isLoggedIn && userId != null && userId.isNotEmpty) {
      return 'member.$userId';
    }
  }
  return 'guest';
}

void _openHistory(BuildContext context, String owner) {
  Navigator.of(context).push<void>(MaterialPageRoute(
    settings: const RouteSettings(name: 'MockExamHistoryPage'),
    builder: (_) => MockExamHistoryPage(
      owner: owner,
      store: MockExamHistoryStore.instance,
    ),
  ));
}

Widget _historyButton(BuildContext context, VoidCallback onPressed) =>
    CommonFloatingActionButton(
      icon: Icons.insights_outlined,
      tooltip: context.l10n.mock_exam_history_title,
      onPressed: onPressed,
    );

String _examCategoryLabel(BuildContext context, JLPTLevel level) =>
    level == JLPTLevel.etc
        ? context.l10n.mock_exam_csat_japanese
        : level.nameString;

String _examPackFailureMessage(
        BuildContext context, DictionaryFailure failure) =>
    switch (failure) {
      DictionaryFailure.invalidPack => context.l10n.mock_exam_pack_invalid,
      DictionaryFailure.packNotPublished =>
        context.l10n.mock_exam_pack_unpublished,
      _ => dictionaryFailureMessage(context, failure),
    };

class MockExamPage extends StatefulWidget {
  const MockExamPage({
    super.key,
    this.checkPaidAccess = hasFullMockExamAccess,
    this.pack,
  });

  final Future<bool> Function() checkPaidAccess;
  final MockExamPack? pack;
  @override
  State<MockExamPage> createState() => _MockExamPageState();
}

class _MockExamPageState extends State<MockExamPage> {
  static const _categoryExpansionDuration = Duration(milliseconds: 200);
  static const _historyButtonClearance = 80.0;
  final _categoryScrollController = ScrollController();
  final _categoryKeys = {
    for (final level in JLPTLevel.values) level: GlobalKey(),
  };
  Timer? _revealTimer;
  int _revealGeneration = 0;
  final _expandedCategories = <JLPTLevel>{};

  late final _pack = widget.pack ?? MockExamPack();
  List<MockExam> _downloaded = const [];
  static const _categories = [
    JLPTLevel.n5,
    JLPTLevel.n4,
    JLPTLevel.n3,
    JLPTLevel.n2,
    JLPTLevel.n1,
    JLPTLevel.etc,
  ];
  bool _loadingPacks = true;
  bool _downloadingAll = false;
  final _downloading = <JLPTLevel>{};
  final _failures = <JLPTLevel, DictionaryFailure>{};
  DictionaryFailure? _loadFailure;
  bool get _downloadInProgress => _downloadingAll || _downloading.isNotEmpty;

  List<MockExam> _examsFor(JLPTLevel level) => _downloaded
      .where((exam) => exam.level == level && exam.isFullPractice)
      .toList()
    ..sort((a, b) => a.round.compareTo(b.round));

  bool _isInstalled(JLPTLevel level) => _examsFor(level).length >= 4;
  Set<(JLPTLevel, int)>? _attemptedRounds;
  String? _loadedHistoryOwner;
  bool _historyLoadFailed = false;

  Future<void> _refreshHistory() async {
    final owner = _historyOwner();
    try {
      final attempts = await MockExamHistoryStore.instance.load(owner);
      if (!mounted || owner != _historyOwner()) return;
      setState(() {
        _loadedHistoryOwner = owner;
        _attemptedRounds = {
          for (final attempt in attempts) (attempt.level, attempt.round)
        };
        _historyLoadFailed = false;
      });
    } catch (_) {
      if (!mounted || owner != _historyOwner()) return;
      setState(() {
        _loadedHistoryOwner = owner;
        _attemptedRounds = null;
        _historyLoadFailed = true;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _refreshHistory();
    unawaited(_loadPacks());
  }

  Future<void> _loadPacks() async {
    try {
      final exams = await _pack.load();
      if (!mounted) return;
      setState(() {
        _downloaded = exams;
        _loadFailure = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadFailure = DictionaryFailure.fromRequest(error,
          fallback: DictionaryFailure.invalidPack));
    } finally {
      if (mounted) setState(() => _loadingPacks = false);
    }
  }

  @override
  void dispose() {
    _revealTimer?.cancel();
    _categoryScrollController.dispose();
    super.dispose();
  }

  void _onCategoryExpansionChanged(JLPTLevel level, bool expanded) {
    _revealTimer?.cancel();
    final generation = ++_revealGeneration;
    if (!expanded) {
      _expandedCategories.remove(level);
      return;
    }
    _expandedCategories.add(level);

    // The inner ListView consumes drag gestures even when part of it is
    // below the outer viewport. Reveal the whole capped list before the user
    // starts scrolling inside it. Wait for the outer extent to settle.
    // Start the delay after the first expansion frame, not at the tap:
    // ticker time begins on that frame, which can be delayed by the UI.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _revealGeneration) return;
      _revealTimer = Timer(_categoryExpansionDuration, () {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              generation != _revealGeneration ||
              !_categoryScrollController.hasClients) {
            return;
          }
          final target =
              _categoryKeys[level]?.currentContext?.findRenderObject();
          final position = _categoryScrollController.position;
          if (target == null ||
              !target.attached ||
              !position.hasContentDimensions) {
            return;
          }
          final viewport = RenderAbstractViewport.maybeOf(target);
          if (viewport == null) return;
          final offset = (viewport.getOffsetToReveal(target, 1.0).offset +
                  _historyButtonClearance)
              .clamp(position.minScrollExtent, position.maxScrollExtent)
              .toDouble();
          if (offset <= position.pixels) return;
          unawaited(_categoryScrollController.animateTo(
            offset,
            duration: _categoryExpansionDuration,
            curve: Curves.easeOut,
          ));
        });
        WidgetsBinding.instance.ensureVisualUpdate();
      });
    });
  }

  Future<void> _download(JLPTLevel level) async {
    if (_loadingPacks || _downloadInProgress || _isInstalled(level)) return;
    await _installCategory(level);
    if (mounted && _isInstalled(level)) await _refreshPaidAccess();
  }

  Future<void> _installCategory(JLPTLevel level) async {
    setState(() {
      _downloading.add(level);
      _failures.remove(level);
      _loadFailure = null;
    });
    try {
      final exams = await _pack.install(level: level);
      if (!mounted) return;
      setState(() {
        _downloaded = [
          ..._downloaded.where((exam) => exam.level != level),
          ...exams.where((exam) => exam.level == level),
        ];
      });
    } catch (error) {
      if (mounted) {
        setState(() => _failures[level] = DictionaryFailure.fromRequest(error,
            fallback: DictionaryFailure.downloadFailed));
      }
    } finally {
      if (mounted) {
        setState(() => _downloading.remove(level));
        if (_expandedCategories.contains(level) && _isInstalled(level)) {
          _onCategoryExpansionChanged(level, true);
        }
      }
    }
  }

  Future<void> _downloadAll() async {
    if (_loadingPacks || _downloadInProgress) return;
    final missing = _categories.where((level) => !_isInstalled(level)).toList();
    if (missing.isEmpty) return;
    setState(() => _downloadingAll = true);
    try {
      // Download only missing categories, retaining all independently
      // installed packs even if a later download fails.
      for (final level in missing) {
        if (!mounted) return;
        await _installCategory(level);
      }
      if (mounted && missing.any(_isInstalled)) await _refreshPaidAccess();
    } finally {
      if (mounted) setState(() => _downloadingAll = false);
    }
  }

  Future<void> _refreshPaidAccess() async {
    // Refresh the bounded offline entitlement while connected. Failed access
    // checks must not prevent an otherwise valid free preview.
    try {
      await widget.checkPaidAccess();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final missing = _categories.where((level) => !_isInstalled(level)).toList();
    final total = _downloaded.where((exam) => exam.isFullPractice).length;
    final attempted =
        _loadedHistoryOwner == _historyOwner() ? _attemptedRounds : null;
    return CommonScaffold(
      appBar: DefaultCommonAppbar(title: l10n.mock_exam_title),
      floatingActionButton: _historyButton(
        context,
        () => _openHistory(context, _historyOwner()),
      ),
      backgroundColor: Palette.gray10,
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          controller: _categoryScrollController,
          padding:
              const EdgeInsets.fromLTRB(16, 16, 16, _historyButtonClearance),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.mock_exam_intro, style: context.h6_400Style),
              const SizedBox(height: 6),
              Text(l10n.mock_exam_content_note,
                  style: context.h7_400Style.copyWith(color: Palette.gray60)),
              const SizedBox(height: 12),
              if (_loadingPacks)
                const Center(child: CircularProgressIndicator())
              else ...[
                if (missing.isNotEmpty)
                  CommonElevatedButton(
                    key: const ValueKey('mock-exam-download-all'),
                    text: l10n.mock_exam_download,
                    isLoading: _downloadingAll,
                    onPressed: _downloadInProgress ? null : _downloadAll,
                  ),
                if (total > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(l10n.mock_exam_downloaded(total),
                        style: context.h7_400Style),
                  ),
                if (_loadFailure case final failure?)
                  Text(_examPackFailureMessage(context, failure)),
              ],
              if (_historyLoadFailed)
                TextButton(
                  onPressed: _refreshHistory,
                  child: Text(l10n.mock_exam_history_load_failed),
                ),
              const SizedBox(height: 16),
              if (!_loadingPacks)
                for (final level in _categories)
                  _buildCategory(context, level, attempted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCategory(
    BuildContext context,
    JLPTLevel level,
    Set<(JLPTLevel, int)>? attempted,
  ) {
    final l10n = context.l10n;
    final exams = _examsFor(level);
    final installed = _isInstalled(level);
    final loading = _downloading.contains(level);
    final category = _examCategoryLabel(context, level);
    return Padding(
      key: _categoryKeys[level],
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          key: PageStorageKey(level),
          expansionAnimationStyle: const AnimationStyle(
            duration: _categoryExpansionDuration,
          ),
          onExpansionChanged: (expanded) =>
              _onCategoryExpansionChanged(level, expanded),
          shape: const Border(),
          collapsedShape: const Border(),
          textColor: context.palette.primary,
          iconColor: context.palette.primary,
          title: Text(category, style: context.h5_700Style),
          subtitle: Text(
            installed
                ? l10n.mock_exam_pack_installed
                : l10n.mock_exam_pack_missing,
            style: context.h8_400Style.copyWith(
                color: installed ? context.palette.primary : Palette.gray60),
          ),
          // A download action belongs to each category, rather than forcing
          // readers to download all six categories. Installed packs contain
          // only the round list; no redundant re-download button.
          children: [
            if (installed)
              _ExamRoundList(
                exams: exams,
                attempted: attempted,
                onSelected: (exam) => _openExam(context, exam),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CommonElevatedButton(
                      key: ValueKey(('mock-exam-download', level)),
                      text: l10n.mock_exam_download_category(category),
                      isLoading: loading,
                      onPressed:
                          _downloadInProgress ? null : () => _download(level),
                    ),
                    if (_failures[level] case final failure?)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(_examPackFailureMessage(context, failure),
                            textAlign: TextAlign.center),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openExam(BuildContext context, MockExam exam) async {
    final owner = _historyOwner();
    unawaited(AnalyticsService.event(
        'mock_exam_started', {'level': exam.level.nameString}));
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'MockExamAttemptPage'),
        builder: (_) => _MockExamAttemptPage(
          exam: exam,
          checkPaidAccess: widget.checkPaidAccess,
          historyOwner: owner,
        ),
      ),
    );
    if (mounted) await _refreshHistory();
  }
}

class _ExamRoundList extends StatefulWidget {
  const _ExamRoundList({
    required this.exams,
    required this.attempted,
    required this.onSelected,
  });

  final List<MockExam> exams;
  final Set<(JLPTLevel, int)>? attempted;
  final ValueChanged<MockExam> onSelected;

  @override
  State<_ExamRoundList> createState() => _ExamRoundListState();
}

class _ExamRoundListState extends State<_ExamRoundList> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final rowHeight =
        72.0 * math.max(1.0, MediaQuery.textScalerOf(context).scale(14) / 14);
    final maxHeight = math.min(320.0, MediaQuery.sizeOf(context).height * 0.4);
    final height = math.min(widget.exams.length * rowHeight, maxHeight);
    return SizedBox(
      height: height,
      child: Scrollbar(
        controller: _controller,
        thumbVisibility: widget.exams.length * rowHeight > height,
        child: ListView.builder(
          key: PageStorageKey(('mock-exam-rounds', widget.exams.first.level)),
          controller: _controller,
          primary: false,
          padding: EdgeInsets.zero,
          itemExtent: rowHeight,
          itemCount: widget.exams.length,
          itemBuilder: (context, index) {
            final exam = widget.exams[index];
            final attempted =
                widget.attempted?.contains((exam.level, exam.round));
            return ListTile(
              contentPadding:
                  const EdgeInsetsDirectional.fromSTEB(24, 0, 20, 0),
              title: Text(mockExamRoundLabel(context, exam.round),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle:
                  Text(l10n.mock_exam_question_count(exam.questions.length)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (attempted != null)
                    Text(
                      attempted
                          ? l10n.mock_exam_round_attempted
                          : l10n.mock_exam_round_unattempted,
                      style: context.h8_600Style.copyWith(
                        color: attempted
                            ? context.palette.primary
                            : Palette.gray60,
                      ),
                    ),
                  const SizedBox(width: 8),
                  const Icon(Icons.chevron_right),
                ],
              ),
              onTap: () => widget.onSelected(exam),
            );
          },
        ),
      ),
    );
  }
}

class _MockExamAttemptPage extends StatefulWidget {
  const _MockExamAttemptPage({
    required this.exam,
    required this.checkPaidAccess,
    required this.historyOwner,
  });

  final MockExam exam;
  final Future<bool> Function() checkPaidAccess;
  final String historyOwner;

  @override
  State<_MockExamAttemptPage> createState() => _MockExamAttemptPageState();
}

class _MockExamAttemptPageState extends State<_MockExamAttemptPage> {
  static const _freeQuestionLimit = 5;

  final Map<int, int> _answers = {};
  var _questionIndex = 0;
  var _submitted = false;
  var _hasPaidAccess = false;
  var _isCheckingAccess = false;

  List<MockExamQuestion> get _questions => widget.exam.questions;
  int get _score => _answers.entries
      .where((entry) => _questions[entry.key].correctOption == entry.value)
      .length;
  bool get _isQuestionLocked =>
      !_submitted && _questionIndex >= _freeQuestionLimit && !_hasPaidAccess;

  void _retry() => setState(() {
        _answers.clear();
        _questionIndex = 0;
        _submitted = false;
        _hasPaidAccess = false;
      });

  Future<void> _advance() async {
    if (_submitted ||
        _isCheckingAccess ||
        _isQuestionLocked ||
        !_answers.containsKey(_questionIndex)) {
      return;
    }
    if (_questionIndex == _questions.length - 1) {
      await _submit();
      return;
    }

    if (_hasPaidAccess || _questionIndex + 1 < _freeQuestionLimit) {
      setState(() => _questionIndex++);
      return;
    }

    setState(() => _isCheckingAccess = true);
    var hasAccess = false;
    try {
      hasAccess = await widget.checkPaidAccess();
    } on Exception {
      // Keep the preview limit when access cannot be confirmed.
    }
    if (!mounted) return;
    setState(() {
      _isCheckingAccess = false;
      _hasPaidAccess = hasAccess;
      _questionIndex++;
    });
    if (hasAccess) return;

    final wentToPayment = await PremiumDialogHelper.showPaymentGuide(
      context,
      message: context.l10n.mock_exam_paid_access_message,
      dismissLabel: context.l10n.mock_exam_view_results,
    );
    if (!mounted) return;

    final hasPaidAccess = wentToPayment && await widget.checkPaidAccess();
    if (!mounted) return;
    if (hasPaidAccess) {
      setState(() => _hasPaidAccess = true);
    } else {
      await _submit();
    }
  }

  Future<void> _submit() async {
    if (_submitted || _answers.isEmpty) return;
    final attempt = MockExamAttempt(
      level: widget.exam.level,
      round: widget.exam.round,
      completedAt: DateTime.now(),
      correct: _score,
      answered: _answers.length,
      total: _questions.length,
    );
    setState(() => _submitted = true);
    unawaited(AnalyticsService.event('mock_exam_completed', {
      'level': widget.exam.level.nameString,
      'preview': attempt.isPreview ? 1 : 0
    }));
    try {
      await MockExamHistoryStore.instance.save(widget.historyOwner, attempt);
    } on Exception {
      _showSaveFailure();
    } on StateError {
      _showSaveFailure();
    }
  }

  void _showSaveFailure() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.l10n.mock_exam_history_save_failed)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final exam = widget.exam;
    final category = _examCategoryLabel(context, exam.level);
    return UnsavedChangesScope(
      hasUnsavedChanges: !_submitted && _answers.isNotEmpty,
      isSaving: _isQuestionLocked || _isCheckingAccess,
      child: CommonScaffold(
        appBar: DefaultCommonAppbar(
          title: exam.isRevised
              ? '${exam.level == JLPTLevel.etc ? category : l10n.mock_exam_level(category)} · ${mockExamRoundLabel(context, exam.round)}'
              : l10n.mock_exam_attempt_title(
                  exam.level == JLPTLevel.etc
                      ? category
                      : l10n.mock_exam_level(category),
                  exam.round),
        ),
        backgroundColor: Palette.gray10,
        floatingActionButton: _submitted
            ? _historyButton(
                context, () => _openHistory(context, widget.historyOwner))
            : null,
        bottomNavigationBar: _submitted
            ? SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ExamActions(
                      primaryLabel: l10n.action_retry,
                      onPrimary: _retry,
                      secondaryLabel: l10n.mock_exam_choose_another,
                      onSecondary: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ),
              )
            : null,
        body: SafeArea(
          top: false,
          bottom: !_submitted,
          child: _submitted ? _buildResults(context) : _buildQuestion(context),
        ),
      ),
    );
  }

  Widget _buildQuestion(BuildContext context) {
    final l10n = context.l10n;
    final question = _questions[_questionIndex];
    final selected = _answers[_questionIndex];
    final isLast = _questionIndex == _questions.length - 1;
    final isLocked = _isQuestionLocked;
    final content = Column(
      children: [
        Expanded(
          child: ListView(
            key: ValueKey(_questionIndex),
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: _QuestionText(question: question),
                ),
              ),
              const SizedBox(height: 12),
              RadioGroup<int>(
                groupValue: selected,
                onChanged: (option) {
                  if (option != null &&
                      !_isQuestionLocked &&
                      !_isCheckingAccess) {
                    setState(() => _answers[_questionIndex] = option);
                  }
                },
                child: Column(
                  children: [
                    for (final (index, option) in question.options.indexed)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: RadioListTile<int>(
                          value: index,
                          selected: selected == index,
                          title: Text(
                            option,
                            style: selected == index
                                ? TextStyle(
                                    color: context.palette.primary,
                                    fontWeight: FontWeight.bold,
                                  )
                                : null,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        _ExamActions(
          primaryLabel: isLast ? l10n.mock_exam_submit : l10n.mock_exam_next,
          onPrimary: selected == null || isLocked || _isCheckingAccess
              ? null
              : _advance,
          isLoading: _isCheckingAccess,
          secondaryLabel: _questionIndex == 0 ? null : l10n.mock_exam_previous,
          onSecondary:
              _isCheckingAccess ? null : () => setState(() => _questionIndex--),
        ),
      ],
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: LinearProgressIndicator(
                  value: (_questionIndex + 1) / _questions.length,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(6),
                  stopIndicatorRadius: 0,
                  trackGap: 0,
                  color: context.palette.primary,
                  backgroundColor: context.palette.surfaceContainerHighest,
                ),
              ),
              Text(
                l10n.mock_exam_question_number(
                    _questionIndex + 1, _questions.length),
                style: context.h7_600Style,
              ),
            ],
          ),
        ),
        Expanded(
          child: isLocked
              ? ExcludeSemantics(
                  child: ExcludeFocus(
                    child: IgnorePointer(
                      child: ImageFiltered(
                        imageFilter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                        child: content,
                      ),
                    ),
                  ),
                )
              : content,
        ),
      ],
    );
  }

  Widget _buildResults(BuildContext context) {
    final l10n = context.l10n;
    return ListView(
      key: const ValueKey('results'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
      children: [
        Text(l10n.mock_exam_score(_score, _answers.length),
            style: context.h3_700Style),
        const SizedBox(height: 12),
        for (final (index, question) in _questions.indexed)
          if (_answers[index] case final selected?)
            _QuestionResult(
              index: index,
              question: question,
              selected: selected,
            ),
      ],
    );
  }
}

String _questionSkillLabel(BuildContext context, MockExamSkill skill) =>
    switch (skill) {
      MockExamSkill.vocabulary => context.l10n.mock_exam_vocabulary,
      MockExamSkill.grammar => context.l10n.mock_exam_grammar,
      MockExamSkill.reading => context.l10n.mock_exam_reading,
    };

class _QuestionText extends StatelessWidget {
  const _QuestionText({required this.question, this.reviewTitle});

  final MockExamQuestion question;
  final String? reviewTitle;

  @override
  Widget build(BuildContext context) {
    final isReview = reviewTitle != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          reviewTitle ?? _questionSkillLabel(context, question.skill),
          textAlign: isReview ? TextAlign.center : null,
          style:
              (isReview ? context.h6_600Style : context.h7_600Style).copyWith(
            color: context.palette.primary,
          ),
        ),
        if (question.passage case final passage?) ...[
          const SizedBox(height: 10),
          Text(passage, style: context.h6_400Style),
        ],
        const SizedBox(height: 10),
        Text(question.prompt,
            style: isReview ? context.h5_400Style : context.h5_700Style),
      ],
    );
  }
}

class _QuestionResult extends StatelessWidget {
  const _QuestionResult({
    required this.index,
    required this.question,
    required this.selected,
  });

  final int index;
  final MockExamQuestion question;
  final int selected;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isCorrect = selected == question.correctOption;
    final skillLabel = _questionSkillLabel(context, question.skill);
    final title = l10n.mock_exam_result_item(index + 1, skillLabel);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Icon(
          isCorrect ? Icons.check_circle_outline : Icons.cancel_outlined,
          color: isCorrect ? context.palette.primary : context.palette.error,
          semanticLabel:
              isCorrect ? l10n.mock_exam_correct : l10n.mock_exam_wrong,
        ),
        title: Text(title),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.showModalCommonBottomSheet<void>(
          CommonBottomSheet(
            heightFactor: 0.76,
            isDragHandle: true,
            child: _QuestionReviewSheet(
              question: question,
              selected: selected,
              title: l10n.mock_exam_review_title(index + 1, skillLabel),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuestionReviewSheet extends StatelessWidget {
  const _QuestionReviewSheet({
    required this.question,
    required this.selected,
    required this.title,
  });

  final MockExamQuestion question;
  final int selected;
  final String title;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _QuestionText(question: question, reviewTitle: title),
          const SizedBox(height: 12),
          for (final (index, option) in question.options.indexed)
            _buildOption(context, index, option),
          const SizedBox(height: 8),
          Text(question
              .explanationFor(Localizations.localeOf(context).languageCode)),
        ],
      ),
    );
  }

  Widget _buildOption(BuildContext context, int index, String option) {
    final l10n = context.l10n;
    final isSelected = index == selected;
    final isCorrect = index == question.correctOption;
    final semanticsLabel = isSelected
        ? l10n.mock_exam_your_answer(option)
        : isCorrect
            ? l10n.mock_exam_correct_answer(option)
            : option;
    return Semantics(
      label: semanticsLabel,
      excludeSemantics: true,
      child: Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          dense: true,
          title: Text(
            option,
            style: isCorrect
                ? context.h6_700Style.copyWith(color: context.palette.primary)
                : context.h6_400Style,
          ),
          trailing: isSelected || isCorrect
              ? Icon(
                  Icons.check_rounded,
                  color: isSelected
                      ? context.palette.onSurface
                      : context.palette.primary,
                )
              : const SizedBox(width: 24),
        ),
      ),
    );
  }
}

class _ExamActions extends StatelessWidget {
  const _ExamActions({
    required this.primaryLabel,
    required this.onPrimary,
    required this.secondaryLabel,
    required this.onSecondary,
    this.isLoading = false,
  });

  final String primaryLabel;
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Row(
        children: [
          if (secondaryLabel case final label?) ...[
            Expanded(
              child: CommonOutlinedButton(
                label: label,
                onPressed: onSecondary,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: CommonElevatedButton(
              text: primaryLabel,
              onPressed: onPrimary,
              isLoading: isLoading,
            ),
          ),
        ],
      ),
    );
  }
}
