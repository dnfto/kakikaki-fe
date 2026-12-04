import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kakikaki/app/constants/palette.dart';
import 'package:kakikaki/app/widget/widget.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/mock_exam/data/practice_exams.dart';
import 'package:kakikaki/features/mock_exam/domain/mock_exam.dart';
import 'package:url_launcher/url_launcher.dart';

class MockExamPage extends StatelessWidget {
  const MockExamPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return CommonScaffold(
      appBar: DefaultCommonAppbar(title: l10n.mock_exam_title),
      backgroundColor: Palette.gray10,
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(l10n.mock_exam_intro, style: context.h6_400Style),
            const SizedBox(height: 16),
            for (final exam in practiceExams)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    title:
                        Text(exam.level.nameString, style: context.h5_700Style),
                    subtitle: Text(
                        l10n.mock_exam_question_count(exam.questions.length)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => _MockExamAttemptPage(exam: exam),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MockExamAttemptPage extends StatefulWidget {
  const _MockExamAttemptPage({required this.exam});

  final MockExam exam;

  @override
  State<_MockExamAttemptPage> createState() => _MockExamAttemptPageState();
}

class _MockExamAttemptPageState extends State<_MockExamAttemptPage> {
  final Map<int, int> _answers = {};
  var _questionIndex = 0;
  var _submitted = false;

  List<MockExamQuestion> get _questions => widget.exam.questions;

  void _retry() => setState(() {
        _answers.clear();
        _questionIndex = 0;
        _submitted = false;
      });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return UnsavedChangesScope(
      hasUnsavedChanges: !_submitted && _answers.isNotEmpty,
      child: CommonScaffold(
        appBar: DefaultCommonAppbar(
            title: l10n.mock_exam_level(widget.exam.level.nameString)),
        backgroundColor: Palette.gray10,
        body: SafeArea(
          top: false,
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
    return Column(
      children: [
        Expanded(
          child: ListView(
            key: ValueKey(_questionIndex),
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                l10n.mock_exam_question_number(
                    _questionIndex + 1, _questions.length),
                style: context.h6_600Style,
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: (_questionIndex + 1) / _questions.length,
                borderRadius: BorderRadius.circular(8),
              ),
              const SizedBox(height: 16),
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
                  if (option != null) {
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
                          title: Text(option),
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
          onPrimary: selected == null
              ? null
              : () => setState(() {
                    if (isLast) {
                      _submitted = true;
                    } else {
                      _questionIndex++;
                    }
                  }),
          secondaryLabel: _questionIndex == 0 ? null : l10n.mock_exam_previous,
          onSecondary: () => setState(() => _questionIndex--),
        ),
      ],
    );
  }

  Widget _buildResults(BuildContext context) {
    final l10n = context.l10n;
    final score = _answers.entries
        .where((entry) => _questions[entry.key].correctOption == entry.value)
        .length;
    return Column(
      children: [
        Expanded(
          child: ListView(
            key: const ValueKey('results'),
            padding: const EdgeInsets.all(16),
            children: [
              Text(l10n.mock_exam_score(score, _questions.length),
                  style: context.h3_700Style),
              const SizedBox(height: 12),
              for (final (index, question) in _questions.indexed)
                _QuestionResult(
                  index: index,
                  question: question,
                  selected: _answers[index]!,
                ),
            ],
          ),
        ),
        _ExamActions(
          primaryLabel: l10n.action_retry,
          onPrimary: _retry,
          secondaryLabel: l10n.mock_exam_choose_another,
          onSecondary: () => Navigator.of(context).maybePop(),
        ),
      ],
    );
  }
}

class _QuestionText extends StatelessWidget {
  const _QuestionText({required this.question});

  final MockExamQuestion question;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final skillLabel = switch (question.skill) {
      MockExamSkill.vocabulary => l10n.mock_exam_vocabulary,
      MockExamSkill.grammar => l10n.mock_exam_grammar,
      MockExamSkill.reading => l10n.mock_exam_reading,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(skillLabel,
            style:
                context.h7_600Style.copyWith(color: context.palette.primary)),
        if (question.passage case final passage?) ...[
          const SizedBox(height: 10),
          Text(passage, style: context.h6_400Style),
        ],
        const SizedBox(height: 10),
        Text(question.prompt, style: context.h5_700Style),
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
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ExpansionTile(
        leading: Icon(
          isCorrect ? Icons.check_circle_outline : Icons.cancel_outlined,
          color: isCorrect ? context.palette.primary : context.palette.error,
        ),
        title: Text(l10n.mock_exam_result_item(index + 1,
            isCorrect ? l10n.mock_exam_correct : l10n.mock_exam_wrong)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _QuestionText(question: question),
          const SizedBox(height: 12),
          Text(l10n.mock_exam_your_answer(question.options[selected])),
          Text(l10n.mock_exam_correct_answer(
              question.options[question.correctOption])),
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
}

class _ExamActions extends StatelessWidget {
  const _ExamActions({
    required this.primaryLabel,
    required this.onPrimary,
    required this.secondaryLabel,
    required this.onSecondary,
  });

  final String primaryLabel;
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final VoidCallback onSecondary;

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
            ),
          ),
        ],
      ),
    );
  }
}
