import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/widget/dialogue/common_dialogue.dart';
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
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
      debug: false,
    );
  });
  tearDownAll(() => Supabase.instance.dispose());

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

  testWidgets('retries an uncertain online submission with the same request ID',
      (tester) async {
    final repository = _DiaryRepository()..onlineSubmissionUncertain = true;
    await _openPage(tester, repository);
    await tester.pumpAndSettle();
    expect(find.text('재시도'), findsOneWidget);
    await tester.tap(find.text('재시도'));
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

  for (final (code, message) in [
    (
      'local_ai_unsupported_language',
      '이 일기나 설명에 쓰인 언어를 기기 내 AI가 처리할 수 없어요.',
    ),
    (
      'local_ai_simulator_unavailable',
      '이 시뮬레이터에서 Apple Intelligence 모델을 실행하지 못했어요.',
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

  testWidgets('local processing retries saving without correcting again',
      (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(320, 520);
    addTearDown(tester.view.reset);
    final repository = _DiaryRepository();
    final localResponse = Completer<Map<String, dynamic>>();
    const channel = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var inferences = 0;
    messenger.setMockMethodCallHandler(channel, (call) {
      expect(call.method, 'correct');
      inferences++;
      return localResponse.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await _openPage(tester, repository, local: true);
    await tester.pump();
    expect(find.text('일기 분석 중...'), findsOneWidget);
    expect(find.text('기기에서 교정하는 중…'), findsOneWidget);

    localResponse.complete({
      'corrected': _DiaryRepository.correction,
      'reason': '조사를 수정했어요.',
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
    await tester.ensureVisible(find.text('재시도'));
    await tester.tap(find.text('재시도'));
    await tester.pumpAndSettle();
    expect(find.text('피드백 분석 완료!'), findsOneWidget);
    expect(find.text('피드백 보러가기'), findsOneWidget);
    expect(repository.localRequests, hasLength(2));
    expect(repository.localRequests.toSet(), hasLength(1));
    expect(inferences, 1);
    expect(repository.onlineRequests, 0);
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

Future<void> _openPage(
  WidgetTester tester,
  _DiaryRepository repository, {
  bool local = false,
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
    ..physicalSize = const Size(430, 900);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('ko'),
    home: DiaryProcessingPage(
      payload: DiaryWritePayload(
        date: DateTime(2026, 12, 3),
        topic: '',
        content: '今日は友達を映画を見に行きました。',
        useLocalAi: local,
      ),
    ),
  ));
}

class _GlobalBloc extends Fake implements GlobalBloc {
  @override
  final state = const GlobalState();
}

class _HomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

class _DiaryRepository extends Fake implements DiaryRepository {
  static const correction = '今日は友達と映画を見に行きました。';

  int onlineRequests = 0;
  bool canSave = false;
  bool onlineSubmissionUncertain = false;
  bool insufficientPoints = false;
  String member = 'member';
  final onlineRequestIds = <String>[];
  final localRequests = <String>[];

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
    if (!canSave) throw StateError('Offline');
    expect(feedback.corrected, correction);
    return 'diary';
  }

  @override
  Future<DiaryListItem> getDiary(String diaryId) async => DiaryListItem(
        id: diaryId,
        content: '今日は友達を映画を見に行きました。',
        createdAt: DateTime(2026, 12, 3),
        feedbackStatus: canSave ? 'completed' : 'failed',
        correctedContent: canSave ? correction : null,
      );

  @override
  Stream<DiaryListItem?> watchUpdates({String? diaryId}) =>
      const Stream.empty();
}

class _Recommendations extends Fake implements DiaryRecommendationRepository {
  @override
  Future<List<DiaryRecommendationItem>> fetchRecommendationsByDiaryId({
    required String diaryId,
  }) async =>
      [];
}
