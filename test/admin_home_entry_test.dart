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
  testWidgets('both Home administration buttons require the signed-in role',
      (tester) async {
    const accountId = '00000000-0000-0000-0000-000000000001';
    SharedPreferences.setMockInitialValues({});
    var isAdmin = false;
    var roleChecks = 0;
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
    final jwtPayload = base64Url.encode(utf8.encode(jsonEncode({
      'aal': 'aal2',
      'amr': [],
      'exp':
          DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
              1000,
    })));
    Future<void> signInAs(String id) =>
        supabase.client.auth.setInitialSession(jsonEncode({
          'access_token': 'e30.$jwtPayload.test',
          'token_type': 'bearer',
          'user': {
            'id': id,
            'aud': 'authenticated',
            'created_at': '2026-01-01T00:00:00Z',
          },
        }));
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
    await showHome(const ValueKey('member'));
    expect(roleChecks, 1);
    expect(members, findsNothing);
    expect(inquiries, findsNothing);

    isAdmin = true;
    await showHome(const ValueKey('admin'));
    expect(roleChecks, 2);
    expect(members, findsOneWidget);
    expect(inquiries, findsOneWidget);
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
  });
}
