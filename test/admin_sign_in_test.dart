import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/features/admin/presentation/admin_member_page.dart';
import 'package:kakikaki/features/auth/presentation/bloc/sign_in_bloc.dart';
import 'package:kakikaki/features/auth/presentation/page/sign_in_page.dart';
import 'package:kakikaki/features/auth/presentation/widget/admin_sign_in_form.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _AnonymousClient extends Fake implements SupabaseClient {
  @override
  final GoTrueClient auth = _AnonymousAuth();
}

class _AnonymousAuth extends Fake implements GoTrueClient {
  @override
  User? get currentUser => null;
}

void main() {
  testWidgets('member selection rejects an unauthenticated session',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => AdminMemberPage(client: _AnonymousClient()),
            )),
            child: const Text('Open member selection'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open member selection'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('관리자 권한과 본인 인증 상태를 확인해 주세요.'), findsOneWidget);
    await tester.tap(find.byTooltip('관리자 홈으로 돌아가기'));
    await tester.pumpAndSettle();
    expect(find.text('Open member selection'), findsOneWidget);
  });

  testWidgets('opens administrator sign-in by long-pressing the tagline',
      (tester) async {
    getIt.registerFactory<SignInPageBloc>(SignInPageBloc.new);
    addTearDown(() => getIt.unregister<SignInPageBloc>());
    tester.view
      ..devicePixelRatio = 1.0
      ..physicalSize = const Size(430, 900);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale('ko'),
      home: SignInPage(),
    ));
    await tester.pumpAndSettle();

    final tagline = find.text('일상 속 한국어를 일본어로');
    final dialog = find.byType(AdminSignInDialog);
    expect(find.text('관리자 로그인'), findsNothing);
    await tester.tap(tagline);
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);

    await tester.longPress(tagline);
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);

    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
  });

  testWidgets(
      'password Done submits once without overflowing on a small screen',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final signInResponse = Completer<http.Response>();
    var attempts = 0;
    final supabase = (await tester.runAsync(() => Supabase.initialize(
      url: 'https://example.test',
      anonKey: 'test-anon-key',
      debug: false,
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
      httpClient: MockClient((request) {
        expect(request.url.path, '/auth/v1/token');
        attempts++;
        return signInResponse.future;
      }),
    )))!;
    addTearDown(supabase.dispose);
    tester.view
      ..devicePixelRatio = 1.0
      ..physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showDialog<Session>(
              context: context,
              barrierDismissible: false,
              builder: (_) => const AdminSignInDialog(),
            ),
            child: const Text('Open admin login'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open admin login'));
    await tester.pumpAndSettle();
    final fields = find.byType(EditableText);
    await tester.enterText(fields.first, 'admin');
    await tester.enterText(fields.last, 'test-password');
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);
    expect(attempts, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    signInResponse.complete(http.Response(
      '{"error_code":"invalid_credentials","msg":"Invalid login credentials"}',
      400,
      headers: {'content-type': 'application/json'},
    ));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('관리자 로그인 정보와 비밀번호를 확인해 주세요.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
