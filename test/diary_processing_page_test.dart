import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/widget/button/common_elevated_button.dart';
import 'package:kakikaki/app/widget/dialogue/common_dialogue.dart';
import 'package:kakikaki/app/widget/overlay/bubble_container.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';
import 'package:kakikaki/features/diary/domain/model/local_diary_feedback.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_recommendation_repository.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/domain/usecase/build_diary_feedback_result_usecase.dart';
import 'package:kakikaki/features/diary/domain/usecase/get_diary_feedback_usecase.dart';
import 'package:kakikaki/features/diary/presentation/bloc/processing/diary_processing_bloc.dart';
import 'package:kakikaki/features/diary/presentation/page/diary_processing_page.dart';
import 'package:kakikaki/features/diary/presentation/widgets/diary_processing_word_deck.dart';
import 'package:kakikaki/features/home/presentation/bloc/home_bloc.dart';
import 'package:kakikaki/features/points/domain/points_summary.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.test',
      publishableKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
      debug: false,
    );
  });
  tearDownAll(() => Supabase.instance.dispose());

  testWidgets('online submission reaches a complete frame without refetching',
      (tester) async {
    final updates = StreamController<DiaryListItem?>.broadcast();
    addTearDown(updates.close);
    final repository = _DiaryRepository()
      ..feedbackStatus = 'pending'
      ..diaryUpdates = updates.stream;
    await _openPage(tester, repository);
    await tester.pump();
    expect(repository.onlineRequestIds.single, hasLength(36));
    final snapshot = repository.diary('diary').copyWith(
          feedbackStatus: 'completed',
          correctedContent: _DiaryRepository.correction,
          correctionNotes: const [],
          contentFurigana: '',
          correctedContentFurigana: '',
        );
    updates.add(snapshot);
    await tester.pumpAndSettle();
    expect(repository.reads, 1);
    expect(find.text('피드백 분석 완료!'), findsOneWidget);
  });

  testWidgets(
      'a missed realtime completion and a failed read recover without resubmitting',
      (tester) async {
    final updates = StreamController<DiaryListItem?>.broadcast();
    addTearDown(updates.close);
    final repository = _DiaryRepository()
      ..feedbackStatus = 'processing'
      ..diaryUpdates = updates.stream
      ..readFailures = 1;
    await _openPage(tester, repository);
    await tester.pump();
    updates.addError(TimeoutException('Disconnected'));
    await tester.pump(const Duration(seconds: 2));
    expect(repository.reads, 2);
    expect(find.text('피드백을 완료하지 못했어요'), findsNothing);
    repository.feedbackStatus = 'completed';
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    expect(find.text('피드백 분석 완료!'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
    expect(repository.reads, 3);
    expect(repository.onlineRequests, 1);
    expect(updates.hasListener, isFalse);
  });

  testWidgets(
      'persistent read outage offers status-only retry and cannot charge twice',
      (tester) async {
    final repository = _DiaryRepository()
      ..feedbackStatus = 'completed'
      ..readFailures = 5;
    await _openPage(tester, repository);
    await tester.pump();
    for (final seconds in [2, 4, 8, 16]) {
      await tester.pump(Duration(seconds: seconds));
    }
    await tester.pumpAndSettle();
    expect(find.text('네트워크 오류'), findsOneWidget);
    expect(find.text('피드백을 완료하지 못했어요'), findsNothing);
    await tester.tap(find.text('재시도'));
    await tester.pumpAndSettle();
    expect(find.text('피드백 분석 완료!'), findsOneWidget);
    expect(repository.reads, 6);
    expect(repository.onlineRequests, 1);
    expect(repository.watchedDiaryIds, ['diary', 'diary']);
  });

  testWidgets('switching accounts while waiting cannot reveal feedback',
      (tester) async {
    final repository = _DiaryRepository()..feedbackStatus = 'processing';
    await _openPage(tester, repository);
    await tester.pump();
    repository.member = 'other';
    repository.feedbackStatus = 'completed';
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    expect(repository.reads, 1);
    expect(find.text('피드백 분석 완료!'), findsNothing);
    expect(repository.onlineRequests, 1);
  });

  testWidgets('a failed online analysis does not show the success screen',
      (tester) async {
    final repository = _DiaryRepository();
    await _openPage(tester, repository);

    await tester.pumpAndSettle();
    expect(find.text('피드백을 완료하지 못했어요'), findsOneWidget);
    expect(find.text('피드백 분석 완료!'), findsNothing);
    expect(find.text('피드백 보러가기'), findsNothing);
    expect(repository.onlineRequests, 1);
  });

  testWidgets('reopens a pending diary and follows its existing feedback',
      (tester) async {
    const diaryId = 'existing-diary';
    final updates = StreamController<DiaryListItem?>.broadcast();
    addTearDown(updates.close);
    final repository = _DiaryRepository()
      ..feedbackStatus = 'pending'
      ..diaryUpdates = updates.stream;

    await _openPage(tester, repository,
        page: const DiaryProcessingPage.watching(diaryId: diaryId));
    await tester.pump();
    expect(find.text('일기 분석 중...'), findsOneWidget);
    expect(find.text('피드백 분석 완료!'), findsNothing);
    expect(repository.watchedDiaryIds, [diaryId]);
    expect(repository.onlineRequests, 0);
    _expectWaitingFooter(tester,
        note: find.textContaining('다른 화면에 계셔도 피드백이 진행됩니다'));

    repository.feedbackStatus = 'completed';
    updates.add(repository.diary(diaryId).copyWith(
      contentFurigana: 'original',
      correctedContentFurigana: 'corrected',
      correctionNotes: const [],
    ));
    await tester.pumpAndSettle();
    expect(find.text('피드백 분석 완료!'), findsOneWidget);
    expect(find.text('피드백 보러가기'), findsOneWidget);
    expect(repository.onlineRequests, 0);
    expect(repository.reads, 1);
    expect(repository.localRequests, isEmpty);
  });

  testWidgets('shows feedback already completed before reopening the wait',
      (tester) async {
    final repository = _DiaryRepository()..feedbackStatus = 'completed';
    await _openPage(tester, repository,
        page: const DiaryProcessingPage.watching(diaryId: 'existing-diary'));

    await tester.pumpAndSettle();
    expect(find.text('피드백 분석 완료!'), findsOneWidget);
    expect(find.text('피드백 보러가기'), findsOneWidget);
    _expectCenteredLayout(
      tester,
      title: find.text('피드백 분석 완료!'),
      lastItem: find.text('오늘도 멋진 하루 기록 완료!'),
      action: find.text('피드백 보러가기'),
    );
    expect(repository.onlineRequests, 0);
    expect(repository.localRequests, isEmpty);
  });

  testWidgets('iOS offers Home and explains the available local continuation',
      (tester) async {
    final repository = _DiaryRepository();
    final retainedBloc = _WaitingDiaryProcessingBloc(repository)
      ..retainForLocalJob();
    addTearDown(retainedBloc.close);
    await _openPage(
      tester,
      repository,
      page: DiaryProcessingPage(
        payload: DiaryWritePayload(
          date: DateTime(2026, 12, 3),
          topic: '',
          content: '今日は友達を映画を見に行きました。',
          useLocalAi: true,
        ),
        retainedBloc: retainedBloc,
      ),
    );
    await tester.pump();

    final inApp = find.textContaining('홈이나 앱 내 다른 화면으로 이동해도');
    final background = find.textContaining('iOS가 허용하는 동안');
    expect(inApp, findsOneWidget);
    expect(background, findsNothing);
    _expectWaitingFooter(tester, note: inApp);

    retainedBloc.acceptSystemBackgroundTask();
    await tester.pump();
    expect(inApp, findsNothing);
    expect(background, findsOneWidget);
    _expectWaitingFooter(tester, note: background);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('retries an uncertain online submission with the same request ID',
      (tester) async {
    final repository = _DiaryRepository()..onlineSubmissionUncertain = true;
    await _openPage(tester, repository, expectedOnlineFeedbackCost: 1500);
    await tester.pumpAndSettle();
    final retry = find.text('재시도 🪙1,500');
    expect(retry, findsOneWidget);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(repository.onlineRequests, 2);
    expect(repository.onlineRequestIds.toSet(), hasLength(1));
  });

  testWidgets('shows point management when the server rejects the debit',
      (tester) async {
    final repository = _DiaryRepository()..insufficientPoints = true;
    await _openPage(tester, repository);
    await tester.pumpAndSettle();
    expect(find.text('온라인 첨삭에 필요한 포인트가 부족해요'), findsOneWidget);
    expect(find.text('포인트 관리'), findsOneWidget);
    expect(find.text('피드백 분석 완료!'), findsNothing);
  });

  testWidgets('a rejected quote returns to the previous page without retrying',
      (tester) async {
    final repository = _DiaryRepository()..rejectChangedCost = true;
    await _openPage(tester, repository, expectedOnlineFeedbackCost: 1500);
    await tester.pumpAndSettle();

    final change = find.textContaining('온라인 첨삭 비용이 바뀌었어요');
    expect(change, findsOneWidget);
    final back =
        MaterialLocalizations.of(tester.element(change)).backButtonTooltip;
    expect(find.text(back), findsOneWidget);
    expect(find.textContaining('재시도'), findsNothing);
    expect(repository.onlineRequests, 1);
  });

  for (final (code, message) in [
    (
      'local_ai_unsupported_language',
      '이 일기나 설명에 쓰인 언어를 기기 내 AI가 처리할 수 없어요.',
    ),
    (
      'local_ai_simulator_unavailable',
      '이 시뮬레이터에서 Apple Intelligence 모델을 실행하지 못했어요.',
    ),
    (
      'local_ai_background_interrupted',
      '기기 내 교정이 중단됐어요.',
    ),
  ]) {
    testWidgets('shows $code without retrying inference or saving the diary',
        (tester) async {
      final repository = _DiaryRepository()..canSave = true;
      const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var inferences = 0;
      messenger.setMockMethodCallHandler(channel, (_) async {
        inferences++;
        throw PlatformException(code: code);
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await _openPage(tester, repository, local: true);
      await tester.pumpAndSettle();
      final popup = find.byType(CommonDialogue);
      expect(find.descendant(of: popup, matching: find.textContaining(message)),
          findsOneWidget);
      await tester.tap(find.descendant(of: popup, matching: find.text('확인')));
      await tester.pumpAndSettle();
      expect(popup, findsNothing);
      expect(find.textContaining(message), findsNothing);
      expect(find.text('피드백 분석 완료!'), findsNothing);
      expect(inferences, 1);
      expect(repository.localRequests, isEmpty);
    });
  }

  testWidgets('local save retry keeps the original correction and language',
      (tester) async {
    final repository = _DiaryRepository();
    final localResponse = Completer<Map<String, dynamic>>();
    const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var inferences = 0;
    messenger.setMockMethodCallHandler(channel, (call) {
      expect(call.method, 'correct');
      expect(call.arguments['language'], 'ko');
      inferences++;
      return localResponse.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await _openPage(tester, repository,
        local: true, viewport: const Size(320, 520));
    await tester.pump();
    expect(find.text('일기 분석 중...'), findsOneWidget);
    expect(find.text('기기에서 교정하는 중…'), findsOneWidget);
    final note = find.textContaining('Gemini Nano로 교정하는 동안 앱을 화면에 띄워 주세요');
    expect(note, findsOneWidget);
    expect(find.text('홈화면으로 돌아가기'), findsNothing);
    _expectCenteredLayout(tester,
        title: find.text('일기 분석 중...'), lastItem: note);

    localResponse.complete({
      'corrected': _DiaryRepository.correction,
      'reason': List.filled(18, '조사를 수정했어요.').join('\n'),
    });
    await tester.pumpAndSettle();
    final popup = find.byType(CommonDialogue);
    expect(find.descendant(of: popup, matching: find.text('일기를 저장하지 못했어요')),
        findsOneWidget);
    expect(find.text(_DiaryRepository.correction), findsOneWidget);
    expect(find.text('피드백 분석 완료!'), findsNothing);
    expect(repository.localRequests, hasLength(1));

    await tester.tap(find.descendant(of: popup, matching: find.text('확인')));
    await tester.pumpAndSettle();
    repository.canSave = true;
    final global = getIt<GlobalBloc>() as _GlobalBloc;
    global.state = global.state.copyWith(languageCode: 'en');
    final retry = find.text('재시도');
    final retryPosition = tester.getCenter(retry);
    final scrollArea = find.byType(SingleChildScrollView);
    final correction = find.text(_DiaryRepository.correction);
    final correctionPosition = tester.getTopLeft(correction);
    await tester.dragFrom(tester.getTopLeft(scrollArea) + const Offset(2, 20),
        const Offset(0, -160));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(correction).dy, lessThan(correctionPosition.dy));
    expect(tester.getCenter(retry), retryPosition);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.text('피드백 분석 완료!'), findsOneWidget);
    expect(find.text('피드백 보러가기'), findsOneWidget);
    expect(repository.localRequests, hasLength(2));
    expect(repository.localRequests.toSet(), hasLength(1));
    expect(repository.localFeedbackLanguages, ['ko', 'ko']);
    expect(inferences, 1);
    expect(repository.onlineRequests, 0);
  });

  testWidgets('a new inference after failure uses the latest app language',
      (tester) async {
    final repository = _DiaryRepository()..canSave = true;
    const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final inferenceLanguages = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'correct');
      inferenceLanguages.add(call.arguments['language'] as String);
      if (inferenceLanguages.length == 1) {
        throw PlatformException(code: 'local_ai_unsupported_language');
      }
      return {
        'corrected': _DiaryRepository.correction,
        'reason': '助詞を修正しました。',
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await _openPage(tester, repository, local: true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    final global = getIt<GlobalBloc>() as _GlobalBloc;
    global.state = global.state.copyWith(languageCode: 'ja');
    await tester.tap(find.text('재시도'));
    await tester.pumpAndSettle();

    expect(inferenceLanguages, ['ko', 'ja']);
    expect(repository.localFeedbackLanguages, ['ja']);
    expect(find.text('피드백 분석 완료!'), findsOneWidget);
  });

  testWidgets('a correction cannot be synced under a different account',
      (tester) async {
    final repository = _DiaryRepository()..canSave = true;
    final localResponse = Completer<Map<String, dynamic>>();
    const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) => localResponse.future);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await _openPage(tester, repository, local: true);
    await tester.pump();
    repository.member = 'another-member';
    localResponse.complete({
      'corrected': _DiaryRepository.correction,
      'reason': '조사를 수정했어요.',
    });
    await tester.pumpAndSettle();

    expect(repository.localRequests, isEmpty);
    expect(
      find.descendant(
        of: find.byType(CommonDialogue),
        matching: find.text('피드백을 완료하지 못했어요'),
      ),
      findsOneWidget,
    );
    expect(find.text(_DiaryRepository.correction), findsNothing);
  });
}

void _expectWaitingFooter(WidgetTester tester, {required Finder note}) {
  final bubble =
      find.ancestor(of: note, matching: find.byType(BubbleContainer));
  final home = find.widgetWithText(CommonElevatedButton, '홈화면으로 돌아가기');
  _expectCenteredLayout(
    tester,
    title: find.text('일기 분석 중...'),
    lastItem: find.byType(DiaryProcessingWordDeck),
    action: bubble,
  );

  final bubbleBounds = tester.getRect(bubble);
  final homeBounds = tester.getRect(home);
  expect(homeBounds.top - bubbleBounds.bottom, closeTo(12, 0.01));
  expect(bubbleBounds.center.dx, closeTo(homeBounds.center.dx, 1));
}

void _expectCenteredLayout(
  WidgetTester tester, {
  required Finder title,
  required Finder lastItem,
  Finder? action,
}) {
  final viewport = tester.getRect(find.byType(SingleChildScrollView));
  final titleBounds = tester.getRect(title);
  final lastBounds = tester.getRect(lastItem);
  expect(titleBounds.center.dx, closeTo(viewport.center.dx, 1));
  expect(lastBounds.center.dx, closeTo(viewport.center.dx, 1));
  expect(titleBounds.expandToInclude(lastBounds).center.dy,
      closeTo(viewport.center.dy, 1));
  if (action != null) {
    expect(tester.getTopLeft(action).dy, greaterThan(viewport.bottom));
  }
}

Future<void> _openPage(
  WidgetTester tester,
  _DiaryRepository repository, {
  bool local = false,
  int? expectedOnlineFeedbackCost,
  DiaryProcessingPage? page,
  Size viewport = const Size(430, 900),
}) async {
  getIt.registerSingleton<GlobalBloc>(_GlobalBloc());
  getIt.registerSingleton<HomeBloc>(_HomeBloc());
  getIt.registerFactory<DiaryProcessingBloc>(() => DiaryProcessingBloc(
        repository,
        GetDiaryFeedbackUseCase(
            BuildDiaryFeedbackResultUseCase(_Recommendations()), repository),
      ));
  addTearDown(() async {
    await getIt.unregister<DiaryProcessingBloc>();
    await getIt.unregister<HomeBloc>();
    await getIt.unregister<GlobalBloc>();
  });
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = viewport;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('ko'),
    home: page ??
        DiaryProcessingPage(
          payload: DiaryWritePayload(
            date: DateTime(2026, 12, 3),
            topic: '',
            content: '今日は友達を映画を見に行きました。',
            useLocalAi: local,
            expectedOnlineFeedbackCost: expectedOnlineFeedbackCost,
          ),
        ),
  ));
}

class _GlobalBloc extends Fake implements GlobalBloc {
  @override
  GlobalState state = const GlobalState();
}

class _HomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

class _WaitingDiaryProcessingBloc extends DiaryProcessingBloc {
  _WaitingDiaryProcessingBloc(_DiaryRepository repository)
      : super(
          repository,
          GetDiaryFeedbackUseCase(
              BuildDiaryFeedbackResultUseCase(_Recommendations()), repository),
        );

  void acceptSystemBackgroundTask() {
    emit(state.copyWith(hasSystemBackgroundTask: true));
  }
}

class _DiaryRepository extends Fake implements DiaryRepository {
  static const correction = '今日は友達と映画を見に行きました。';

  int onlineRequests = 0;
  bool canSave = false;
  bool onlineSubmissionUncertain = false;
  bool insufficientPoints = false;
  bool rejectChangedCost = false;
  String member = 'member';
  String? feedbackStatus;
  Stream<DiaryListItem?> diaryUpdates = const Stream.empty();
  final watchedDiaryIds = <String?>[];
  final onlineRequestIds = <String>[];
  final localRequests = <String>[];
  final localFeedbackLanguages = <String>[];

  @override
  String get currentUserId => member;

  @override
  Future<String> submitForFeedback(
    DiaryWritePayload payload, {
    required String languageCode,
    required String requestId,
  }) async {
    onlineRequests++;
    onlineRequestIds.add(requestId);
    if (insufficientPoints) throw const InsufficientDiaryPoints();
    if (rejectChangedCost) throw const DiaryFeedbackCostChanged();
    if (onlineSubmissionUncertain) {
      onlineSubmissionUncertain = false;
      throw TimeoutException('The request may already have completed.');
    }
    return 'diary';
  }

  @override
  Future<String> saveLocalFeedback(
    DiaryWritePayload payload,
    LocalDiaryFeedback feedback, {
    required String languageCode,
    required String requestId,
  }) async {
    localRequests.add(requestId);
    localFeedbackLanguages.add(languageCode);
    if (!canSave) throw StateError('Offline');
    expect(feedback.corrected, correction);
    return 'diary';
  }

  int reads = 0;
  int readFailures = 0;
  @override
  Future<DiaryListItem> getDiary(String diaryId) async {
    reads++;
    if (readFailures > 0) {
      readFailures--;
      throw TimeoutException('Disconnected');
    }
    return diary(diaryId);
  }

  DiaryListItem diary(String diaryId) {
    final status = feedbackStatus ?? (canSave ? 'completed' : 'failed');
    return DiaryListItem(
      id: diaryId,
      content: '今日は友達を映画を見に行きました。',
      createdAt: DateTime(2026, 12, 3),
      feedbackStatus: status,
      correctedContent: status == 'completed' ? correction : null,
    );
  }

  @override
  Stream<DiaryListItem?> watchUpdates({String? diaryId}) {
    watchedDiaryIds.add(diaryId);
    return diaryUpdates;
  }
}

class _Recommendations extends Fake implements DiaryRecommendationRepository {
  @override
  Future<List<DiaryRecommendationItem>> fetchRecommendationsByDiaryId({
    required String diaryId,
    bool forOfflineFeedback = false,
  }) async =>
      [];
}
