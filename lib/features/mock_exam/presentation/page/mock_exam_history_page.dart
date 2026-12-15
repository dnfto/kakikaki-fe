import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:kakikaki/app/widget/view/empty_state_widget.dart';
import 'package:kakikaki/app/widget/widget.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/mock_exam/data/mock_exam_history_store.dart';
import 'package:kakikaki/features/mock_exam/presentation/mock_exam_round_label.dart';

enum _AttemptScope {
  all,
  preview,
  full;

  bool includes(MockExamAttempt attempt) => switch (this) {
        all => true,
        preview => attempt.isPreview,
        full => !attempt.isPreview,
      };

  String label(BuildContext context) => switch (this) {
        all => context.l10n.mock_exam_history_all,
        preview => context.l10n.mock_exam_history_preview,
        full => context.l10n.mock_exam_history_full,
      };
}

class MockExamHistoryPage extends StatefulWidget {
  const MockExamHistoryPage({
    super.key,
    required this.owner,
    required this.store,
  });

  final String owner;
  final MockExamHistoryStore store;

  @override
  State<MockExamHistoryPage> createState() => _MockExamHistoryPageState();
}

class _MockExamHistoryPageState extends State<MockExamHistoryPage> {
  late Future<List<MockExamAttempt>> _history;
  JLPTLevel? _level;
  _AttemptScope? _scope;

  @override
  void initState() {
    super.initState();
    _history = widget.store.load(widget.owner);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return CommonScaffold(
      appBar: DefaultCommonAppbar(title: l10n.mock_exam_history_title),
      backgroundColor: context.palette.surfaceContainer,
      body: SafeArea(
        top: false,
        child: FutureBuilder<List<MockExamAttempt>>(
          future: _history,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(l10n.mock_exam_history_load_failed,
                          textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      CommonOutlinedButton(
                        label: l10n.action_retry,
                        isExpandedWidth: false,
                        onPressed: () => setState(
                            () => _history = widget.store.load(widget.owner)),
                      ),
                    ],
                  ),
                ),
              );
            }
            return _buildHistory(context, snapshot.requireData);
          },
        ),
      ),
    );
  }

  Widget _buildHistory(BuildContext context, List<MockExamAttempt> attempts) {
    final l10n = context.l10n;
    final selected = attempts
        .where((attempt) =>
            (_level == null || attempt.level == _level) &&
            (_scope?.includes(attempt) ?? true))
        .toList();
    final percentage = NumberFormat.percentPattern(l10n.localeName);
    final dates = MaterialLocalizations.of(context);
    final clock = MediaQuery.alwaysUse24HourFormatOf(context);

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildFilters(context),
                const SizedBox(height: 12),
                _ScoreTrend(
                  attempts: selected,
                  percentage: percentage,
                ),
                const SizedBox(height: 16),
                Text(l10n.mock_exam_history_attempts,
                    style: context.h5_700Style),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          sliver: selected.isEmpty
              ? SliverToBoxAdapter(
                  child: EmptyStateWidget(
                    icon: Icons.insights_outlined,
                    text: l10n.mock_exam_history_empty,
                    iconSize: 40,
                    topPadding: 20,
                    shrinkWrap: true,
                  ),
                )
              : SliverList.builder(
                  itemCount: selected.length,
                  itemBuilder: (context, index) {
                    final attempt = selected[index];
                    final date = attempt.completedAt.toLocal();
                    final time = dates.formatTimeOfDay(
                      TimeOfDay.fromDateTime(date),
                      alwaysUse24HourFormat: clock,
                    );
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(
                          '${_examLabel(context, attempt.level)} · '
                          '${mockExamRoundLabel(context, attempt.round)}',
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('${dates.formatMediumDate(date)} $time'),
                            Text(l10n.mock_exam_score(
                                attempt.correct, attempt.answered)),
                          ],
                        ),
                        isThreeLine: true,
                        trailing: Text(
                          percentage.format(_accuracy(attempt)),
                          style: context.h5_700Style,
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildFilters(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.palette;
    final exam = _HistoryFilter<({JLPTLevel? level})>(
      key: const ValueKey('history-exam-filter'),
      label: l10n.mock_exam_history_exam_type,
      selected: (level: _level),
      isFiltered: _level != null,
      options: [
        (level: null),
        for (final level in JLPTLevel.values.reversed)
          if (level != JLPTLevel.etc) (level: level),
        (level: JLPTLevel.etc),
      ],
      optionLabel: (option) => option.level == null
          ? l10n.mock_exam_history_all_exams
          : _examLabel(context, option.level!),
      onSelected: (option) => setState(() => _level = option.level),
    );
    final scope = _HistoryFilter<_AttemptScope>(
      key: const ValueKey('history-scope-filter'),
      label: l10n.mock_exam_history_scope,
      selected: _scope ?? _AttemptScope.all,
      isFiltered: _scope != null,
      options: _AttemptScope.values,
      optionLabel: (option) => option.label(context),
      onSelected: (scope) => setState(
        () => _scope = scope == _AttemptScope.all ? null : scope,
      ),
    );
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stack = constraints.maxWidth <
              MediaQuery.textScalerOf(context).scale(260);
          return stack
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    exam,
                    Divider(
                      height: 1,
                      color: palette.surfaceContainerHighest,
                    ),
                    scope,
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: exam),
                    SizedBox(
                      width: 1,
                      height: 36,
                      child: ColoredBox(color: palette.surfaceContainerHighest),
                    ),
                    Expanded(child: scope),
                  ],
                );
        },
      ),
    );
  }

  String _examLabel(BuildContext context, JLPTLevel level) =>
      level == JLPTLevel.etc
          ? context.l10n.mock_exam_csat_japanese
          : level.nameString;
}

