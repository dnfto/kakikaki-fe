import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/constants/palette.dart';
import 'package:kakikaki/app/domain/entity/user.dart';
import 'package:kakikaki/app/widget/button/common_elevated_button.dart';
import 'package:kakikaki/app/widget/dialogue/common_dialogue.dart';
import 'package:kakikaki/app/widget/overlay/common_tooltip.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/features/diary/data/source/diary_draft_store.dart';
import 'package:kakikaki/features/diary/presentation/bloc/write/diary_write_bloc.dart';
import 'package:kakikaki/features/diary/presentation/page/diary_write_page.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;

void main() {
  testWidgets('shows a recommendation and two opt-in diary options',
      (tester) async {
    final bloc = DiaryWriteBloc();
    getIt.registerSingleton<GlobalBloc>(_GlobalBloc());
    getIt.registerFactory<DiaryWriteBloc>(() => bloc);
    addTearDown(() async {
      await getIt.unregister<DiaryWriteBloc>();
      await getIt.unregister<GlobalBloc>();
    });

    const localAiChannel =
        MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(localAiChannel, (call) async {
      expect(call.method, 'availability');
      return 'available';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(localAiChannel, null));

    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(430, 900);
    addTearDown(tester.view.reset);
    Map<String, dynamic>? processingArgs;
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => DiaryWritePage(
          initialDate: DateTime(2026, 12, 3),
          initialTopic: '',
        ),
      ),
      GoRoute(
        path: '/diary/processing',
        builder: (_, state) {
          processingArgs =
              jsonDecode(state.extra as String) as Map<String, dynamic>;
          return const Scaffold(body: Text('Processing'));
        },
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
    ));
    await tester.pumpAndSettle();
    final firstTopic = bloc.state.topic;
    expect(firstTopic, isNotEmpty);
    expect(find.text(firstTopic), findsOneWidget);

    await tester.tap(find.byIcon(Icons.change_circle_rounded));
    await tester.pumpAndSettle();
    expect(bloc.state.topic, isNot(firstTopic));
    expect(find.text(bloc.state.topic), findsOneWidget);

    final offline = find.widgetWithText(SwitchListTile, '오프라인 AI 사용하기');
    final sharing = find.widgetWithText(SwitchListTile, '나의 일기 공유하기');
    expect(tester.widget<SwitchListTile>(offline).value, isTrue);
    expect(tester.widget<SwitchListTile>(sharing).value, isFalse);
    expect(find.text("0/100"), findsOneWidget);
    expect(tester.getTopLeft(sharing).dy,
        greaterThan(tester.getTopLeft(offline).dy));

    await tester.ensureVisible(offline);
    final info = find.descendant(
      of: offline,
      matching: find.byType(CommonTooltip),
    );
    await tester.tap(info);
    await tester.pump();
    final explanation = find.textContaining('지원 기기의 내장 모델이 교정합니다.');
    expect(explanation, findsOneWidget);
    expect(tester.getRect(explanation).right, lessThanOrEqualTo(430));
    expect(tester.widget<SwitchListTile>(offline).value, isTrue);
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('기기에서 일기 초안을 교정합니다.'), findsNothing);

    await tester.ensureVisible(sharing);
    await tester.tap(sharing);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(sharing).value, isTrue);
    expect(
        find.text('첨삭이 완료되면 다른 로그인 회원이 이 일기의 피드백을 볼 수 있어요.'), findsOneWidget);

    await tester.enterText(find.byType(EditableText), '今日は家で日本語を勉強しました。');
    await tester.pumpAndSettle();
    await tester.tap(find.text('기기에서 교정하기'));
    await tester.pumpAndSettle();
    expect(find.text('Processing'), findsOneWidget);
    expect(processingArgs, containsPair('useLocalAi', true));
    expect(processingArgs, containsPair('isShared', true));
  });

  testWidgets('returns home after saving and restores the draft when reopened',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    getIt.registerSingleton<GlobalBloc>(_GlobalBloc(const GlobalState(
      isLoggedIn: true,
      isPremium: true,
      user: User(id: 'draft-writer'),
    )));
    getIt.registerFactory<DiaryWriteBloc>(DiaryWriteBloc.new);
    addTearDown(() async {
      await getIt.unregister<DiaryWriteBloc>();
      await getIt.unregister<GlobalBloc>();
    });
    const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => 'available');
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final date = DateTime(2026, 12, 3);
    final router = GoRouter(initialLocation: '/home', routes: [
      GoRoute(
        path: '/home',
        builder: (context, _) => Scaffold(
          body: TextButton(
              onPressed: () => context.push('/write'),
              child: const Text('Open')),
        ),
      ),
      GoRoute(
        path: '/write',
        builder: (_, __) => DiaryWritePage(initialDate: date, initialTopic: ''),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '短い文');
    await tester.pumpAndSettle();
    final save = find.text('임시저장');
    expect(tester.getCenter(save).dx,
        lessThan(tester.getCenter(find.text('기기에서 교정하기')).dx));
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('이 기기에 일기를 임시저장했어요.'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
    expect(find.byType(DiaryWritePage), findsNothing);
    final drafts = await DiaryDraftStore.instance.load('draft-writer');
    expect(drafts.single.content, '短い文');
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        '短い文');
  });

  testWidgets('warns when points are exhausted and still submits offline',
      (tester) async {
    const userId = '00000000-0000-0000-0000-000000000001';
    FlutterSecureStorage.setMockInitialValues({});
    final bloc = DiaryWriteBloc();
    getIt.registerSingleton<GlobalBloc>(_GlobalBloc(
      const GlobalState(
          isLoggedIn: true, isPremium: true, user: User(id: userId)),
    ));
    getIt.registerFactory<DiaryWriteBloc>(() => bloc);
    addTearDown(() async {
      await getIt.unregister<DiaryWriteBloc>();
      await getIt.unregister<GlobalBloc>();
    });
    SharedPreferences.setMockInitialValues({});
    var balanceChecks = 0;
    final supabase = await Supabase.initialize(
      url: 'https://example.test',
      anonKey: 'test-anon-key',
      debug: false,
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
      httpClient: MockClient((request) async {
        final Object data;
        switch (request.url.path) {
          case '/rest/v1/rpc/get_my_points':
            balanceChecks++;
            data = {'balance': 0, 'online_feedback_cost': 1};
          case '/rest/v1/users':
            data = [
              {'trial_used': true},
            ];
          default:
            fail('Unexpected request: ${request.url.path}');
        }
        return http.Response(jsonEncode(data), 200,
            request: request, headers: {'content-type': 'application/json'});
      }),
    );
    addTearDown(supabase.dispose);
    await supabase.client.auth.setInitialSession(jsonEncode({
      'access_token': 'test-session',
      'token_type': 'bearer',
      'user': {
        'id': userId,
        'aud': 'authenticated',
        'created_at': '2026-12-03T00:00:00Z',
      },
    }));

    const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => 'available');
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(430, 900);
    addTearDown(tester.view.reset);
    Map<String, dynamic>? processingArgs;
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => DiaryWritePage(
          initialDate: DateTime(2026, 12, 3),
          initialTopic: '',
        ),
      ),
      GoRoute(
        path: '/diary/processing',
        builder: (_, state) {
          processingArgs =
              jsonDecode(state.extra as String) as Map<String, dynamic>;
          return const Scaffold(body: Text('Processing'));
        },
      ),
      GoRoute(
        path: '/my/points',
        builder: (_, __) => const Scaffold(body: Text('Test point history')),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
    ));
    await tester.pumpAndSettle();
    expect(balanceChecks, 1);
    expect(find.text('온라인 첨삭에 필요한 포인트가 부족해요'), findsOneWidget);
    final dialog = find.byType(CommonDialogue);
    expect(
        find.descendant(of: dialog, matching: find.text('확인')), findsOneWidget);
    expect(
        find.descendant(of: dialog, matching: find.text('취소')), findsNothing);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();

    final offline = find.widgetWithText(SwitchListTile, '오프라인 AI 사용하기');
    final modeLabel = find.text('오프라인 AI 사용하기');
    expect(tester.widget<SwitchListTile>(offline).onChanged, isNotNull);
    await tester.ensureVisible(modeLabel);
    await tester.pumpAndSettle();
    await tester.tap(modeLabel);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(offline).value, isFalse);
    final onlineSubmit = find.widgetWithText(CommonElevatedButton, '피드백 요청하기');
    expect(tester.widget<CommonElevatedButton>(onlineSubmit).backgroundColor,
        Palette.gray20);
    await tester.tap(onlineSubmit);
    await tester.pumpAndSettle();
    expect(find.text('포인트 관리'), findsOneWidget);
    expect(find.text('온라인 첨삭에 필요한 포인트가 부족해요'), findsOneWidget);
    expect(processingArgs, isNull);
    await tester.tap(find.text('포인트 관리'));
    await tester.pumpAndSettle();
    expect(find.text('Test point history'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();

    await tester.ensureVisible(modeLabel);
    await tester.pumpAndSettle();
    await tester.tap(modeLabel);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '今日は家で日本語を勉強しました。');
    await tester.pumpAndSettle();
    await tester.tap(find.text('기기에서 교정하기'));
    await tester.pumpAndSettle();
    expect(processingArgs, containsPair('useLocalAi', true));
    expect(balanceChecks, 2);
  });
}

class _GlobalBloc extends Fake implements GlobalBloc {
  _GlobalBloc([this.state = const GlobalState()]);

  @override
  final GlobalState state;

  @override
  Stream<GlobalState> get stream => const Stream.empty();

  @override
  void add(GlobalEvent event) {}
}
