class PointBalance {
  const PointBalance({
    required this.balance,
    required int onlineFeedbackCost,
    this.isUnlimited = false,
  }) : onlineFeedbackCost = isUnlimited ? 0 : onlineFeedbackCost;

  final int balance;
  final int onlineFeedbackCost;
  final bool isUnlimited;

  bool get canRequestOnlineFeedback =>
      isUnlimited || balance >= onlineFeedbackCost;
}

class InsufficientDiaryPoints implements Exception {
  const InsufficientDiaryPoints();
}

class DiaryFeedbackCostChanged implements Exception {
  const DiaryFeedbackCostChanged();
}

class PointsSummary extends PointBalance {
  const PointsSummary({
    required super.balance,
    required this.entries,
    super.onlineFeedbackCost = 1,
    super.isUnlimited,
    this.userId,
  });

  final List<PointEntry> entries;
  final String? userId;
}

enum PointEntryKind {
  initial,
  diaryFeedback,
  diaryFeedbackRefund,
  adminGrant,
  other
}

class PointEntry {
  const PointEntry({
    required this.id,
    required this.amount,
    required this.kind,
    required this.createdAt,
    required this.balanceAfter,
    this.reason,
  });

  final String id;
  final int amount;
  final PointEntryKind kind;
  final DateTime createdAt;
  final int balanceAfter;
  final String? reason;
}
