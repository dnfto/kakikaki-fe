import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/points/domain/points_summary.dart';

class PointsHistoryReceipt extends StatelessWidget {
  const PointsHistoryReceipt({super.key, required this.entries});

  final List<PointEntry> entries;

  @override
  Widget build(BuildContext context) {
    final paperColor = context.palette.surface;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: _ReceiptEdge(color: paperColor, top: true)),
        if (entries.isEmpty)
          SliverToBoxAdapter(
            child: ColoredBox(
              color: paperColor,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  context.l10n.points_history_empty,
                  style: context.h7_400Style,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          )
        else
          SliverList.separated(
            itemCount: entries.length,
            itemBuilder: (context, index) => ColoredBox(
              color: paperColor,
              child: _ReceiptRow(entry: entries[index]),
            ),
            separatorBuilder: (context, index) => ColoredBox(
              color: paperColor,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Divider(
                  color: context.palette.surfaceContainerHigh,
                  height: 1,
                ),
              ),
            ),
          ),
        SliverToBoxAdapter(child: _ReceiptEdge(color: paperColor, top: false)),
      ],
    );
  }
}

class _ReceiptRow extends StatelessWidget {
  const _ReceiptRow({required this.entry});

  final PointEntry entry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final title = switch (entry.kind) {
      PointEntryKind.initial => l10n.points_entry_initial,
      PointEntryKind.diaryFeedback => l10n.points_entry_feedback,
      PointEntryKind.diaryFeedbackRefund => l10n.points_entry_feedback_refund,
      PointEntryKind.adminGrant => l10n.points_entry_admin_grant,
      PointEntryKind.other => l10n.points_entry_other,
    };
    final date = entry.createdAt.toLocal();
    final dateFormat = MaterialLocalizations.of(context);
    final time = dateFormat.formatTimeOfDay(TimeOfDay.fromDateTime(date));
    final dateLabel = '${dateFormat.formatCompactDate(date)} $time';
    final format = NumberFormat.decimalPattern(l10n.localeName);
    final amount =
        '${entry.amount > 0 ? '+' : ''}${format.format(entry.amount)}';
    final caption = context.h8_400Style.copyWith(
      color: context.palette.onSurface.withValues(alpha: 0.72),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.h6_600Style),
                const SizedBox(height: 4),
                Text(dateLabel, style: caption),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(amount, style: context.h6_700Style),
                const SizedBox(height: 4),
                Text(
                  l10n.points_entry_balance(entry.balanceAfter),
                  style: caption,
                  textAlign: TextAlign.end,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReceiptEdge extends StatelessWidget {
  const _ReceiptEdge({required this.color, required this.top});

  final Color color;
  final bool top;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _ReceiptEdgePainter(color: color, top: top),
        child: const SizedBox(width: double.infinity, height: 8),
      );
}

class _ReceiptEdgePainter extends CustomPainter {
  const _ReceiptEdgePainter({required this.color, required this.top});

  final Color color;
  final bool top;

  @override
  void paint(Canvas canvas, Size size) {
    final count = math.max(1, (size.width / 14).round());
    final width = size.width / count;
    final base = top ? size.height : 0.0;
    final tip = top ? 0.0 : size.height;
    final path = Path()..moveTo(0, base);
    for (var index = 0; index < count; index++) {
      path
        ..lineTo((index + 0.5) * width, tip)
        ..lineTo((index + 1) * width, base);
    }
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ReceiptEdgePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.top != top;
}
