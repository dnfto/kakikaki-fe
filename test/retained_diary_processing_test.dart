import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/features/diary/domain/model/diary_flow_models.dart';
import 'package:kakikaki/features/diary/domain/model/local_diary_feedback.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/domain/usecase/get_diary_feedback_usecase.dart';
import 'package:kakikaki/features/diary/presentation/bloc/processing/diary_processing_bloc.dart';
import 'package:kakikaki/features/diary/presentation/bloc/processing/retained_diary_job.dart';
import 'package:kakikaki/features/diary/presentation/page/diary_processing_page.dart';
import 'package:kakikaki/features/home/presentation/bloc/home_bloc.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('iOS correction and save outlive the waiting route',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final repository = _Diaries();
    getIt.registerSingleton<GlobalBloc>(_Global());
    getIt.registerSingleton<HomeBloc>(_Home());
    getIt.registerFactory<DiaryProcessingBloc>(
      () => DiaryProcessingBloc(repository, _Feedback()),
    );
    addTearDown(() async {
      await getIt.unregister<DiaryProcessingBloc>();
      await getIt.unregister<HomeBloc>();
      await getIt.unregister<GlobalBloc>();
    });

    final result = Completer<Map<String, Object?>>();
    final calls = <MethodCall>[];
    const bridge = MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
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

    final jobs = RetainedDiaryProcessing.instance;
    final payload = DiaryWritePayload(
      date: DateTime(2026, 12, 3),
      content: '昨日は本が読みました。',
      topic: '',
      useLocalAi: true,
    );
    final router = GoRouter(initialLocation: '/home', routes: [
      GoRoute(
        path: '/home',
        builder: (context, _) => Scaffold(
          body: TextButton(
            onPressed: () {
              final job =
                  jobs.forUser('member') ?? jobs.start('member', payload);
              context.push('/wait', extra: job);
            },
            child: const Text('Open correction'),
          ),
        ),
      ),
      GoRoute(
        path: '/wait',
        builder: (_, state) {
          final job = state.extra! as RetainedDiaryJob;
          return DiaryProcessingPage(
              payload: job.payload, retainedBloc: job.bloc);
        },
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      locale: const Locale('ko'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ));

    await tester.tap(find.text('Open correction'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final job = jobs.forUser('member')!;
    final id = calls
        .singleWhere((call) => call.method == 'startDiaryBackgroundTask')
        .arguments['id'];
    expect(
        calls
            .singleWhere((call) => call.method == 'correct')
            .arguments['backgroundTaskId'],
        id);
    expect(job.bloc.state.hasSystemBackgroundTask, isTrue);

    await tester.tap(find.text('홈화면으로 돌아가기'));
    await tester.pumpAndSettle();
    expect(find.byType(DiaryProcessingPage), findsNothing);
    expect(job.bloc.isClosed, isFalse);

    result.complete({
      'corrected': '昨日は本を読みました。',
      'reason': '목적어 뒤의 조사를 수정했어요.',
    });
    await tester.pumpAndSettle();
    expect(repository.saves, 1);
    expect(job.bloc.state.isDone, isTrue);
    expect(
        calls
            .singleWhere((call) => call.method == 'finishDiaryBackgroundTask')
            .arguments,
        {'id': id, 'success': true});

    await tester.tap(find.text('Open correction'));
    await tester.pumpAndSettle();
    expect(find.text('피드백 분석 완료!'), findsOneWidget);
    expect(calls.where((call) => call.method == 'correct'), hasLength(1));
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
}

class _Global extends Fake implements GlobalBloc {
  @override
  GlobalState get state => const GlobalState();
}

class _Home extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

class _Diaries extends Fake implements DiaryRepository {
  int saves = 0;

  @override
  String get currentUserId => 'member';

  @override
  Future<String> saveLocalFeedback(
    DiaryWritePayload payload,
    LocalDiaryFeedback feedback, {
    required String languageCode,
    required String requestId,
  }) async {
    saves++;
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
