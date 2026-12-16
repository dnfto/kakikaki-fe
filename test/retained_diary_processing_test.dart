import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/domain/entity/user.dart';
import 'package:kakikaki/app/service/diary_feedback_realtime_notification_service.dart';
import 'package:kakikaki/app/widget/calendar/home_calendar_widget.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/features/diary/data/source/diary_draft_store.dart';
import 'package:kakikaki/features/diary/domain/model/diary_draft.dart';
import 'package:kakikaki/features/diary/domain/model/diary_flow_models.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/local_diary_feedback.dart';
import 'package:kakikaki/features/diary/domain/model/shared_diary.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/domain/usecase/get_diary_feedback_usecase.dart';
import 'package:kakikaki/features/diary/presentation/bloc/list/diary_list_bloc.dart';
import 'package:kakikaki/features/diary/presentation/bloc/processing/diary_processing_bloc.dart';
import 'package:kakikaki/features/diary/presentation/bloc/processing/retained_diary_job.dart';
import 'package:kakikaki/features/diary/presentation/page/diary_list_page.dart';
import 'package:kakikaki/features/diary/presentation/page/diary_processing_page.dart';
import 'package:kakikaki/features/home/presentation/bloc/home_bloc.dart';
import 'package:kakikaki/features/home/presentation/page/home_page.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late _Diaries repository;
  late HomeBloc home;
  late _Global global;
  late GoRouter router;
  const bridge = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
  final jobs = RetainedDiaryProcessing.instance;
  final l10n = lookupAppLocalizations(const Locale('ko'));

  Future<void> openHome(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(430, 960);
    addTearDown(tester.view.reset);
    expect(RetainedDiaryProcessing.isSupported, isTrue);
    repository = _Diaries();
    home = HomeBloc(repository, _Feedback());
    global = _Global();
    addTearDown(global.changes.close);
    getIt.registerSingleton<GlobalBloc>(global);
    getIt.registerSingleton<DiaryRepository>(repository);
    getIt.registerSingleton<HomeBloc>(home);
    getIt.registerFactory<DiaryListBloc>(
        () => DiaryListBloc(_Feedback(), repository));
    getIt.registerFactory<DiaryProcessingBloc>(
      () => DiaryProcessingBloc(repository, _Feedback()),
    );
    addTearDown(() async {
      await getIt.unregister<DiaryProcessingBloc>();
      await getIt.unregister<DiaryListBloc>();
      await getIt.unregister<DiaryRepository>();
      await getIt.unregister<HomeBloc>();
      await getIt.unregister<GlobalBloc>();
      await home.close();
    });

    router = GoRouter(initialLocation: '/home', routes: [
      GoRoute(path: '/home', builder: (_, __) => const HomePage()),
      GoRoute(path: '/my/diaries', builder: (_, __) => const DiaryListPage()),
      GoRoute(
        path: '/diary/processing',
        builder: (_, state) {
          final job = state.extra! as RetainedDiaryJob;
          return DiaryProcessingPage(
              payload: job.payload,
              retainedBloc: job.bloc,
              fromStatusCard: state.uri.queryParameters['watch'] == 'true');
        },
      ),
    ]);
    addTearDown(router.dispose);
    final messenger = GlobalKey<ScaffoldMessengerState>();
    final notifications = DiaryFeedbackRealtimeNotificationService.instance;
    notifications.start(messengerKey: messenger);
    addTearDown(notifications.stop);
    await tester.pumpWidget(MaterialApp.router(
      scaffoldMessengerKey: messenger,
      locale: const Locale('ko'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ));

    await tester.pumpAndSettle();
  }

  // An indeterminate indicator keeps scheduling frames while a job runs.
  Future<void> advance(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
  }

  testWidgets(
      'one device job follows the user between Home, list and waiting screen',
      (tester) async {
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    final result = Completer<Map<String, Object?>>();
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(bridge,
        (call) async {
      calls.add(call);
      return switch (call.method) {
        'startDiaryBackgroundTask' => true,
        'correct' => result.future,
        'finishDiaryBackgroundTask' => null,
        _ => throw MissingPluginException(),
      };
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(bridge, null));

    final payload = DiaryWritePayload(
      date: DateUtils.dateOnly(DateTime.now()),
      diaryId: ios ? 'diary' : null,
      content: '昨日は本が読みました。',
      topic: '',
      useLocalAi: true,
    );
    await openHome(tester);
    if (ios) {
      repository.row = DiaryListItem(
          id: 'diary',
          createdAt: payload.date,
          content: '編集前',
          feedbackStatus: 'completed');
    }
    await DiaryDraftStore.instance.save(
        'member',
        DiaryDraft(
          id: DiaryDraftStore.idFor(payload.date, payload.diaryId),
          date: payload.date,
          diaryId: payload.diaryId,
          content: payload.content,
          savedAt: DateTime.now(),
        ));
    home.add(const HomeEvent.refreshDiary());
    await tester.pumpAndSettle();
    final job = jobs.start('member', payload);
    expect(jobs.forUser('other-account'), isNull);
    router.push('/diary/processing', extra: job);
    await advance(tester);
    final starts =
        calls.where((call) => call.method == 'startDiaryBackgroundTask');
    expect(starts, hasLength(ios ? 1 : 0));
    final id = ios ? starts.single.arguments['id'] : null;
    expect(
        calls
            .singleWhere((call) => call.method == 'correct')
            .arguments['backgroundTaskId'],
        id);
    expect(job.bloc.state.hasSystemBackgroundTask, ios);
    if (!ios) {
      expect(find.textContaining('홈이나 앱 내 다른 화면으로 이동해도'), findsOneWidget);
    }

    await tester.tap(find.text('홈화면으로 돌아가기'));
    await advance(tester);
    expect(find.byType(DiaryProcessingPage), findsNothing);
    expect(job.bloc.isClosed, isFalse);
    final progress = find.text(l10n.diary_card_status_analyzing);
    expect(progress, findsOneWidget);
    expect(find.text(payload.content), findsOneWidget);
    expect(find.text('編集前'), findsNothing);
    expect(find.text(l10n.home_diary_write_button), findsNothing);
    expect(find.text(l10n.home_drafts), findsNothing);
    expect((await DiaryDraftStore.instance.load('member')).single.content,
        payload.content);
    expect(
        tester
            .widget<HomeCalendarWidget>(find.byType(HomeCalendarWidget))
            .writtenDates,
        contains(payload.date));
    home.add(
        HomeEvent.dateChanged(payload.date.subtract(const Duration(days: 1))));
    await advance(tester);
    expect(progress, findsNothing);
    expect(find.text(payload.content), findsNothing);
    home.add(HomeEvent.dateChanged(payload.date));
    await advance(tester);
    await tester.tap(progress);
    await tester.tap(progress);
    await advance(tester);
    expect(
        tester
            .widget<DiaryProcessingPage>(find.byType(DiaryProcessingPage))
            .retainedBloc,
        same(job.bloc));
    await tester.tap(find.text('홈화면으로 돌아가기'));
    await advance(tester);
    await tester.tap(find.text(l10n.home_written_diaries));
    await advance(tester);
    expect(find.byType(DiaryListPage), findsOneWidget);
    expect(progress, findsOneWidget);
    expect(find.text('編集前'), findsNothing);
    await tester.tap(progress);
    await advance(tester);
    expect(
        tester
            .widget<DiaryProcessingPage>(find.byType(DiaryProcessingPage))
            .retainedBloc,
        same(job.bloc));
    await tester.binding.handlePopRoute();
    await advance(tester);
    expect(find.byType(DiaryListPage), findsOneWidget);
    expect(repository.saves, 0);

    result.complete({
      'corrected': '昨日は本を読みました。',
      'reason': '목적어 뒤의 조사를 수정했어요.',
    });
    await tester.pumpAndSettle();
    expect(repository.saves, 1);
    expect(job.bloc.state.isDone, isTrue);
    final finishes =
        calls.where((call) => call.method == 'finishDiaryBackgroundTask');
    expect(finishes, hasLength(ios ? 1 : 0));
    if (ios) expect(finishes.single.arguments, {'id': id, 'success': true});
    expect(progress, findsNothing);
    expect(find.text(l10n.diary_card_view_feedback), findsOneWidget);
    expect(find.text(l10n.diary_feedback_realtime_completed), findsOneWidget);
    expect(await DiaryDraftStore.instance.load('member'), isEmpty);

    router.push('/diary/processing', extra: job);
    await tester.pumpAndSettle();
    expect(find.text('피드백 분석 완료!'), findsOneWidget);
    expect(calls.where((call) => call.method == 'correct'), hasLength(1));
  },
      variant: const TargetPlatformVariant(
          {TargetPlatform.iOS, TargetPlatform.android}));

  testWidgets(
      'interrupted device correction reopens locally and stays account scoped',
      (tester) async {
    final retry = Completer<Map<String, Object?>>();
    final requests = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(bridge, (call) async {
      requests.add(call.method);
      if (requests.length == 1) {
        throw PlatformException(code: 'local_ai_background_interrupted');
      }
      return retry.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(bridge, null));
    await openHome(tester);
    final payload = DiaryWritePayload(
      date: DateUtils.dateOnly(DateTime.now()),
      content: '今日も本が読みました。',
      topic: '',
      useLocalAi: true,
    );
    final job = jobs.start('member', payload);
    await tester.pumpAndSettle();
    expect(find.text(l10n.diary_feedback_realtime_failed), findsOneWidget);
    expect(find.text(l10n.diary_card_status_failed), findsOneWidget);
    await tester.tap(find.text(l10n.diary_card_status_failed));
    await tester.pumpAndSettle();
    expect(requests, ['correct'], reason: job.bloc.state.errorMessage);
    expect(
        find.text(l10n.diary_ai_local_background_interrupted), findsOneWidget);
    await tester.tap(find.text(l10n.action_confirm));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.action_retry));
    await advance(tester);
    await tester.binding.handlePopRoute();
    await advance(tester);
    expect(requests, ['correct', 'correct']);
    expect(find.text(l10n.diary_card_status_analyzing), findsOneWidget);
    expect(find.text(l10n.diary_card_status_failed), findsNothing);
    global.switchAccount('other');
    await advance(tester);
    expect(find.text(payload.content), findsNothing);
    expect(find.text(l10n.diary_card_status_analyzing), findsNothing);
    repository.currentUserId = 'other';
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    retry.complete({'corrected': '今日も本を読みました。', 'reason': '조사를 수정했어요.'});
    await tester.pumpAndSettle();
    expect(job.bloc.state.isError, isTrue);
    expect(repository.saves, 0);
    expect(find.text(l10n.diary_feedback_realtime_failed), findsNothing);
    expect(find.text(l10n.diary_feedback_realtime_completed), findsNothing);
    jobs.leaveFailedJob(job.bloc);
    expect(jobs.current.value, isNull);
  });
}

