import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakikaki/app/widget/button/common_elevated_button.dart';
import 'package:kakikaki/app/widget/input/common_text_form_field.dart';
import 'package:kakikaki/features/admin/presentation/admin_member_entry.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('administrator reviews a changed point cost before saving again',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    const accountId = '00000000-0000-0000-0000-000000000001';
    const reason = '운영 기준 반영';
    var readCount = 0;
    final writes = <Map<String, dynamic>>[];
    final supabase = (await tester.runAsync(() => Supabase.initialize(
      url: 'https://example.test',
      anonKey: 'test-anon-key',
      debug: false,
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
      httpClient: MockClient((request) async {
        http.Response respond(Object body, [int status = 200]) => http.Response(
              jsonEncode(body),
              status,
              headers: {'content-type': 'application/json'},
              request: request,
            );

        switch (request.url.path) {
          case '/rest/v1/users':
            return respond([
              {'role': 'admin'},
            ]);
          case '/rest/v1/rpc/admin_get_diary_point_costs':
            readCount++;
            return respond({
              'online_feedback_cost': readCount == 1 ? 1 : 4,
              'version': readCount,
            });
          case '/rest/v1/rpc/admin_set_online_diary_point_cost':
            writes.add(jsonDecode(request.body) as Map<String, dynamic>);
            if (writes.length == 1) {
              return respond({
                'code': 'P0001',
                'message': 'point_cost_conflict',
              }, 400);
            }
            return respond({'online_feedback_cost': 7, 'version': 3});
          default:
            fail('Unexpected request to ${request.url.path}');
        }
      }),
    )))!;
    addTearDown(supabase.dispose);

    Future<void> useSession(String level) {
      final claims = base64Url.encode(utf8.encode(jsonEncode({
        'aal': level,
        'amr': [],
        'exp': DateTime.now()
                .add(const Duration(hours: 1))
                .millisecondsSinceEpoch ~/
            1000,
      })));
      return supabase.client.auth.setInitialSession(jsonEncode({
        'access_token': 'e30.$claims.test',
        'token_type': 'bearer',
        'user': {
          'id': accountId,
          'aud': 'authenticated',
          'created_at': '2026-01-01T00:00:00Z',
        },
      }));
    }

    await useSession('aal2');
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: const Scaffold(floatingActionButton: AdminMemberEntry()),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('관리자 메뉴'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('포인트 비용 설정'));
    await tester.pumpAndSettle();
    expect(find.text('🪙 1'), findsOneWidget);

    final cost = find.widgetWithText(CommonTextFormField, '변경할 포인트 비용');
    final note = find.widgetWithText(CommonTextFormField, '변경 사유 (선택)');
    final save = find.widgetWithText(CommonElevatedButton, '비용 변경');
    await tester.enterText(cost, '1000000');
    await tester.pump();
    expect(tester.widget<CommonElevatedButton>(save).onPressed, isNull);
    expect(writes, isEmpty);

    await tester.enterText(cost, '7');
    await tester.enterText(note, reason);
    await tester.pumpAndSettle();
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(readCount, 2);
    expect(find.text('🪙 4'), findsOneWidget);
    expect(find.textContaining('최신 비용을 확인한 뒤'), findsOneWidget);
    expect(tester.widget<CommonTextFormField>(cost).controller!.text, '7');
    expect(tester.widget<CommonTextFormField>(note).controller!.text, reason);

    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(writes, [
      {'p_cost': 7, 'p_expected_version': 1, 'p_reason': reason},
      {'p_cost': 7, 'p_expected_version': 2, 'p_reason': reason},
    ]);
    expect(find.text('🪙 7'), findsOneWidget);
    expect(find.text('온라인 AI 첨삭 비용을 변경했습니다.'), findsOneWidget);

    await useSession('aal1');
    await tester.pumpAndSettle();
    expect(cost, findsNothing);
  });
}
