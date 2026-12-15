import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakikaki/features/admin/presentation/admin_member_page.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
      'filters inquiries and keeps the reply draft during member review',
      (tester) async {
    const inquiryId = '00000000-0000-0000-0000-000000000002';
    const memberId = '00000000-0000-0000-0000-000000000003';
    const purpose = '문의 답변 확인';
    const reply = '문의하신 내용을 확인했습니다.';
    const grantReason = '포인트 문의 처리';
    final filters = <String>[];
    final updates = <bool>[];
    final pointGrantRequests = <String>[];
    var savedReply = '';
    var memberActive = true;
    var points = 18;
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
        final arguments = request.body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(request.body) as Map<String, dynamic>;
        final Object? body;
        switch (request.url.path) {
          case '/rest/v1/users':
            body = [
              {'role': 'admin'},
            ];
          case '/rest/v1/rpc/admin_list_inquiries':
            final filter = arguments['p_filter'] as String;
            filters.add(filter);
            final answered = savedReply.isNotEmpty;
            body = [
              if (filter == 'all' ||
                  (filter == 'unanswered' && !answered) ||
                  (filter == 'answered' && answered))
                {
                  'id': inquiryId,
                  'member_id': memberId,
                  'nickname': '달빛',
                  'category': 'points',
                  'has_reply': answered,
                  'recorded_at': '2026-01-01T02:00:00Z',
                },
            ];
          case '/rest/v1/rpc/admin_member_detail':
            expect(arguments, {
              'p_member': memberId,
              'p_section': 'inquiries',
              'p_item': inquiryId,
              'p_purpose': purpose,
            });
            body = {
              'title': '충전 문의',
              'category': 'points',
              'content': '확인 부탁드립니다.',
              'reply': savedReply,
            };
          case '/rest/v1/rpc/admin_member_is_active':
            expect(arguments, {'p_member': memberId, 'p_purpose': purpose});
            body = memberActive;
          case '/rest/v1/rpc/admin_set_member_active':
            expect(arguments['p_member'], memberId);
            expect(arguments['p_purpose'], purpose);
            memberActive = arguments['p_active'] as bool;
            updates.add(memberActive);
            body = null;
          case '/rest/v1/rpc/admin_get_member_points':
            expect(arguments, {'p_member': memberId, 'p_purpose': purpose});
            body = points;
          case '/rest/v1/rpc/admin_grant_member_points':
            expect(arguments['p_member'], memberId);
            expect(arguments['p_amount'], 25);
            expect(arguments['p_reason'], grantReason);
            final requestId = arguments['p_request_id'] as String;
            pointGrantRequests.add(requestId);
            if (pointGrantRequests.length == 1) {
              points += 25;
              return http.Response(
                jsonEncode({'code': 'XX000', 'message': 'lost response'}),
                500,
                headers: {'content-type': 'application/json'},
                request: request,
              );
            }
            expect(requestId, pointGrantRequests.first);
            body = points;
          case '/rest/v1/rpc/admin_member_entries':
            expect(arguments['p_member'], memberId);
            expect(arguments['p_section'], 'inquiries');
            expect(arguments['p_purpose'], purpose);
            body = [
              {
                'id': inquiryId,
                'label': 'points',
                'status': 'pending',
                'recorded_at': '2026-01-01T02:00:00Z',
              }
            ];
          case '/rest/v1/rpc/admin_reply_to_inquiry':
            expect(arguments, {
              'p_inquiry': inquiryId,
              'p_reply': reply,
              'p_purpose': purpose,
            });
            savedReply = reply;
            body = null;
          default:
            fail('Unexpected request: ${request.url.path}');
        }
        return http.Response(
          jsonEncode(body),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    )))!;
    addTearDown(supabase.dispose);
    final client = supabase.client;
    final jwtBody = base64Url.encode(utf8.encode(jsonEncode({
      'aal': 'aal2',
      'amr': [],
      'exp':
          DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
              1000,
    })));
    await client.auth.setInitialSession(jsonEncode({
      'access_token': 'e30.$jwtBody.test',
      'token_type': 'bearer',
      'user': {
        'id': '00000000-0000-0000-0000-000000000001',
        'aud': 'authenticated',
        'created_at': '2026-01-01T00:00:00Z',
      },
    }));

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: AdminMemberPage.inquiries(client: client),
    ));
    await tester.pumpAndSettle();
    final inquiry = find.textContaining('달빛 ·');
    expect(inquiry, findsOneWidget);
    await tester.tap(find.text('답변 완료'));
    await tester.pumpAndSettle();
    expect(inquiry, findsNothing);
    await tester.tap(find.text('미답변'));
    await tester.pumpAndSettle();
    expect(filters, ['all', 'answered', 'unanswered']);

    await tester.tap(inquiry);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), purpose);
    await tester.pump();
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((widget) =>
          widget is SelectableText &&
          widget.data?.contains('확인 부탁드립니다.') == true),
      findsOneWidget,
    );

    final startReply = find.text('답변하기');
    expect(startReply.hitTestable(), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    await tester.tap(startReply);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), reply);
    await tester.ensureVisible(find.text('회원 정보 보기'));
    await tester.tap(find.text('회원 정보 보기'));
    await tester.pumpAndSettle();
    expect(find.text('달빛 회원 열람 중'), findsOneWidget);
    expect(find.text('단어장'), findsOneWidget);
    expect(find.text('활성'), findsOneWidget);
    final disable = find.text('계정 비활성화');
    await tester.tap(disable);
    await tester.pumpAndSettle();
    expect(find.text('이 회원의 계정을 비활성화할까요?'), findsOneWidget);
    expect(updates, isEmpty);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(updates, isEmpty);

    await tester.tap(disable);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, '계정 비활성화'));
    await tester.pumpAndSettle();
    expect(find.text('비활성'), findsOneWidget);
    expect(updates, [false]);

    final enable = find.text('계정 활성화');
    await tester.tap(enable);
    await tester.pumpAndSettle();
    expect(find.text('이 회원의 계정을 활성화할까요?'), findsOneWidget);
    await tester.tap(find.widgetWithText(ElevatedButton, '계정 활성화'));
    await tester.pumpAndSettle();
    expect(find.text('활성'), findsOneWidget);
    expect(updates, [false, true]);

    final grantEntry = find.text('포인트 지급');
    await tester.ensureVisible(grantEntry);
    await tester.tap(grantEntry);
    await tester.pumpAndSettle();
    expect(find.text('받는 회원: 달빛'), findsOneWidget);
    expect(find.text('🪙 18'), findsOneWidget);
    final grantFields = find.descendant(
        of: find.byType(Dialog), matching: find.byType(TextFormField));
    final grant = find.widgetWithText(ElevatedButton, '포인트 지급').hitTestable();
    await tester.enterText(grantFields.first, '1000001');
    await tester.enterText(grantFields.last, grantReason);
    await tester.pump();
    expect(tester.widget<ElevatedButton>(grant).onPressed, isNull);
    await tester.enterText(grantFields.first, '25');
    await tester.pump();
    await tester.tap(grant);
    await tester.pumpAndSettle();
    expect(find.textContaining('지급 결과를 확인하지 못했어요'), findsOneWidget);
    final amountInput = find.descendant(
        of: grantFields.first, matching: find.byType(EditableText));
    expect(tester.widget<EditableText>(amountInput).readOnly, isTrue);
    await tester.tap(find.widgetWithText(ElevatedButton, '재시도'));
    await tester.pumpAndSettle();
    expect(pointGrantRequests, hasLength(2));
    expect(points, 43);
    expect(find.text('포인트를 지급했어요. 잔여 포인트 43'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('문의 내역'));
    await tester.tap(find.text('문의 내역'));
    await tester.pumpAndSettle();
    final memberInquiry = find.text('포인트').hitTestable();
    await tester.tap(memberInquiry);
    await tester.pumpAndSettle();
    expect(startReply.hitTestable(), findsOneWidget);
    await tester.tap(startReply);
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('달빛 회원 열람 중'), findsNothing);
    expect(find.text(reply), findsOneWidget);

    final submit = find.text('답변 등록');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(savedReply, reply);
    expect(
      find.byWidgetPredicate(
          (widget) => widget is SelectableText && widget.data == reply),
      findsOneWidget,
    );
    expect(submit, findsNothing);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(inquiry, findsNothing);
    expect(filters.last, 'unanswered');
    await tester.tap(find.text('답변 완료'));
    await tester.pumpAndSettle();
    expect(inquiry, findsOneWidget);
  });
}
