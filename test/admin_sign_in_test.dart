import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/app/widget/button/common_elevated_button.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/features/admin/presentation/admin_member_page.dart';
import 'package:kakikaki/features/auth/presentation/bloc/sign_in_bloc.dart';
import 'package:kakikaki/features/auth/presentation/page/sign_in_page.dart';
import 'package:kakikaki/features/auth/presentation/widget/admin_sign_in_form.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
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
  testWidgets('starts MFA check after opening member selection',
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
    expect(find.byType(CommonElevatedButton), findsOneWidget);
    await tester.tap(find.byType(CommonElevatedButton));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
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
}
