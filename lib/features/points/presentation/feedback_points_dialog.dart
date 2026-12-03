import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:kakikaki/app/router/router.dart';
import 'package:kakikaki/app/widget/dialogue/common_dialogue.dart';
import 'package:kakikaki/core/extension/context_extension.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/points/data/points_repository.dart';
import 'package:kakikaki/features/points/domain/points_summary.dart';

String feedbackButtonLabel(BuildContext context, String label, int? cost) {
  if (cost == null || cost <= 0) return label;
  final amount =
      NumberFormat.decimalPattern(context.l10n.localeName).format(cost);
  return '$label 🪙$amount';
}

Future<void> showFeedbackPointsNotice(BuildContext context, String message) {
  return CommonDialogue.showOneChoiceDialogue(
    context: context,
    title: context.l10n.points_title,
    content: message,
    onElevatedButtonPressed: () {},
  );
}

Future<void> showFeedbackPointsGuide(BuildContext context) async {
  final l10n = context.l10n;
  final openPoints = await CommonDialogue.showTwoChoiceConfirmDialogue(
    context: context,
    title: l10n.diary_points_insufficient_title,
    content: l10n.diary_points_offline_available,
    elevatedButtonText: l10n.points_title,
    outlineButtonText: l10n.action_cancel,
  );
  if (openPoints == true && context.mounted) {
    await const PointsRoute().push<void>(context);
  }
}

Future<int?> confirmOnlineFeedbackRetry(BuildContext context) async {
  final client = SupabaseUtils.getClientOrNull();
  final userId = client?.auth.currentUser?.id;
  PointBalance? points;
  try {
    if (userId != null) {
      points =
          await const PointsRepository().getBalance(expectedUserId: userId);
    }
  } catch (_) {}
  if (!context.mounted) return null;
  final l10n = context.l10n;
  if (points == null || points.onlineFeedbackCost < 0) {
    await showFeedbackPointsNotice(context, l10n.points_load_failed);
    return null;
  }
  if (!points.canRequestOnlineFeedback) {
    await showFeedbackPointsGuide(context);
    return null;
  }
  final confirmed = await CommonDialogue.showTwoChoiceConfirmDialogue(
    context: context,
    title: l10n.dialog_analysis_retry_title,
    content: l10n.dialog_analysis_retry_content,
    elevatedButtonText: feedbackButtonLabel(
        context, l10n.action_retry, points.onlineFeedbackCost),
    outlineButtonText: l10n.action_cancel,
  );
  return confirmed == true && client?.auth.currentUser?.id == userId
      ? points.onlineFeedbackCost
      : null;
}
