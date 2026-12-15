import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/admin/data/current_admin_access.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_failure.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<bool> hasFullMockExamAccess() async {
  final client = SupabaseUtils.getClientOrNull();
  final userId = client?.auth.currentUser?.id;
  if (client == null || userId == null) return false;
  if (await currentAccountIsAdmin(client: client, expectedUserId: userId)) {
    return true;
  }
  if (client.auth.currentUser?.id != userId) return false;

  final now = DateTime.now().toUtc().toIso8601String();
  final preferences = await SharedPreferences.getInstance();
  final cacheKey = 'mock_exam.paid_until.$userId';
  try {
    final subscription = await client
        .from('subscriptions')
        .select('source, end_date')
        .eq('user_id', userId)
        .eq('source', 'paid')
        .eq('status', 'active')
        .lte('start_date', now)
        .gt('end_date', now)
        .limit(1)
        .maybeSingle()
        .timeout(const Duration(seconds: 8));
    if (client.auth.currentUser?.id != userId) return false;
    final paid = subscription?['source'] == 'paid';
    final end = DateTime.tryParse((subscription?['end_date'] ?? '').toString());
    if (paid && end != null) {
      final tomorrow = DateTime.now().toUtc().add(const Duration(hours: 24));
      await preferences.setString(cacheKey,
          (end.isBefore(tomorrow) ? end : tomorrow).toIso8601String());
    } else {
      await preferences.remove(cacheKey);
    }
    return paid;
  } on Exception catch (error) {
    // Only a recently server-verified, unexpired subscription can be used
    // offline. An explicit rejection or account change never unlocks it.
    if (client.auth.currentUser?.id != userId ||
        DictionaryFailure.fromRequest(error,
                fallback: DictionaryFailure.serverUnavailable) !=
            DictionaryFailure.connection) {
      return false;
    }
    final cached = DateTime.tryParse(preferences.getString(cacheKey) ?? '');
    return cached != null && cached.isAfter(DateTime.now().toUtc());
  }
}
