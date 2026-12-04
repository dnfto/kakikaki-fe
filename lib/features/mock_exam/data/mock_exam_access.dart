import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/admin/data/current_admin_access.dart';

Future<bool> hasFullMockExamAccess() async {
  final client = SupabaseUtils.getClientOrNull();
  final userId = client?.auth.currentUser?.id;
  if (client == null || userId == null) return false;
  if (await currentAccountIsAdmin(client: client, expectedUserId: userId)) {
    return true;
  }
  if (client.auth.currentUser?.id != userId) return false;

  final now = DateTime.now().toUtc().toIso8601String();
  try {
    final subscription = await client
        .from('subscriptions')
        .select('source')
        .eq('user_id', userId)
        .eq('source', 'paid')
        .eq('status', 'active')
        .lte('start_date', now)
        .gt('end_date', now)
        .limit(1)
        .maybeSingle()
        .timeout(const Duration(seconds: 8));
    return subscription?['source'] == 'paid' &&
        client.auth.currentUser?.id == userId;
  } on Exception {
    return false;
  }
}
