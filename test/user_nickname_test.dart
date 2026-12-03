import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakikaki/app/widget/dialogue/common_dialogue.dart';
import 'package:kakikaki/features/my/data/source/user_remote_data_source.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('nickname changes require an updated profile for the signed-in user',
      () async {
    SharedPreferences.setMockInitialValues({});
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

  testWidgets('confirming exit protects changes in the nickname input dialog',
      (tester) async {
    String? savedName;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              savedName = await CommonDialogue.showInputDialogue(
                context: context,
                title: '닉네임 변경',
                hintText: '닉네임',
                initialValue: '이전 이름',
              );
            },
            child: const Text('닉네임 입력 열기'),
          ),
        ),
      ),
    ));

    final open = find.text('닉네임 입력 열기');
    final editor = find.byType(TextField);
    final confirmation = find.text('작성 내용을 버릴까요?');
    await tester.tap(open);
    await tester.pumpAndSettle();
    await tester.enterText(editor, '새 이름');
    await tester.pump();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(confirmation, findsOneWidget);
    await tester.tap(find.text('계속 작성'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(editor).controller!.text, '새 이름');

    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(confirmation, findsOneWidget);
    await tester.tap(find.text('나가기'));
    await tester.pumpAndSettle();
    expect(editor, findsNothing);
    expect(savedName, isNull);

    await tester.tap(open);
    await tester.pumpAndSettle();
    await tester.enterText(editor, '저장할 이름');
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(confirmation, findsNothing);
    expect(savedName, '저장할 이름');
  });
}
