import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakikaki/app/widget/button/common_elevated_button.dart';
import 'package:kakikaki/features/admin/presentation/admin_member_entry.dart';
import 'package:kakikaki/features/admin/presentation/admin_member_page.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
      'Home administration routes require the role and logs require MFA',
      (tester) async {
    const accountId = '00000000-0000-0000-0000-000000000001';
    SharedPreferences.setMockInitialValues({});
    var isAdmin = false;
    var roleChecks = 0;
    var diagnosticsRequests = 0;
    final supabase = await Supabase.initialize(
      url: 'https://example.test',
      anonKey: 'test-anon-key',
      httpClient: MockClient((request) async {
        var body = '[]';
        if (request.url.path == '/rest/v1/users') {
          expect(request.url.queryParameters['id'], 'eq.$accountId');
          roleChecks++;
          body = jsonEncode([
            {'role': isAdmin ? 'admin' : 'user'},
          ]);
        }
        if (request.url.path ==
            '/rest/v1/rpc/admin_list_local_ai_diagnostics') {
          expect(jsonDecode(request.body), {'p_before_id': null});
          diagnosticsRequests++;
          if (diagnosticsRequests == 1) {
            return http.Response(
                '{"code":"PGRST202","message":"Backend diagnostics detail"}',
                404,
                headers: {'content-type': 'application/json'},
                request: request);
          }
          body = jsonEncode([
            {
              'id': 50,
              'recorded_at': '2026-12-03T01:00:00Z',
              'platform': 'ios_simulator',
              'phase': 'correction',
              'code': 'simulator_unavailable',
              'sdk_code': -1,
              'underlying_code': 1026,
              'os_major': 26,
              'os_minor': 5,
              'app_build': 8,
              'elapsed_ms': 120,
              'diary_content': 'Private diary text',
            },
          ]);
        }
        return http.Response(body, 200,
            headers: {'content-type': 'application/json'}, request: request);
      }),
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
      debug: false,
    );
    addTearDown(supabase.dispose);
    Future<void> signInAs(String id, {String aal = 'aal2'}) {
      final jwtPayload = base64Url.encode(utf8.encode(jsonEncode({
        'aal': aal,
        'amr': [],
        'exp': DateTime.now()
                .add(const Duration(hours: 1))
                .millisecondsSinceEpoch ~/
            1000,
      })));
      return supabase.client.auth.setInitialSession(jsonEncode({
        'access_token': 'e30.$jwtPayload.test',
        'token_type': 'bearer',
        'user': {
          'id': id,
          'aud': 'authenticated',
          'created_at': '2026-01-01T00:00:00Z',
        },
      }));
    }

    await signInAs(accountId);

    Future<void> showHome(Key entryKey) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ko'),
        home: Scaffold(
          body: AdminMemberEntry(
            key: entryKey,
            buildButton: (label, onPressed) =>
                CommonElevatedButton(text: label, onPressed: onPressed),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    final members = find.text('회원 선택');
    final inquiries = find.text('문의 확인하기');
    final diagnostics = find.text('기기 AI 진단 로그');
    await showHome(const ValueKey('member'));
    expect(roleChecks, 1);
    expect(members, findsNothing);
    expect(inquiries, findsNothing);
    expect(diagnostics, findsNothing);

    isAdmin = true;
    await showHome(const ValueKey('admin'));
    expect(roleChecks, 2);
    expect(members, findsOneWidget);
    expect(inquiries, findsOneWidget);
    expect(diagnostics, findsOneWidget);
    expect(
        tester.getCenter(members).dy, lessThan(tester.getCenter(inquiries).dy));

    await signInAs('00000000-0000-0000-0000-000000000002');
    await tester.tap(inquiries);
    await tester.pumpAndSettle();
    expect(find.byType(AdminMemberPage), findsNothing);

    await signInAs(accountId);
    await tester.tap(inquiries);
    await tester.pumpAndSettle();
    final page = tester.widget<AdminMemberPage>(find.byType(AdminMemberPage));
    expect(page.showInquiries, isTrue);
    expect(page.client, same(supabase.client));

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await tester.tap(diagnostics);
    await tester.pumpAndSettle();
    expect(diagnosticsRequests, 1);
    expect(find.text('Backend diagnostics detail'), findsNothing);
    await tester.tap(find.text('재시도'));
    await tester.pumpAndSettle();
    expect(diagnosticsRequests, 2);
    expect(find.text('iOS Simulator · 일기 첨삭'), findsOneWidget);
    expect(find.textContaining('SDK -1 · 하위 코드 1026'), findsOneWidget);
    expect(find.text('Private diary text'), findsNothing);

    await signInAs(accountId, aal: 'aal1');
    await tester.pumpAndSettle();
    expect(find.text('iOS Simulator · 일기 첨삭'), findsNothing);
  });
}
