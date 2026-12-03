import 'package:supabase_flutter/supabase_flutter.dart';

class AdminPointCosts {
  const AdminPointCosts({
    required this.onlineFeedbackCost,
    required this.version,
  });

  static const minOnlineFeedbackCost = 1;
  static const maxOnlineFeedbackCost = 100000;
  static const maxChangeReasonLength = 500;

  factory AdminPointCosts.fromJson(Map<String, dynamic> row) => AdminPointCosts(
        onlineFeedbackCost: (row['online_feedback_cost'] as num).toInt(),
        version: (row['version'] as num).toInt(),
      );

  final int onlineFeedbackCost;
  final int version;
}

class AdminPointCostConflict implements Exception {
  const AdminPointCostConflict();
}

class AdminMemberRepository {
  const AdminMemberRepository(this._client);

  static const aiDiagnosticsPageSize = 50;
  static const aiDiagnosticNotesPageSize = 30;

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

  Future<List<Map<String, dynamic>>> aiDiagnosticNotes(
    int diagnosticId, {
    int? beforeId,
  }) async {
    final rows = await _client.rpc<List<dynamic>>(
      'admin_list_local_ai_diagnostic_notes',
      params: {'p_diagnostic_id': diagnosticId, 'p_before_id': beforeId},
    ).timeout(const Duration(seconds: 15));
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> addAiDiagnosticNote(
    int diagnosticId, {
    required String likelyCause,
    required String recommendedFix,
    required String requestId,
  }) async {
    await _client.rpc<Map<String, dynamic>>(
      'admin_add_local_ai_diagnostic_note',
      params: {
        'p_diagnostic_id': diagnosticId,
        'p_likely_cause': likelyCause,
        'p_recommended_fix': recommendedFix,
        'p_request_id': requestId,
      },
    ).timeout(const Duration(seconds: 15));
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

  Future<AdminPointCosts> getPointCosts() async {
    final row = await _client
        .rpc<Map<String, dynamic>>('admin_get_diary_point_costs')
        .timeout(const Duration(seconds: 15));
    return AdminPointCosts.fromJson(row);
  }

  Future<AdminPointCosts> setOnlineFeedbackCost({
    required int cost,
    required int expectedVersion,
    required String reason,
  }) async {
    try {
      final row = await _client.rpc<Map<String, dynamic>>(
        'admin_set_online_diary_point_cost',
        params: {
          'p_cost': cost,
          'p_expected_version': expectedVersion,
          'p_reason': reason,
        },
      ).timeout(const Duration(seconds: 15));
      return AdminPointCosts.fromJson(row);
    } on PostgrestException catch (error) {
      if (error.message == 'point_cost_conflict') {
        throw const AdminPointCostConflict();
      }
      rethrow;
    }
  }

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
