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
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/presentation/bloc/processing/diary_processing_bloc.dart';
import 'package:kakikaki/features/diary/presentation/bloc/processing/retained_diary_job.dart';
import 'package:kakikaki/features/diary/presentation/bloc/write/diary_write_bloc.dart';
import 'package:kakikaki/features/diary/presentation/page/diary_write_page.dart';
import 'package:kakikaki/features/points/presentation/feedback_points_dialog.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;

void main() {
  testWidgets(
      'blocks input beyond 1000 code points even during IME composition',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    getIt.registerSingleton<GlobalBloc>(_GlobalBloc(const GlobalState(
      isLoggedIn: true,
      isPremium: true,
      user: User(id: 'limit-writer'),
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
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home:
          DiaryWritePage(initialDate: DateTime(2026, 12, 3), initialTopic: ''),
    ));
    await tester.pumpAndSettle();
    final field = find.byType(EditableText);
    final controller = tester.widget<EditableText>(field).controller;
    final full = '日' * 999 + '𠮷';
    await tester.enterText(field, full);
    expect(controller.text, full);
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: '$fullあ',
      composing: TextRange(start: full.length, end: full.length + 1),
      selection: TextSelection.collapsed(offset: full.length + 1),
    ));
    await tester.pump();
    expect(controller.text, full);
    await tester.enterText(field, '$full追加');
    expect(controller.text, full);
    await tester.enterText(field, '日' * 999);
    await tester.enterText(field, '日' * 999 + '月');
    expect(controller.text, '日' * 999 + '月');
  });

  testWidgets('shows a recommendation and two opt-in diary options',
      (tester) async {
    _registerLocalProcessing('diary-writer');
    FlutterSecureStorage.setMockInitialValues({});
    final bloc = DiaryWriteBloc();
    getIt.registerSingleton<GlobalBloc>(_GlobalBloc(const GlobalState(
      isLoggedIn: true,
      user: User(id: 'diary-writer'),
    )));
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
          processingArgs = (state.extra! as RetainedDiaryJob).payload.toJson();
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
    final sharing = find.widgetWithText(SwitchListTile, '일기 공개');
    expect(tester.widget<SwitchListTile>(offline).value, isTrue);
    expect(tester.widget<SwitchListTile>(sharing).value, isFalse);
    expect(find.text("0/100"), findsOneWidget);
    final vocabularyPeek = tester.getCenter(find.text('단어장 엿보기'));
    final dictionaryPeek = tester.getCenter(find.text('사전'));
    expect(dictionaryPeek.dx, greaterThan(vocabularyPeek.dx));
    expect(dictionaryPeek.dy, closeTo(vocabularyPeek.dy, 1));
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

    double editorContentHeight() {
      final scrollView = tester.widget<SingleChildScrollView>(
        find.byType(SingleChildScrollView),
      );
      return tester.getSize(find.byWidget(scrollView.child!)).height;
    }

    await tester.ensureVisible(sharing);
    final heightBeforeSharing = editorContentHeight();
    await tester.tap(sharing);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(sharing).value, isTrue);
    expect(
      find.text('첨삭이 완료되면 다른 로그인 회원이 이 일기의 피드백을 볼 수 있어요.'),
      findsNothing,
    );
    expect(editorContentHeight(), heightBeforeSharing);

    await tester.enterText(find.byType(EditableText), '今日は家で日本語を勉強しました。');
    await tester.pumpAndSettle();
    await tester.tap(find.text('기기에서 교정하기'));
    await tester.pumpAndSettle();
    expect(find.text('Processing'), findsOneWidget);
    expect(processingArgs, containsPair('useLocalAi', true));
    expect(processingArgs, containsPair('isShared', true));
  });

  testWidgets(
      'edit shows options above text and defaults to saving without feedback',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => 'available');
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final repository = _DiaryRepository();
    getIt.registerSingleton<DiaryRepository>(repository);
    getIt.registerSingleton<GlobalBloc>(_GlobalBloc(const GlobalState(
      isLoggedIn: true,
      user: User(id: 'plain-writer'),
    )));
    getIt.registerFactory<DiaryWriteBloc>(DiaryWriteBloc.new);
    addTearDown(() async {
      await getIt.unregister<DiaryRepository>();
      await getIt.unregister<DiaryWriteBloc>();
      await getIt.unregister<GlobalBloc>();
    });
    final router = GoRouter(routes: [
      GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
                body: TextButton(
                    onPressed: () => context.push('/write'),
                    child: const Text('Open')),
              )),
      GoRoute(
          path: '/write',
          builder: (_, __) => DiaryWritePage(
                initialDate: DateTime(2026, 12, 3),
                initialTopic: 'Topic',
                initialContent: '昨日の日記です。',
                diaryId: 'existing',
              )),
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
    final toggle = find.widgetWithText(SwitchListTile, '첨삭 없이 수정');
    final share = find.widgetWithText(SwitchListTile, '일기 공개');
    final offline = find.widgetWithText(SwitchListTile, '오프라인 AI 사용하기');
    final editor = find.byType(EditableText);
    expect(find.byIcon(Icons.change_circle_rounded), findsNothing);
    expect(find.text('Topic'), findsNothing);
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    expect(offline, findsNothing);
    expect(tester.getBottomLeft(toggle).dy,
        lessThan(tester.getTopLeft(share).dy + 1));
    expect(
        tester.getBottomLeft(share).dy, lessThan(tester.getTopLeft(editor).dy));
    final wasShared = tester.widget<SwitchListTile>(share).value;
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    expect(offline, findsOneWidget);
    expect(tester.getCenter(toggle).dy, lessThan(tester.getCenter(offline).dy));
    expect(tester.getCenter(offline).dy, lessThan(tester.getCenter(share).dy));
    expect(
        tester.getBottomLeft(share).dy, lessThan(tester.getTopLeft(editor).dy));
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(offline, findsNothing);
    expect(tester.widget<SwitchListTile>(share).value, wasShared);
    await tester.enterText(find.byType(EditableText), '短い文');
    await tester.pumpAndSettle();
    await tester.tap(find.text('일기 저장'));
    await tester.pumpAndSettle();
    expect(repository.savedPlain?.content, '短い文');
    expect(repository.savedPlain?.diaryId, 'existing');
    expect(find.text('Open'), findsOneWidget);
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
    await tester.tap(find.byIcon(Icons.arrow_back_ios));
    await tester.pumpAndSettle();
    expect(find.byType(DiaryWritePage), findsOneWidget);
    expect(find.text('작성 내용을 버릴까요?'), findsOneWidget);
    await tester.tap(find.text('나가기'));
    await tester.pumpAndSettle();
    expect(find.byType(DiaryWritePage), findsNothing);
    expect(find.text('Open'), findsOneWidget);
    expect((await DiaryDraftStore.instance.load('draft-writer')).single.content,
        '短い文');
  });

  testWidgets(
      'confirms leaving diary writing and editing before and after input',
      (tester) async {
    getIt.registerSingleton<GlobalBloc>(_GlobalBloc());
    getIt.registerFactory<DiaryWriteBloc>(DiaryWriteBloc.new);
    getIt.registerSingleton<DiaryRepository>(_DiaryRepository());
    addTearDown(() async {
      await getIt.unregister<DiaryRepository>();
      await getIt.unregister<DiaryWriteBloc>();
      await getIt.unregister<GlobalBloc>();
    });
    const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => 'available');
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: Column(
            children: [
              TextButton(
                onPressed: () => context.push('/write'),
                child: const Text('Write diary'),
              ),
              TextButton(
                onPressed: () => context.push('/write?id=existing'),
                child: const Text('Edit diary'),
              ),
            ],
          ),
        ),
      ),
      GoRoute(
        path: '/write',
        builder: (_, state) {
          final diaryId = state.uri.queryParameters['id'];
          return DiaryWritePage(
            initialDate: DateTime(2026, 12, 3),
            initialTopic: '',
            diaryId: diaryId,
            initialContent: diaryId == null ? '' : '昨日の日記です。',
          );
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

    final back = find.byIcon(Icons.arrow_back_ios);
    final confirmation = find.text('작성 내용을 버릴까요?');
    await tester.tap(find.text('Edit diary'));
    await tester.pumpAndSettle();
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.byType(DiaryWritePage), findsOneWidget);
    expect(confirmation, findsOneWidget);
    await tester.tap(find.text('계속 작성'));
    await tester.pumpAndSettle();
    final content = find.byType(EditableText);
    expect(tester.widget<EditableText>(content).controller.text, '昨日の日記です。');

    final sharing = find.widgetWithText(SwitchListTile, '일기 공개');
    await tester.ensureVisible(sharing);
    await tester.tap(sharing);
    await tester.pumpAndSettle();
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(confirmation, findsOneWidget);
    await tester.tap(find.text('나가기'));
    await tester.pumpAndSettle();
    expect(find.byType(DiaryWritePage), findsNothing);

    await tester.tap(find.text('Write diary'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(confirmation, findsOneWidget);
    await tester.tap(find.text('계속 작성'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(content).controller.text, isEmpty);

    await tester.enterText(content, '新しい日記を書きます。');
    await tester.pumpAndSettle();
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(confirmation, findsOneWidget);
    expect(find.text('변경한 내용은 저장되지 않습니다.'), findsOneWidget);
    await tester.tap(find.text('계속 작성'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(content).controller.text, '新しい日記を書きます。');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(confirmation, findsOneWidget);
    await tester.tap(find.text('나가기'));
    await tester.pumpAndSettle();
    expect(find.byType(DiaryWritePage), findsNothing);
  });

  testWidgets('shows the online cost and never charges for offline feedback',
      (tester) async {
    const userId = '00000000-0000-0000-0000-000000000001';
    _registerLocalProcessing(userId);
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
    var balanceChecks = 0;
    var pointBalance = 0;
    var feedbackCost = 1;
    var unlimited = false;
    await _mockPointBalance(tester, userId, () {
      balanceChecks++;
      return {
        'balance': pointBalance,
        'online_feedback_cost': unlimited ? 0 : feedbackCost,
        if (unlimited) 'has_unlimited_points': true,
      };
    });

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
          final extra = state.extra;
          processingArgs = extra is RetainedDiaryJob
              ? extra.payload.toJson()
              : jsonDecode(extra as String) as Map<String, dynamic>;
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
    final onlineSubmit =
        find.widgetWithText(CommonElevatedButton, '피드백 요청하기 🪙1');
    expect(find.text('온라인 첨삭에 1포인트를 사용해요.'), findsNothing);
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
    pointBalance = 5000;
    feedbackCost = 1000;
    router.pop();
    await tester.pumpAndSettle();

    await tester.ensureVisible(modeLabel);
    await tester.pumpAndSettle();
    await tester.tap(modeLabel);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '今日は家で日本語を勉強しました。');
    await tester.pumpAndSettle();
    expect(find.textContaining('🪙'), findsNothing);
    await tester.tap(find.text('기기에서 교정하기'));
    await tester.pumpAndSettle();
    expect(processingArgs, containsPair('useLocalAi', true));
    expect(processingArgs?['expectedOnlineFeedbackCost'], isNull);
    expect((await DiaryDraftStore.instance.load(userId)).single.content,
        '今日は家で日本語を勉強しました。');
    expect(balanceChecks, 2);
    // Verify the quote again only when requesting an online correction.

    processingArgs = null;
    router.pop();
    await tester.pumpAndSettle();
    await tester.ensureVisible(modeLabel);
    await tester.tap(modeLabel);
    await tester.pumpAndSettle();
    feedbackCost = 1200;
    await tester.tap(find.text('피드백 요청하기 🪙1,000'));
    await tester.pumpAndSettle();
    expect(processingArgs, isNull);
    expect(find.byType(CommonDialogue), findsOneWidget);

    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('피드백 요청하기 🪙1,200'));
    await tester.pumpAndSettle();
    expect(processingArgs, containsPair('expectedOnlineFeedbackCost', 1200));

    pointBalance = 0;
    unlimited = true;
    processingArgs = null;
    router.pop();
    await tester.pumpAndSettle();
    expect(find.byType(CommonDialogue), findsNothing);
    expect(find.textContaining('🪙'), findsNothing);
    await tester.tap(find.text('피드백 요청하기'));
    await tester.pumpAndSettle();
    expect(processingArgs, containsPair('expectedOnlineFeedbackCost', 0));
  });

  testWidgets('retry confirms the online cost or blocks when it is unavailable',
      (tester) async {
    const userId = '00000000-0000-0000-0000-000000000001';
    var quoteAvailable = true;
    var unlimited = false;
    await _mockPointBalance(
        tester,
        userId,
        () => quoteAvailable
            ? {
                'balance': unlimited ? 0 : 5000,
                'online_feedback_cost': unlimited ? 0 : 1500,
                if (unlimited) 'has_unlimited_points': true,
              }
            : null);
    int? confirmedCost;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              confirmedCost = await confirmOnlineFeedbackRetry(context);
            },
            child: const Text('일기 선택'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('일기 선택'));
    await tester.pumpAndSettle();
    expect(find.text('온라인 첨삭에 1500포인트를 사용해요.'), findsNothing);
    await tester.tap(find.text('재시도 🪙1,500'));
    await tester.pumpAndSettle();
    expect(confirmedCost, 1500);

    quoteAvailable = false;
    await tester.tap(find.text('일기 선택'));
    await tester.pumpAndSettle();
    expect(find.text('포인트 정보를 불러오지 못했습니다.'), findsOneWidget);
    expect(find.textContaining('재시도'), findsNothing);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(confirmedCost, isNull);

    quoteAvailable = true;
    unlimited = true;
    await tester.tap(find.text('일기 선택'));
    await tester.pumpAndSettle();
    expect(find.textContaining('🪙'), findsNothing);
    await tester.tap(find.text('재시도'));
    await tester.pumpAndSettle();
    expect(confirmedCost, 0);
  });
}

