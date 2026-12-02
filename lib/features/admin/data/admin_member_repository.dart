import 'package:supabase_flutter/supabase_flutter.dart';

class AdminMemberRepository {
  const AdminMemberRepository(this._client);

  final SupabaseClient _client;

  Future<bool> isAdmin() async {
    final id = _client.auth.currentUser?.id;
    if (id == null) return false;
    final row =
        await _client.from('users').select('role').eq('id', id).maybeSingle();
    return row?['role'] == 'admin';
  }

  Future<List<Map<String, dynamic>>> inquiries(int offset) async {
    final rows = await _client.rpc<List<dynamic>>('admin_list_inquiries',
        params: {'p_offset': offset});
    return List<Map<String, dynamic>>.from(rows);
  }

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
