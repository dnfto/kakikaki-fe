import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/mock_exam/data/mock_exam_access.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'an administrator or the current account’s active paid subscription unlocks exams',
      () async {
    const account = '00000000-0000-0000-0000-000000000001';
    String? source;
    var role = 'free';
    var offline = false;
    var subscriptionReads = 0;
    SharedPreferences.setMockInitialValues({});
    final supabase = await Supabase.initialize(
      url: 'https://example.test',
      anonKey: 'test',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
      debug: false,
      httpClient: MockClient((request) async {
        if (request.url.path == '/rest/v1/users') {
          expect(request.url.queryParameters['id'], 'eq.$account');
          return http.Response(
            jsonEncode([
              {'role': role}
            ]),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }
        expect(request.url.path, '/rest/v1/subscriptions');
        if (offline) throw const SocketException('offline');
        subscriptionReads++;
        final filters = request.url.queryParameters;
        expect(filters['user_id'], 'eq.$account');
        expect(filters['status'], 'eq.active');
        expect(filters['source'], 'eq.paid');
        expect(filters['start_date'], startsWith('lte.'));
        expect(filters['end_date'], startsWith('gt.'));
        return http.Response(
          jsonEncode([
            if (source != null)
              {
                'source': source,
                'end_date': DateTime.now()
                    .toUtc()
                    .add(const Duration(days: 2))
                    .toIso8601String()
              }
          ]),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(() async {
      SupabaseUtils.isInitialized = false;
      await supabase.dispose();
    });

    expect(await hasFullMockExamAccess(), isFalse);
    await supabase.client.auth.setInitialSession(jsonEncode({
      'access_token': 'token',
      'token_type': 'bearer',
      'user': {
        'id': account,
        'aud': 'authenticated',
        'created_at': '2026-12-03T00:00:00Z',
      },
    }));

    expect(await hasFullMockExamAccess(), isFalse);
    source = 'trial';
    expect(await hasFullMockExamAccess(), isFalse);
    source = 'paid';
    expect(await hasFullMockExamAccess(), isTrue);
    offline = true;
    expect(await hasFullMockExamAccess(), isTrue);
    offline = false;

    source = null;
    role = 'admin';
    expect(await hasFullMockExamAccess(), isTrue);
    expect(subscriptionReads, 3);
  });
}
