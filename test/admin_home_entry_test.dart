import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakikaki/app/widget/button/common_elevated_icon_button.dart';
import 'package:kakikaki/app/widget/view/progress_indicator.dart';
import 'package:kakikaki/features/admin/presentation/admin_member_entry.dart';
import 'package:kakikaki/features/admin/presentation/admin_member_page.dart';
import 'package:kakikaki/features/diary/data/source/local_ai_diagnostics.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
      'Admin logs require MFA and save AI analysis only after confirmation',
      (tester) async {
    const accountId = '00000000-0000-0000-0000-000000000001';
    SharedPreferences.setMockInitialValues({});
    var isAdmin = false;
    var roleChecks = 0;
    var diagnosticsRequests = 0;
    var diagnosticNoteReads = 0;
    var diagnosticNoteWrites = 0;
    var analyses = 0;
    var compatibilityCalls = 0;
    final firstAnalysis = Completer<void>();
    String? noteRequestId;
    Map<String, dynamic>? savedNote;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(LocalAiDiagnostics.channel,
        (call) async {
      expect(call.arguments['language'], 'ko');
      expect(call.arguments['prompt'], contains('1026'));
      expect(call.arguments['prompt'], isNot(contains('Private diary text')));
      if (call.method == 'correct') {
        compatibilityCalls++;
        expect(call.arguments['structuredPrompt'], isNull);
        throw MissingPluginException('Native bridge details');
      }
      expect(call.method, 'analyzeDiagnostic');
      analyses++;
      if (analyses == 1) {
        await firstAnalysis.future;
        throw MissingPluginException('Native bridge details');
      }
      return {
        'likelyCause': '모델이 아직 준비되지 않았을 수 있습니다.',
        'recommendedFix': '기기의 모델 준비 상태를 확인하세요.',
      };
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(LocalAiDiagnostics.channel, null));
    final supabase = (await tester.runAsync(() => Supabase.initialize(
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
        if (request.url.path ==
            '/rest/v1/rpc/admin_list_local_ai_diagnostic_notes') {
          expect(jsonDecode(request.body), {
            'p_diagnostic_id': 50,
            'p_before_id': null,
          });
          diagnosticNoteReads++;
          body = jsonEncode([if (savedNote != null) savedNote]);
        }
        if (request.url.path ==
            '/rest/v1/rpc/admin_add_local_ai_diagnostic_note') {
          final params = jsonDecode(request.body) as Map<String, dynamic>;
          diagnosticNoteWrites++;
          noteRequestId ??= params['p_request_id'] as String;
          expect(params, {
            'p_diagnostic_id': 50,
            'p_likely_cause': '모델이 아직 준비되지 않았을 수 있습니다.',
            'p_recommended_fix': '기기의 모델 준비 상태를 확인하세요.',
            'p_request_id': noteRequestId,
          });
          if (diagnosticNoteWrites == 1) {
            return http.Response('{"message":"Temporary failure"}', 503,
                headers: {'content-type': 'application/json'},
                request: request);
          }
          savedNote = {
            'id': 7,
            'created_at': '2026-12-03T01:10:00Z',
            'likely_cause': params['p_likely_cause'],
            'recommended_fix': params['p_recommended_fix'],
          };
          body = jsonEncode(savedNote);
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
    )))!;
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
          key: entryKey,
          floatingActionButton: const AdminMemberEntry(),
        ),
      ));
      await tester.pumpAndSettle();
    }

    final adminMenu = find.byTooltip('관리자 메뉴');
    final members = find.text('회원 선택');
    final inquiries = find.text('문의 확인하기');
    final diagnostics = find.text('기기 AI 진단 로그');

    Future<void> openAdminMenu() async {
      await tester.tap(adminMenu);
      await tester.pumpAndSettle();
    }

    await showHome(const ValueKey('member'));
    expect(roleChecks, 1);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(members, findsNothing);
    expect(inquiries, findsNothing);
    expect(diagnostics, findsNothing);

    isAdmin = true;
    await showHome(const ValueKey('admin'));
    expect(roleChecks, 2);
    expect(adminMenu, findsOneWidget);
    expect(
        find.widgetWithIcon(FloatingActionButton, Icons.add), findsOneWidget);
    expect(members, findsNothing);
    expect(inquiries, findsNothing);
    expect(diagnostics, findsNothing);

    await openAdminMenu();
    expect(members, findsOneWidget);
    expect(inquiries, findsOneWidget);
    expect(diagnostics, findsOneWidget);
    for (final (label, emoji) in [
      ('회원 선택', '👥'),
      ('문의 확인하기', '💬'),
      ('기기 AI 진단 로그', '🤖'),
    ]) {
      expect(
        find.descendant(
          of: find.widgetWithText(MenuItemButton, label),
          matching: find.text(emoji),
        ),
        findsOneWidget,
      );
    }
    expect(
        tester.getCenter(members).dy, lessThan(tester.getCenter(inquiries).dy));

    await signInAs('00000000-0000-0000-0000-000000000002');
    await tester.pumpAndSettle();
    if (inquiries.evaluate().isNotEmpty) {
      await tester.tap(inquiries);
      await tester.pumpAndSettle();
    }
    expect(find.byType(AdminMemberPage), findsNothing);
    expect(inquiries, findsNothing);

    await signInAs(accountId);
    await tester.pumpAndSettle();
    await openAdminMenu();
    await tester.tap(inquiries);
    await tester.pumpAndSettle();
    final page = tester.widget<AdminMemberPage>(find.byType(AdminMemberPage));
    expect(page.showInquiries, isTrue);
    expect(page.client, same(supabase.client));

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await openAdminMenu();
    await tester.tap(diagnostics);
    await tester.pumpAndSettle();
    expect(diagnosticsRequests, 1);
    expect(find.text('Backend diagnostics detail'), findsNothing);
    await tester.tap(find.text('재시도'));
    await tester.pumpAndSettle();
    expect(diagnosticsRequests, 2);
    expect(find.text('iOS Simulator · 일기 첨삭'), findsOneWidget);
    expect(find.textContaining('SDK -1 · 하위 코드 1026'), findsNothing);
    expect(find.text('Private diary text'), findsNothing);

    await tester.tap(find.text('iOS Simulator · 일기 첨삭'));
    await tester.pumpAndSettle();
    expect(find.text('진단 로그 상세'), findsOneWidget);
    expect(find.textContaining('SDK -1 · 하위 코드 1026'), findsNothing);
    expect(diagnosticNoteReads, 0);

    await tester.tap(find.text('오류 내용'));
    await tester.pumpAndSettle();
    expect(find.textContaining('SDK -1 · 하위 코드 1026'), findsOneWidget);
    await tester.tap(find.text('메모'));
    await tester.pumpAndSettle();
    expect(find.text('아직 추가된 메모가 없습니다.'), findsOneWidget);
    expect(find.textContaining('SDK -1 · 하위 코드 1026'), findsOneWidget);
    await tester.tap(find.text('메모'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('내장 AI로 분석'));
    await tester.pump();
    final loading = find.widgetWithText(CommonElevatedIconButton, '분석 중…');
    expect(tester.widget<CommonElevatedIconButton>(loading).isLoading, isTrue);
    final spinner = find.descendant(
        of: loading, matching: find.byType(DefaultCircularProgressIndicator));
    expect(tester.widget<DefaultCircularProgressIndicator>(spinner).color,
        Theme.of(tester.element(spinner)).colorScheme.onSurface);
    firstAnalysis.complete();
    await tester.pumpAndSettle();
    expect(compatibilityCalls, 1);
    expect(find.textContaining('앱을 최신 버전으로 업데이트한 뒤'), findsOneWidget);
    expect(find.text('Native bridge details'), findsNothing);
    expect(find.text('메모에 추가'), findsNothing);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('내장 AI로 분석'));
    await tester.pumpAndSettle();
    expect(find.text('예상 원인'), findsOneWidget);
    expect(find.text('해결 방법'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(diagnosticNoteWrites, 0);

    await tester.tap(find.text('내장 AI로 분석'));
    await tester.pumpAndSettle();
    expect(analyses, 3);
    await tester.tap(find.text('메모에 추가'));
    await tester.pumpAndSettle();
    expect(find.text('메모를 저장하지 못했습니다. 다시 시도해 주세요.'), findsOneWidget);
    await tester.tap(find.text('메모에 추가'));
    await tester.pumpAndSettle();
    expect(diagnosticNoteWrites, 2);
    expect(find.text('모델이 아직 준비되지 않았을 수 있습니다.'), findsOneWidget);

    await tester.tap(find.text('오류 내용'));
    await tester.pumpAndSettle();
    expect(find.textContaining('SDK -1 · 하위 코드 1026'), findsNothing);
    expect(find.text('모델이 아직 준비되지 않았을 수 있습니다.'), findsOneWidget);
    await tester.tap(find.text('메모'));
    await tester.pumpAndSettle();
    expect(find.text('모델이 아직 준비되지 않았을 수 있습니다.'), findsNothing);

    await signInAs(accountId, aal: 'aal1');
    await tester.pumpAndSettle();
    expect(find.text('iOS Simulator · 일기 첨삭'), findsNothing);
    expect(find.text('내장 AI로 분석'), findsNothing);
  });

  testWidgets('admin verification stays open until cancelled or verified',
      (tester) async {
    const createdAt = '2026-01-01T00:00:00Z';
    final expiresAt =
        DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
            1000;
    String accessToken(String level) {
      final payload = base64Url.encode(
          utf8.encode(jsonEncode({'aal': level, 'amr': [], 'exp': expiresAt})));
      return 'e30.$payload.test';
    }

    final session = {
      'access_token': accessToken('aal1'),
      'refresh_token': 'test-refresh-token',
      'token_type': 'bearer',
      'expires_in': 3600,
      'user': {
        'id': '00000000-0000-0000-0000-000000000001',
        'aud': 'authenticated',
        'created_at': createdAt,
        'factors': [
          {
            'id': 'verified-totp',
            'factor_type': 'totp',
            'status': 'verified',
            'created_at': createdAt,
            'updated_at': createdAt,
          },
        ],
      },
    };
    final verifiedToken = accessToken('aal2');
    final verificationCodes = <String>[];
    var memberRequests = 0;
    SharedPreferences.setMockInitialValues({});
    final supabase = (await tester.runAsync(() => Supabase.initialize(
      url: 'https://example.test',
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
      debug: false,
      httpClient: MockClient((request) async {
        final path = request.url.path;
        String? verificationCode;
        if (path == '/auth/v1/factors/verified-totp/verify') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['challenge_id'], 'challenge');
          verificationCode = body['code'] as String;
          verificationCodes.add(verificationCode);
        }
        if (path == '/rest/v1/rpc/admin_search_members') {
          memberRequests++;
          expect(request.headers['authorization'], 'Bearer $verifiedToken');
        }

        final (status, body) = switch (path) {
          '/rest/v1/users' => (
              200,
              [
                {'role': 'admin'}
              ]
            ),
          '/auth/v1/token' => (200, session),
          '/auth/v1/factors/verified-totp/challenge' => (
              200,
              {'id': 'challenge', 'expires_at': expiresAt}
            ),
          '/auth/v1/factors/verified-totp/verify'
              when verificationCode == '654321' =>
            (200, {...session, 'access_token': verifiedToken}),
          '/auth/v1/factors/verified-totp/verify' => (
              422,
              {
                'message': 'Invalid TOTP code',
                'error_code': 'mfa_verification_failed'
              }
            ),
          '/rest/v1/rpc/admin_search_members' => (
              200,
              [
                {
                  'id': '00000000-0000-0000-0000-000000000002',
                  'nickname': '인증 후 표시되는 회원',
                }
              ]
            ),
          _ => throw StateError('Unexpected request: $path'),
        };
        return http.Response(jsonEncode(body), status,
            headers: {'content-type': 'application/json'}, request: request);
      }),
    )))!;
    addTearDown(supabase.dispose);
    final client = supabase.client;
    await client.auth.setInitialSession(jsonEncode(session));

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => AdminMemberPage(client: client),
              ),
            ),
            child: const Text('관리자 페이지 열기'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('관리자 페이지 열기'));
    await tester.pumpAndSettle();

    final dialog = find.byType(Dialog);
    final title = find.descendant(of: dialog, matching: find.text('관리자 본인 인증'));
    expect(title, findsOneWidget);

    const outside = Offset(5, 5);
    final surface =
        find.descendant(of: dialog, matching: find.byType(Material)).first;
    expect(tester.getRect(surface).contains(outside), isFalse);
    await tester.tapAt(outside);
    await tester.pumpAndSettle();
    expect(title, findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(title, findsOneWidget);

    await tester.enterText(find.byType(TextFormField), '123456');
    await tester.pump();
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(verificationCodes, ['123456']);
    expect(title, findsOneWidget);
    expect(memberRequests, 0);

    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(find.byType(AdminMemberPage), findsNothing);
    expect(find.text('관리자 본인 인증'), findsNothing);
    expect(find.text('관리자 페이지 열기').hitTestable(), findsOneWidget);

    await tester.tap(find.text('관리자 페이지 열기'));
    await tester.pumpAndSettle();
    expect(title, findsOneWidget);
    expect(memberRequests, 0);

    await tester.enterText(find.byType(TextFormField), '654321');
    await tester.pump();
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(verificationCodes, ['123456', '654321']);
    expect(title, findsNothing);
    expect(find.byType(AdminMemberPage), findsOneWidget);
    expect(find.text('인증 후 표시되는 회원'), findsOneWidget);
    expect(memberRequests, 1);
  });
}
