import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/admin/data/admin_member_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<bool> currentAccountIsAdmin({
  SupabaseClient? client,
  String? expectedUserId,
}) async {
  final activeClient = client ?? SupabaseUtils.getClientOrNull();
  final userId = expectedUserId ?? activeClient?.auth.currentUser?.id;
  if (activeClient == null ||
      userId == null ||
      activeClient.auth.currentUser?.id != userId) {
    return false;
  }

  try {
    final isAdmin = await AdminMemberRepository(activeClient)
        .isAdmin()
        .timeout(const Duration(seconds: 5));
    return isAdmin && activeClient.auth.currentUser?.id == userId;
  } on Exception {
    return false;
  }
}