Future<void> _mockPointBalance(WidgetTester tester, String userId,
    Map<String, Object>? Function() getQuote) async {
  FlutterSecureStorage.setMockInitialValues({});
  SharedPreferences.setMockInitialValues({});
  final supabase = (await tester.runAsync(() => Supabase.initialize(
        url: 'https://example.test',
        publishableKey: 'test-anon-key',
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
              final quote = getQuote();
              if (quote == null) {
                return http.Response('{"message":"offline"}', 503,
                    request: request,
                    headers: {'content-type': 'application/json'});
              }
              data = quote;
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
      )))!;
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
}

void _registerLocalProcessing(String owner) {
  getIt.registerFactory<DiaryProcessingBloc>(() => _PendingCorrection(owner));
  addTearDown(() => getIt.unregister<DiaryProcessingBloc>());
}

class _PendingCorrection extends Fake implements DiaryProcessingBloc {
  _PendingCorrection(this.owner);
  final String owner;

  @override
  bool isCurrentUser(String userId) => owner == userId;
  @override
  void retainForLocalJob() {}
  @override
  void add(DiaryProcessingEvent event) {
    expect(event, isA<DiaryProcessingStarted>());
  }

  @override
  DiaryProcessingState get state => const DiaryProcessingState();
  @override
  Future<void> close() async {}
}

class _DiaryRepository extends Fake implements DiaryRepository {
  DiaryWritePayload? savedPlain;
  @override
  Future<String> saveWithoutFeedback(
    DiaryWritePayload payload, {
    required String languageCode,
    required String requestId,
  }) async {
    savedPlain = payload;
    return payload.diaryId ?? 'new';
  }

  @override
  Future<DiaryListItem> getDiary(String diaryId) async => DiaryListItem(
        id: diaryId,
        createdAt: DateTime(2026, 12, 3),
      );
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
