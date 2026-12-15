import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/service/diary_feedback_realtime_notification_service.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('only notifies for a tracked diary feedback transition',
      (tester) async {
    const owner = '00000000-0000-0000-0000-000000000001';
    const nextOwner = '00000000-0000-0000-0000-000000000002';
    const locale = Locale('ko');
    SharedPreferences.setMockInitialValues({});
    final supabase = (await tester.runAsync(() => Supabase.initialize(
          url: 'https://example.test',
          anonKey: 'test-anon-key',
          debug: false,
          authOptions: const FlutterAuthClientOptions(
            autoRefreshToken: false,
            detectSessionInUri: false,
            localStorage: EmptyLocalStorage(),
          ),
        )))!;
    final auth = supabase.client.auth;
    Future<void> signIn(String userId) => auth.setInitialSession(jsonEncode({
          'access_token': 'test-session',
          'token_type': 'bearer',
          'user': {
            'id': userId,
            'aud': 'authenticated',
            'created_at': '2026-12-03T00:00:00Z',
          },
        }));
    await signIn(owner);
    final repository = _DiaryRepository(auth);
    getIt.registerSingleton<DiaryRepository>(repository);
    getIt.registerSingleton<GlobalBloc>(_GlobalBloc(locale));
    final service = DiaryFeedbackRealtimeNotificationService.instance;
    addTearDown(() async {
      service.stop();
      await repository.close();
      await getIt.unregister<DiaryRepository>();
      await getIt.unregister<GlobalBloc>();
      await supabase.dispose();
      SupabaseUtils.isInitialized = false;
    });

    final messengerKey = GlobalKey<ScaffoldMessengerState>();
    await tester.pumpWidget(MaterialApp(
      scaffoldMessengerKey: messengerKey,
      home: const Scaffold(body: SizedBox()),
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
    ));
    service.start(messengerKey: messengerKey);
    final l10n = lookupAppLocalizations(locale);
    final completed = find.text(l10n.diary_feedback_realtime_completed);
    final failed = find.text(l10n.diary_feedback_realtime_failed);

    DiaryListItem row(String id, String? status, {bool shared = false}) {
      return DiaryListItem(
        id: id,
        createdAt: DateTime(2026, 12, 3),
        feedbackStatus: status,
        correctedContent: status == 'completed' ? '添削済み。' : null,
        isShared: shared,
      );
    }

    final updates = repository.updatesFor(owner);
    updates.add(row('completed-before-opening', 'completed', shared: true));
    updates.add(row('completed-before-opening', 'completed', shared: false));
    updates.add(row('legacy', null));
    updates.add(row('legacy', 'completed', shared: true));
    updates.add(row('failed-before-opening', 'failed'));
    await tester.pumpAndSettle();
    expect(completed, findsNothing);
    expect(failed, findsNothing);

    // A local correction can emit both changes back-to-back in one transaction.
    updates.add(row('local', 'processing'));
    updates.add(row('local', 'completed'));
    await tester.pumpAndSettle();
    expect(completed, findsOneWidget);
    messengerKey.currentState!.removeCurrentSnackBar();
    await tester.pumpAndSettle();

    updates.add(row('local', 'completed', shared: true));
    updates.add(row('local', 'completed', shared: false));
    await tester.pumpAndSettle();
    expect(completed, findsNothing);

    updates.add(row('online', 'pending'));
    updates.add(row('another-diary', 'completed', shared: true));
    await tester.pumpAndSettle();
    expect(completed, findsNothing);

    updates.add(row('online', 'processing'));
    updates.add(row('online', 'completed'));
    await tester.pumpAndSettle();
    expect(completed, findsOneWidget);
    messengerKey.currentState!.removeCurrentSnackBar();
    await tester.pumpAndSettle();

    updates.add(row('local', 'pending'));
    updates.add(row('local', 'failed'));
    await tester.pumpAndSettle();
    expect(failed, findsOneWidget);
    messengerKey.currentState!.removeCurrentSnackBar();
    await tester.pumpAndSettle();
    updates.add(row('local', 'failed'));
    await tester.pumpAndSettle();
    expect(failed, findsNothing);

    updates.add(row('reconnect', 'processing'));
    updates.add(null);
    updates.add(row('reconnect', 'completed', shared: true));
    await tester.pumpAndSettle();
    expect(completed, findsNothing);

    repository.processingIds = (_) async => {'active-after-reconnect'};
    updates.add(null);
    await tester.pumpAndSettle();
    updates.add(row('active-after-reconnect', 'completed'));
    await tester.pumpAndSettle();
    expect(completed, findsOneWidget);
    messengerKey.currentState!.removeCurrentSnackBar();
    await tester.pumpAndSettle();

    final staleSnapshot = Completer<Set<String>>();
    repository.processingIds = (_) => staleSnapshot.future;
    updates.add(null);
    await tester.pumpAndSettle();
    updates.add(row('stale-snapshot', 'completed'));
    await tester.pumpAndSettle();
    staleSnapshot.complete({'stale-snapshot'});
    await tester.pumpAndSettle();
    updates.add(row('stale-snapshot', 'completed', shared: true));
    await tester.pumpAndSettle();
    expect(completed, findsNothing);

    updates.add(row('before-account-change', 'processing'));
    await tester.pumpAndSettle();
    await signIn(nextOwner);
    await tester.pumpAndSettle();
    updates.add(row('before-account-change', 'completed'));
    repository
        .updatesFor(nextOwner)
        .add(row('before-account-change', 'completed', shared: true));
    await tester.pumpAndSettle();
    expect(completed, findsNothing);
  });
}

class _DiaryRepository extends Fake implements DiaryRepository {
  _DiaryRepository(this.auth);

  final GoTrueClient auth;
  final _updates = <String, StreamController<DiaryListItem?>>{};
  Future<Set<String>> Function(String userId) processingIds = (_) async => {};

  StreamController<DiaryListItem?> updatesFor(String userId) =>
      _updates.putIfAbsent(userId, StreamController<DiaryListItem?>.broadcast);

  Future<void> close() async {
    await Future.wait(_updates.values.map((controller) => controller.close()));
  }

  @override
  String? get currentUserId => auth.currentUser?.id;

  @override
  Future<Set<String>> getProcessingDiaryIds({required String userId}) =>
      processingIds(userId);

  @override
  Stream<DiaryListItem?> watchUpdates({String? diaryId}) =>
      updatesFor(currentUserId!).stream;
}

class _GlobalBloc extends Fake implements GlobalBloc {
  _GlobalBloc(Locale locale)
      : state = GlobalState(languageCode: locale.languageCode);

  @override
  final GlobalState state;
}