/// Two compact menu fields keep all filter state visible without wrapping
/// seven exam chips around the chart. Selecting "all" resets just that field.
class _HistoryFilter<T> extends StatelessWidget {
  const _HistoryFilter({
    super.key,
    required this.label,
    required this.selected,
    required this.isFiltered,
    required this.options,
    required this.optionLabel,
    required this.onSelected,
  });

  final String label;
  final T selected;
  final bool isFiltered;
  final List<T> options;
  final String Function(T) optionLabel;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final valueColor = isFiltered ? palette.primary : palette.onSurface;
    return PopupMenuButton<T>(
      initialValue: selected,
      tooltip: label,
      position: PopupMenuPosition.under,
      color: palette.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final option in options)
          PopupMenuItem(
            value: option,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    optionLabel(option),
                    style: context.h7_600Style.copyWith(
                      color: option == selected
                          ? palette.primary
                          : palette.onSurface,
                    ),
                  ),
                ),
                if (option == selected) ...[
                  const SizedBox(width: 8),
                  Icon(Icons.check, color: palette.primary, size: 18),
                ],
              ],
            ),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: context.h8_400Style.copyWith(
                          color: palette.onSurfaceVariant,
                        )),
                    const SizedBox(height: 4),
                    Text(
                      optionLabel(selected),
                      style: context.h7_600Style.copyWith(color: valueColor),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.keyboard_arrow_down, size: 18, color: valueColor),
            ],
          ),
        ),
      ),
    );
  }
}

double _accuracy(MockExamAttempt attempt) => attempt.correct / attempt.answered;

class _ScoreTrend extends StatelessWidget {
  const _ScoreTrend({
    required this.attempts,
    required this.percentage,
  });

  final List<MockExamAttempt> attempts;
  final NumberFormat percentage;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.palette;
    final dates = MaterialLocalizations.of(context);
    final recent = attempts.take(12).toList().reversed.toList();
    final values = recent.map(_accuracy).toList();
    final change = values.length > 1
        ? (values.last * 100).round() -
            (values[values.length - 2] * 100).round()
        : null;
    final integers = NumberFormat.decimalPattern(l10n.localeName);
    final axisStyle = context.h8_400Style.copyWith(color: palette.onSurface);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.mock_exam_history_trend, style: context.h5_700Style),
            if (values.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(percentage.format(values.last), style: context.h3_700Style),
            ],
            if (change != null)
              Text(
                l10n.mock_exam_history_change(
                    '${change > 0 ? '+' : ''}${integers.format(change)}'),
                style: context.h7_400Style.copyWith(color: palette.onSurface),
              ),
            const SizedBox(height: 12),
            SizedBox(
              height: 144,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (values.isNotEmpty) ...[
                    ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (final tick in [1.0, 0.5, 0.0])
                            Text(percentage.format(tick), style: axisStyle),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: CustomPaint(
                      painter: _ScoreTrendPainter(
                        values: values,
                        lineColor: palette.primary,
                        gridColor: palette.surfaceContainerHighest,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (recent.isNotEmpty) ...[
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                        dates.formatShortDate(
                            recent.first.completedAt.toLocal()),
                        style: axisStyle),
                  ),
                  if (recent.length > 1)
                    Flexible(
                      child: Text(
                          dates.formatShortDate(
                              recent.last.completedAt.toLocal()),
                          textAlign: TextAlign.end,
                          style: axisStyle),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ScoreTrendPainter extends CustomPainter {
  const _ScoreTrendPainter({
    required this.values,
    required this.lineColor,
    required this.gridColor,
  });

  final List<double> values;
  final Color lineColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final chart = Rect.fromLTWH(5, 8, size.width - 10, size.height - 16);
    final grid = Paint()..color = gridColor;
    for (final y in [chart.top, chart.center.dy, chart.bottom]) {
      canvas.drawLine(Offset(chart.left, y), Offset(chart.right, y), grid);
    }
    final points = [
      for (final (index, score) in values.indexed)
        Offset(
          values.length == 1
              ? chart.center.dx
              : chart.left + chart.width * index / (values.length - 1),
          chart.bottom - chart.height * score,
        ),
    ];
    final line = Paint()
      ..color = lineColor
      ..strokeWidth = 2;
    for (var i = 1; i < points.length; i++) {
      canvas.drawLine(points[i - 1], points[i], line);
    }
    for (final point in points) {
      canvas.drawCircle(point, 4, line);
    }
  }

  @override
  bool shouldRepaint(_ScoreTrendPainter oldDelegate) =>
      lineColor != oldDelegate.lineColor ||
      gridColor != oldDelegate.gridColor ||
      !listEquals(values, oldDelegate.values);
}
