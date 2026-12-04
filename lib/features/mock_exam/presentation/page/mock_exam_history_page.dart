import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:kakikaki/app/widget/view/empty_state_widget.dart';
import 'package:kakikaki/app/widget/widget.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/mock_exam/data/mock_exam_history_store.dart';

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
                Wrap(
                  alignment: WrapAlignment.spaceEvenly,
                  runSpacing: 8,
                  children: [
                    for (final choice in JLPTLevel.values.reversed)
                      if (choice != JLPTLevel.etc)
                        _examFilterChip(context, choice),
                  ],
                ),
                Align(
                  child: _examFilterChip(context, JLPTLevel.etc),
                ),
                const SizedBox(height: 12),
                _ScoreTrend(
                  attempts: selected,
                  percentage: percentage,
                  scope: _scope,
                  onScopeChanged: (scope) => setState(
                    () => _scope = scope == _AttemptScope.all ? null : scope,
                  ),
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
                          '${l10n.mock_exam_round(attempt.round)}',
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

  Widget _examFilterChip(BuildContext context, JLPTLevel choice) {
    final palette = context.palette;
    final selected = choice == _level;
    return ChoiceChip(
      label: Text(_examLabel(context, choice)),
      selected: selected,
      labelStyle: selected
          ? TextStyle(color: palette.primary, fontWeight: FontWeight.bold)
          : null,
      selectedColor: palette.secondaryContainer,
      backgroundColor: palette.surface,
      side: BorderSide(
        color: selected ? palette.primary : palette.outlineVariant,
      ),
      showCheckmark: false,
      onSelected: (selected) =>
          setState(() => _level = selected ? choice : null),
    );
  }

  String _examLabel(BuildContext context, JLPTLevel level) =>
      level == JLPTLevel.etc
          ? context.l10n.mock_exam_csat_japanese
          : level.nameString;
}

double _accuracy(MockExamAttempt attempt) => attempt.correct / attempt.answered;

class _ScoreTrend extends StatelessWidget {
  const _ScoreTrend({
    required this.attempts,
    required this.percentage,
    required this.scope,
    required this.onScopeChanged,
  });

  final List<MockExamAttempt> attempts;
  final NumberFormat percentage;
  final _AttemptScope? scope;
  final ValueChanged<_AttemptScope> onScopeChanged;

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
    final scopeColor = scope == null ? palette.onSurface : palette.primary;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(l10n.mock_exam_history_trend,
                      style: context.h5_700Style),
                ),
                PopupMenuButton<_AttemptScope>(
                  initialValue: scope,
                  onSelected: onScopeChanged,
                  position: PopupMenuPosition.under,
                  itemBuilder: (context) => [
                    for (final option in _AttemptScope.values)
                      PopupMenuItem(
                          value: option, child: Text(option.label(context))),
                  ],
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text((scope ?? _AttemptScope.all).label(context),
                          style:
                              context.h8_600Style.copyWith(color: scopeColor)),
                      Icon(Icons.expand_more, size: 18, color: scopeColor),
                    ],
                  ),
                ),
              ],
            ),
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
