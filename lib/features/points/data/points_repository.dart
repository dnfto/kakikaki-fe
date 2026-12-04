import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/points/domain/points_summary.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PointsRepository {
  const PointsRepository();

  static const historyPageSize = 50;
  static const _timeout = Duration(seconds: 8);

  Future<PointBalance> getBalance({String? expectedUserId}) async {
    final client = _requireClient();
    final userId = expectedUserId ?? client.auth.currentUser!.id;
    _verifyAccount(client, userId);
    final row = await client
        .rpc<Map<String, dynamic>>('get_my_points')
        .timeout(_timeout);
    _verifyAccount(client, userId);
    return PointBalance(
      balance: (row['balance'] as num).toInt(),
      onlineFeedbackCost: (row['online_feedback_cost'] as num).toInt(),
      isUnlimited: row['has_unlimited_points'] == true,
    );
  }

  Future<PointsSummary> getSummary() async {
    final client = _requireClient();
    final userId = client.auth.currentUser!.id;
    final points = await getBalance(expectedUserId: userId);
    final entries = await _listHistory(client, userId, 0, historyPageSize);
    return PointsSummary(
      balance: points.balance,
      onlineFeedbackCost: points.onlineFeedbackCost,
      isUnlimited: points.isUnlimited,
      entries: entries,
      userId: userId,
    );
  }

  Future<List<PointEntry>> listHistory({
    required int offset,
    int limit = historyPageSize,
    String? expectedUserId,
  }) {
    final client = _requireClient();
    final userId = expectedUserId ?? client.auth.currentUser!.id;
    _verifyAccount(client, userId);
    return _listHistory(client, userId, offset, limit);
  }

  Future<List<PointEntry>> _listHistory(
    SupabaseClient client,
    String userId,
    int offset,
    int limit,
  ) async {
    final rows = await client.rpc<List<dynamic>>(
      'list_my_point_history',
      params: {'p_limit': limit, 'p_offset': offset},
    ).timeout(_timeout);
    _verifyAccount(client, userId);
    return [
      for (final row in rows.cast<Map<String, dynamic>>())
        PointEntry(
          id: row['id'] as String,
          amount: (row['amount'] as num).toInt(),
          kind: switch (row['kind']) {
            'starter' => PointEntryKind.initial,
            'online_feedback' => PointEntryKind.diaryFeedback,
            'online_feedback_refund' => PointEntryKind.diaryFeedbackRefund,
            'admin_grant' => PointEntryKind.adminGrant,
            _ => PointEntryKind.other,
          },
          createdAt: DateTime.parse(row['created_at'] as String),
          balanceAfter: (row['balance_after'] as num).toInt(),
          reason: row['reason'] as String?,
        ),
    ];
  }

  Stream<int> watchBalance(String userId) {
    final client = SupabaseUtils.getClientOrNull();
    if (client == null || client.auth.currentUser?.id != userId) {
      return const Stream.empty();
    }
    return client
        .from('user_point_wallets')
        .stream(primaryKey: ['id'])
        .eq('user_id', userId)
        .where(
            (rows) => rows.isNotEmpty && client.auth.currentUser?.id == userId)
        .map((rows) => (rows.single['balance'] as num).toInt())
        .distinct();
  }

  SupabaseClient _requireClient() {
    final client = SupabaseUtils.getClientOrNull();
    if (client == null || client.auth.currentUser == null) {
      throw StateError('Sign-in required');
    }
    return client;
  }

  void _verifyAccount(SupabaseClient client, String userId) {
    if (client.auth.currentUser?.id != userId) {
      throw StateError('Point account changed');
    }
  }
}
