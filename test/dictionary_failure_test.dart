import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_failure.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_lookup.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a signed-in member can download published v4 and bookmark exact keys',
      () async {
    SharedPreferences.setMockInitialValues({});
    var packStatus = 'not_published';
    var saved = false;
    const entryKey = {'word': '仕事', 'reading': 'しごと', 'pos': 'noun'};
    final client = MockClient((request) async {
      expect(request.headers['authorization'], 'Bearer test-session');
      if (request.url.path == '/rest/v1/rpc/dictionary_pack_status') {
        expect(jsonDecode(request.body), {'p_version': 4});
      }
      if (request.url.path ==
          '/storage/v1/object/dictionary-packs/jp-ko-v4.sqlite') {
        expect(request.method, 'GET');
        return http.Response('', 200);
      }
      if (request.url.path == '/rest/v1/rpc/set_dictionary_bookmark') {
        final params = jsonDecode(request.body) as Map<String, dynamic>;
        expect(params['p_word'], entryKey['word']);
        expect(params['p_reading'], entryKey['reading']);
        expect(params['p_pos'], entryKey['pos']);
        expect(params.containsKey('p_diary_id'), isFalse);
        saved = params['p_bookmarked'] as bool;
      }
      final result = switch (request.url.path) {
        '/rest/v1/rpc/dictionary_pack_status' => packStatus,
        '/rest/v1/rpc/dictionary_bookmark_states' => [
            {...entryKey, 'is_bookmarked': saved},
          ],
        '/rest/v1/rpc/set_dictionary_bookmark' => saved,
        _ => fail('Unexpected request to ${request.url.path}'),
      };
      return http.Response(jsonEncode(result), 200,
          request: request,
          headers: {'content-type': 'application/json; charset=utf-8'});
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
        'id': '00000000-0000-0000-0000-000000000001',
        'aud': 'authenticated',
        'created_at': '2026-01-01T00:00:00Z',
      },
    }));

    final dictionary = DictionaryLookup();
    await expectLater(dictionary.offline.install(),
        throwsA(DictionaryFailure.packNotPublished));
    packStatus = 'ready';
    await expectLater(
        dictionary.offline.install(), throwsA(DictionaryFailure.invalidPack));

    final key = dictionaryBookmarkKey(entryKey);
    expect(await dictionary.bookmarks([key]), {key: false});
    expect(await dictionary.setBookmark(key, true), isTrue);
    expect(await dictionary.bookmarks([key]), {key: true});
    expect(await dictionary.setBookmark(key, false), isFalse);
  });

  test('server deployment errors, timeouts and login failures are distinct',
      () {
    const fallback = DictionaryFailure.downloadFailed;
    expect(
      DictionaryFailure.fromRequest(
        const PostgrestException(message: 'Missing RPC', code: 'PGRST202'),
        fallback: fallback,
      ),
      DictionaryFailure.serverUnavailable,
    );
    expect(
      DictionaryFailure.fromRequest(TimeoutException('Response timed out'),
          fallback: fallback),
      DictionaryFailure.connection,
    );
    expect(
      DictionaryFailure.fromRequest(
        const PostgrestException(message: 'Expired JWT', code: 'PGRST301'),
        fallback: fallback,
      ),
      DictionaryFailure.signInRequired,
    );
  });
}
