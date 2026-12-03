import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/diary/data/source/local_ai_diagnostics.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('replays a sanitized diagnostic after reconnecting', () async {
    const owner = '00000000-0000-0000-0000-000000000001';
    const key = 'offline_ai_diagnostics.$owner';
    SharedPreferences.setMockInitialValues({});
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(LocalAiDiagnostics.channel,
        (call) async {
      expect(call.method, 'diagnosticsContext');
      return {'simulator': true, 'osMajor': 26, 'osMinor': 5};
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(LocalAiDiagnostics.channel, null));

    var online = false;
    final requests = <Map<String, dynamic>>[];
    final supabase = await Supabase.initialize(
      url: 'https://example.test',
      anonKey: 'test-key',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
      httpClient: MockClient((request) async {
        expect(request.url.path, '/rest/v1/rpc/report_local_ai_diagnostic');
        requests.add(jsonDecode(request.body) as Map<String, dynamic>);
        return online
            ? http.Response('', 204, request: request)
            : http.Response('{"message":"Temporarily unavailable"}', 503,
                request: request);
      }),
    );
    SupabaseUtils.isInitialized = true;
    addTearDown(() async {
      SupabaseUtils.isInitialized = false;
      await supabase.dispose();
    });
    await supabase.client.auth.setInitialSession(jsonEncode({
      'access_token': 'test-session',
      'token_type': 'bearer',
      'user': {
        'id': owner,
        'aud': 'authenticated',
        'created_at': '2026-12-03T00:00:00Z',
      },
    }));

    final diagnostics = LocalAiDiagnostics.instance..appBuild = 8;
    final error = PlatformException(
      code: 'local_ai_simulator_unavailable',
      message: 'sensitive raw message',
      details: {
        'sdkCode': -1,
        'underlyingCode': 1026,
        'raw': 'sensitive provider payload',
      },
    );
    await diagnostics.record(
      LocalAiDiagnosticPhase.correction,
      LocalAiDiagnosticCode.fromException(error),
      nativeError: error,
      elapsedMs: 52,
    );
    await diagnostics.flush();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList(key), hasLength(1));
    expect(prefs.getStringList(key)!.single, isNot(contains('sensitive')));

    online = true;
    await diagnostics.flush();
    expect(prefs.getStringList(key), isNull);
    expect(requests, hasLength(2));
    expect(requests.last, requests.first);
    expect(requests.last, {
      'p_event_id': isA<String>(),
      'p_platform': 'ios_simulator',
      'p_phase': 'correction',
      'p_code': 'simulator_unavailable',
      'p_sdk_code': -1,
      'p_underlying_code': 1026,
      'p_os_major': 26,
      'p_os_minor': 5,
      'p_app_build': 8,
      'p_elapsed_ms': 52,
    });
  });
}