class _Global extends Fake implements GlobalBloc {
  @override
  GlobalState state =
      const GlobalState(isLoggedIn: true, user: User(id: 'member'));
  final changes = StreamController<GlobalState>.broadcast();

  void switchAccount(String id) {
    state = GlobalState(isLoggedIn: true, user: User(id: id));
    changes.add(state);
  }

  @override
  Stream<GlobalState> get stream => changes.stream;
}

class _Diaries extends Fake implements DiaryRepository {
  int saves = 0;
  DiaryListItem? row;

  @override
  Stream<DiaryListItem?> watchUpdates({String? diaryId}) =>
      const Stream.empty();
  @override
  Future<Set<DateTime>> getWrittenDates({required String userId}) async => {};
  @override
  Future<DiaryListItem?> getDiaryByDate(
          {required String userId, required DateTime date}) async =>
      DateUtils.isSameDay(row?.createdAt, date) ? row : null;
  @override
  Future<List<DiaryListItem>> getDiaries({required String userId}) async =>
      [if (row != null) row!];
  @override
  Future<List<SharedDiary>> getSharedDiaries(
          {SharedDiary? before, int? limit}) async =>
      [];

  @override
  String currentUserId = 'member';

  @override
  Future<String> saveLocalFeedback(
    DiaryWritePayload payload,
    LocalDiaryFeedback feedback, {
    required String languageCode,
    required String requestId,
  }) async {
    saves++;
    row = DiaryListItem(
        id: 'diary',
        createdAt: payload.date,
        content: payload.content,
        correctedContent: feedback.corrected,
        feedbackStatus: 'completed');
    return 'diary';
  }
}

class _Feedback extends Fake implements GetDiaryFeedbackUseCase {
  @override
  Future<FeedbackProcessResponse> call(String diaryId) async =>
      FeedbackProcessResponse(
        status: FeedbackProcessStatus.completed,
        result: DiaryFeedbackResult(
          diaryId: diaryId,
          date: DateTime(2026, 12, 3),
          originalText: '昨日は本が読みました。',
          correctedText: '昨日は本を読みました。',
          spellingFeedback: const [],
          recommendations: const [],
        ),
      );
}
