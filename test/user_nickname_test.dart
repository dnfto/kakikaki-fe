import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakikaki/features/my/data/source/user_remote_data_source.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('nickname changes require an updated profile for the signed-in user',
      () async {
    const userId = '00000000-0000-0000-0000-000000000001';
    var profileExists = false;
    var metadataUpdates = 0;
    const headers = {'content-type': 'application/json'};
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/rest/v1/users':
          expect(request.method, 'PATCH');
          expect(request.url.queryParameters['id'], 'eq.$userId');
          expect(jsonDecode(request.body), {'nickname': '새 이름'});
          return profileExists
              ? http.Response(jsonEncode({'id': userId}), 200,
                  headers: headers, request: request)
              : http.Response(
                  jsonEncode({'code': 'PGRST116', 'message': 'No profile'}),
                  406,
                  headers: headers,
                  request: request,
                );
        case '/auth/v1/user':
          metadataUpdates++;
          return http.Response(
            jsonEncode({'message': 'Temporary auth update failure'}),
            400,
            headers: headers,
            request: request,
          );
        default:
          fail('Unexpected request to ${request.url.path}');
      }
    });
    final supabase = await Supabase.initialize(
      url: 'https://example.test',
      anonKey: 'test-anon-key',
      httpClient: client,
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
      debug: false,
    );
    addTearDown(supabase.dispose);
    await supabase.client.auth.setInitialSession(jsonEncode({
      'access_token': 'test-session',
      'token_type': 'bearer',
      'user': {
        'id': userId,
        'aud': 'authenticated',
        'created_at': '2026-01-01T00:00:00Z',
      },
    }));

    final dataSource = UserRemoteDataSource();
    await expectLater(
      dataSource.updateNickname(userId: userId, newNickname: '새 이름'),
      throwsA(isA<PostgrestException>()),
    );
    expect(metadataUpdates, 0);
    profileExists = true;
    await dataSource.updateNickname(userId: userId, newNickname: ' 새 이름 ');
    expect(metadataUpdates, 1);
  });
}
