import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakikaki/features/vocabulary/data/source/vocabulary_detail_remote_data_source.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('dictionary saves use the catalog snapshot and have no diary link',
      () async {
    SharedPreferences.setMockInitialValues({});
    const userId = '00000000-0000-0000-0000-000000000001';
    const diaryId = '00000000-0000-0000-0000-000000000002';
    const studyItemId = '00000000-0000-0000-0000-000000000003';
    const folderId = '00000000-0000-0000-0000-000000000004';
    bool savedFromDictionary = true;
    int diaryRequests = 0;
    bool offline = false;

    final supabase = await Supabase.initialize(
      url: 'https://example.test',
      publishableKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
      debug: false,
      httpClient: MockClient((request) async {
        final params = request.url.queryParameters;
        final Object result;
        switch (request.url.path) {
          case '/rest/v1/vocabulary':
            expect(params['id'], 'eq.42');
            result = {
              'id': 42,
              'word': '生',
              'reading': 'せい',
              'pos': ['noun'],
              'meanings': '삶',
              'examples': [
                {'jp': '生を受ける。', 'ko': '태어나다.'}
              ],
              'level': ['N3'],
            };
          case '/rest/v1/study_items':
            expect(params['user_id'], 'eq.$userId');
            expect(params['type'], 'eq.word');
            expect(params['select'], contains('dictionary_entry'));
            result = {
              'id': studyItemId,
              'folder_id': folderId,
              'dictionary_entry': savedFromDictionary
                  ? {
                      'jmdict': {'word': '生', 'reading': 'なま', 'pos': 'noun'},
                      'wiktionary': {'gloss': '날것'},
                    }
                  : null,
            };
          case '/rest/v1/dictionary_lookup_entries':
            expect(params['word'], 'eq.生');
            expect(params['pos'], 'eq.noun');
            if (offline) throw http.ClientException('offline');
            result = [
              for (final reading in ['なま', 'せい'])
                {
                  'entry': {
                    'jmdict': {'word': '生', 'reading': reading, 'pos': 'noun'},
                    'tatoeba_examples': [
                      {
                        'ja': {
                          'id': 1,
                          'text': reading == 'なま' ? '生で食べる。' : '生を受ける。',
                        },
                        'en': {
                          'text': reading == 'なま' ? 'Eat it raw.' : 'Be born.'
                        },
                      },
                    ],
                  },
                },
            ];
          case '/rest/v1/user_recommendations':
            diaryRequests++;
            expect(params['user_id'], 'eq.$userId');
            expect(params['word_id'], 'eq.42');
            expect(params['is_bookmarked'], 'eq.true');
            expect(params['diary_id'], 'not.is.null');
            result = {'diary_id': diaryId};
          default:
            fail('Unexpected request to ${request.url.path}');
        }
        return http.Response(jsonEncode(result), 200,
            request: request,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );
    addTearDown(supabase.dispose);

    final source = VocabularyDetailRemoteDataSource();
    final dictionaryDetail =
        (await source.fetchDetailById(42, userId: userId))!;
    expect(dictionaryDetail.diaryId, isNull);
    expect(dictionaryDetail.examples, hasLength(1));
    expect(dictionaryDetail.exampleJp, '生で食べる。');
    expect(dictionaryDetail.exampleEn, 'Eat it raw.');
    expect(dictionaryDetail.reading, 'なま');
    expect(dictionaryDetail.meaningTranslated, '날것');
    expect(dictionaryDetail.studyItemId, studyItemId);
    expect(dictionaryDetail.folderId, folderId);
    expect(diaryRequests, 0);

    savedFromDictionary = false;
    final diaryDetail = (await source.fetchDetailById(42, userId: userId))!;
    expect(diaryDetail.diaryId, diaryId);
    expect(diaryDetail.reading, 'せい');
    expect(diaryDetail.meaningTranslated, '삶');
    expect(diaryRequests, 1);
    expect(diaryDetail.examples, hasLength(1));
    expect(diaryDetail.exampleJp, '生を受ける。');
    expect(diaryDetail.exampleTranslated, '태어나다.');
    expect(diaryDetail.exampleEn, 'Be born.');

    offline = true;
    final fallback = (await source.fetchDetailById(42, userId: userId))!;
    expect(fallback.exampleJp, '生を受ける。');
    expect(fallback.exampleTranslated, '태어나다.');
  });
}
