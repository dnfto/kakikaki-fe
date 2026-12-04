import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/constants/palette.dart';
import 'package:kakikaki/app/widget/dialogue/premium_dialog_hleper.dart';
import 'package:kakikaki/app/widget/widget.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/mock_exam/data/mock_exam_access.dart';
import 'package:kakikaki/features/mock_exam/data/mock_exam_history_store.dart';
import 'package:kakikaki/features/mock_exam/data/practice_exams.dart';
import 'package:kakikaki/features/mock_exam/domain/mock_exam.dart';
import 'package:kakikaki/features/mock_exam/presentation/page/mock_exam_history_page.dart';
import 'package:url_launcher/url_launcher.dart';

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

class MockExamPage extends StatelessWidget {
  const MockExamPage({
    super.key,
    this.checkPaidAccess = hasFullMockExamAccess,
  });

  final Future<bool> Function() checkPaidAccess;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final examsByCategory = <JLPTLevel, List<MockExam>>{};
    for (final exam in practiceExams) {
      (examsByCategory[exam.level] ??= []).add(exam);
    }
    return CommonScaffold(
      appBar: DefaultCommonAppbar(title: l10n.mock_exam_title),
      floatingActionButton: _historyButton(
        context,
        () => _openHistory(context, _historyOwner()),
      ),
      backgroundColor: Palette.gray10,
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
          children: [
            Text(l10n.mock_exam_intro, style: context.h6_400Style),
            const SizedBox(height: 16),
            for (final category in examsByCategory.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: ExpansionTile(
                    key: PageStorageKey(category.key),
                    shape: const Border(),
                    collapsedShape: const Border(),
                    textColor: context.palette.primary,
                    iconColor: context.palette.primary,
                    title: Text(
                      _examCategoryLabel(context, category.key),
                      style: context.h5_700Style,
                    ),
                    children: [
                      for (final exam in category.value)
                        ListTile(
                          contentPadding: const EdgeInsetsDirectional.fromSTEB(
                              24, 0, 16, 0),
                          title: Text(l10n.mock_exam_round(exam.round)),
                          subtitle: Text(l10n
                              .mock_exam_question_count(exam.questions.length)),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _openExam(context, exam),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _openExam(BuildContext context, MockExam exam) {
    final owner = _historyOwner();
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _MockExamAttemptPage(
          exam: exam,
          checkPaidAccess: checkPaidAccess,
          historyOwner: owner,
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
          title: l10n.mock_exam_attempt_title(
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
    final l10n = context.l10n;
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
          if (question.source case final source?)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () async {
                  try {
                    final opened = await launchUrl(
                      Uri.parse(source.url),
                      mode: LaunchMode.externalApplication,
                    );
                    if (opened) return;
                  } on PlatformException {
                    // Use the same message when the system refuses the link.
                  }
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                          content: Text(l10n.mock_exam_source_open_failed)),
                    );
                  }
                },
                child: Text(l10n.mock_exam_source(source.label)),
              ),
            ),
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
