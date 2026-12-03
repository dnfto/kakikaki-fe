import 'package:supabase_flutter/supabase_flutter.dart';

class AdminMemberRepository {
  const AdminMemberRepository(this._client);

  static const aiDiagnosticsPageSize = 50;

  final SupabaseClient _client;

  Future<bool> isAdmin() async {
    final id = _client.auth.currentUser?.id;
    if (id == null) return false;
    final row =
        await _client.from('users').select('role').eq('id', id).maybeSingle();
    return row?['role'] == 'admin';
  }

  Future<List<Map<String, dynamic>>> inquiries(int offset,
      {String filter = 'all'}) async {
    final rows = await _client.rpc<List<dynamic>>('admin_list_inquiries',
        params: {'p_offset': offset, 'p_filter': filter});
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<List<Map<String, dynamic>>> aiDiagnostics({int? beforeId}) async {
    final rows = await _client.rpc<List<dynamic>>(
      'admin_list_local_ai_diagnostics',
      params: {'p_before_id': beforeId},
    ).timeout(const Duration(seconds: 15));
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> replyToInquiry(String inquiryId, String reply,
      {required String purpose}) async {
    await _client.rpc<void>('admin_reply_to_inquiry', params: {
      'p_inquiry': inquiryId,
      'p_reply': reply,
      'p_purpose': purpose,
    }).timeout(const Duration(seconds: 15));
  }

  Future<bool> memberIsActive(String memberId, String purpose) =>
      _client.rpc<bool>('admin_member_is_active', params: {
        'p_member': memberId,
        'p_purpose': purpose,
      }).timeout(const Duration(seconds: 15));

  Future<void> setMemberActive(String memberId,
      {required bool active, required String purpose}) async {
    await _client.rpc<void>('admin_set_member_active', params: {
      'p_member': memberId,
      'p_active': active,
      'p_purpose': purpose,
    }).timeout(const Duration(seconds: 15));
  }

  Future<int> memberPoints(String memberId, String purpose) =>
      _client.rpc<int>('admin_get_member_points', params: {
        'p_member': memberId,
        'p_purpose': purpose,
      }).timeout(const Duration(seconds: 15));

  Future<int> grantMemberPoints(String memberId,
          {required int amount,
          required String reason,
          required String requestId}) =>
      _client.rpc<int>('admin_grant_member_points', params: {
        'p_member': memberId,
        'p_amount': amount,
        'p_reason': reason,
        'p_request_id': requestId,
      }).timeout(const Duration(seconds: 15));

  Future<List<Map<String, dynamic>>> search(String query, int offset) async {
    final rows = await _client.rpc('admin_search_members', params: {
      'p_query': query,
      'p_offset': offset,
    });
    return List<Map<String, dynamic>>.from(rows as List);
  }

  Future<List<Map<String, dynamic>>> entries(
    String memberId,
    String section,
    String purpose,
    int offset,
    String? folder,
  ) async {
    final rows = await _client.rpc('admin_member_entries', params: {
      'p_member': memberId,
      'p_section': section,
      'p_purpose': purpose,
      'p_offset': offset,
      'p_folder': folder,
    });
    return List<Map<String, dynamic>>.from(rows as List);
  }

  Future<Map<String, dynamic>> detail(
    String memberId,
    String section,
    String purpose,
    String? item,
  ) async {
    final row = await _client.rpc('admin_member_detail', params: {
      'p_member': memberId,
      'p_section': section,
      'p_purpose': purpose,
      'p_item': item,
    });
    return Map<String, dynamic>.from(row as Map);
  }
}
