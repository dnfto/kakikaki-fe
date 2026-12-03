import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/vocabulary/data/source/vocabulary_list_remote_data_source.dart';
import 'package:kakikaki/features/vocabulary/domain/enum/vocabulary_type.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('loads and searches the active account bookmarks across folders',
      () async {
    const account = '00000000-0000-0000-0000-000000000001';
    const other = '00000000-0000-0000-0000-000000000002';
    var disconnected = false;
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
        if (disconnected) throw http.ClientException('Offline test device');
        final Object data;
        switch (request.url.path) {
          case '/rest/v1/user_recommendations':
            expect(request.url.queryParameters['user_id'], 'eq.$account');
            expect(request.url.queryParameters['is_bookmarked'], 'eq.true');
            data = request.url.queryParameters['offset'] == '0'
                ? List.filled(250, {'word_id': 10})
                : [
                    {'grammar_id': 20},
                  ];
          case '/rest/v1/vocabulary':
            data = [
              {
                'id': 10,
                'word': '珈琲',
                'reading': 'こーひー',
                'meanings': '커피',
              }
            ];
          case '/rest/v1/grammar':
            data = [
              {
                'id': 20,
                'title': '〜ながら',
                'reading': 'ながら',
                'meaning': '하면서',
              }
            ];
          case '/rest/v1/study_items':
            data = request.url.queryParameters['type'] == 'eq.word'
                ? [
                    {'id': 'coffee', 'word': '珈琲', 'folder_id': 'first'}
                  ]
                : [
                    {'id': 'while', 'word': '〜ながら', 'folder_id': 'second'}
                  ];
          default:
            fail('Unexpected request path ${request.url.path}');
        }
        return http.Response(
          jsonEncode(data),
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
    String session(String user) => jsonEncode({
          'access_token': 'token',
          'token_type': 'bearer',
          'user': {
            'id': user,
            'aud': 'authenticated',
            'created_at': '2026-12-03T00:00:00Z',
          },
        });
    await supabase.client.auth.setInitialSession(session(account));

    const dataSource = VocabularyListRemoteDataSource();
    final entries = await dataSource.fetchBookmarkedEntries();
    expect(entries.map((entry) => entry.folderId), ['first', 'second']);
    expect(entries.last.type, VocabularyType.grammar);
    for (final query in ['珈琲', ' コーヒー ', '커피']) {
      expect(
          entries.where((entry) => entry.matchesSearchQuery(query)).single.id,
          10);
    }
    expect(entries.where((entry) => entry.matchesSearchQuery('하면서')).single.id,
        20);

    disconnected = true;
    expect(await dataSource.fetchBookmarkedEntries(), entries);
    expect(VocabularyListRemoteDataSource.cachedBookmarksFor(account), entries);

    await supabase.client.auth.setInitialSession(session(other));
    expect(VocabularyListRemoteDataSource.cachedBookmarksFor(account), isNull);
    await expectLater(dataSource.fetchBookmarkedEntries(),
        throwsA(isA<http.ClientException>()));

    await supabase.client.auth.setInitialSession(session(account));
    VocabularyListRemoteDataSource.invalidateBookmarksFor(account);
    expect(VocabularyListRemoteDataSource.cachedBookmarksFor(account), isNull);
  });
}
