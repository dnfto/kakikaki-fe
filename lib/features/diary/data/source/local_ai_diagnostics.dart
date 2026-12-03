import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kakikaki/core/utils/request_id.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum LocalAiDiagnosticPhase { availability, download, correction, save }

enum LocalAiDiagnosticCode {
  available('available'),
  unavailable('unavailable'),
  disabled('disabled'),
  downloadable('downloadable'),
  downloading('downloading'),
  modelNotReady('model_not_ready'),
  unsupportedDevice('unsupported_device'),
  unsupportedLanguage('unsupported_language'),
  simulatorUnavailable('simulator_unavailable'),
  inputTooLong('input_too_long'),
  busy('busy'),
  deviceLimit('device_limit'),
  rejected('rejected'),
  invalidResponse('invalid_response'),
  failed('failed'),
  timeout('timeout'),
  missingBridge('missing_bridge'),
  success('success');

  const LocalAiDiagnosticCode(this.value);
  final String value;

  static LocalAiDiagnosticCode fromWire(String? value) => values.firstWhere(
        (code) => code.value == value,
        orElse: () => failed,
      );

  static LocalAiDiagnosticCode fromException(Object error) => switch (error) {
        TimeoutException() => timeout,
        MissingPluginException() => missingBridge,
        PlatformException(code: 'local_model_not_ready') => modelNotReady,
        PlatformException(:final code) when code.startsWith('local_ai_') =>
          fromWire(code.substring('local_ai_'.length)),
        _ => failed,
      };
}

/// Queues only normalized diagnostic fields. Diary text and exception messages
/// never reach the queue. Unsent reports are scoped to their original account.
class LocalAiDiagnostics {
  LocalAiDiagnostics._();

  static final instance = LocalAiDiagnostics._();
  static const channel =
      MethodChannel('com.lingorithm.kakikaki/local-diary-ai');
  static const _queueLimit = 20;
  static const _maxAge = Duration(days: 7);

  Future<void> _writes = Future.value();
  Future<void>? _upload;
  late final _runtime = _readRuntime();
  int? appBuild;
  (String, LocalAiDiagnosticCode, DateTime)? _lastAvailability;

  Future<void> record(
    LocalAiDiagnosticPhase phase,
    LocalAiDiagnosticCode code, {
    PlatformException? nativeError,
    int? elapsedMs,
  }) async {
    final platform = _platform;
    if (platform == null || !SupabaseUtils.isInitialized) return;
    final client = SupabaseUtils.getClientOrNull();
    final owner = client?.auth.currentUser?.id;
    if (owner == null) return;

    final now = DateTime.now();
    if (phase == LocalAiDiagnosticPhase.availability) {
      final last = _lastAvailability;
      if (last != null &&
          last.$1 == owner &&
          last.$2 == code &&
          now.difference(last.$3) < const Duration(minutes: 10)) {
        return;
      }
      _lastAvailability = (owner, code, now);
    }

    final runtime = await _runtime;
    final details = nativeError?.details;
    final entry = <String, Object?>{
      'captured_at': now.millisecondsSinceEpoch,
      'p_event_id': newRequestId(),
      'p_platform': platform == 'ios' && runtime['simulator'] == true
          ? 'ios_simulator'
          : platform,
      'p_phase': phase.name,
      'p_code': code.value,
      if (_boundedInt(details is Map ? details['sdkCode'] : details)
          case final value?)
        'p_sdk_code': value,
      if (_boundedInt(details is Map ? details['underlyingCode'] : null)
          case final value?)
        'p_underlying_code': value,
      if (_boundedInt(runtime['osMajor'], min: 0, max: 100) case final value?)
        'p_os_major': value,
      if (_boundedInt(runtime['osMinor'], min: 0, max: 100) case final value?)
        'p_os_minor': value,
      if (_boundedInt(appBuild, min: 1, max: 2100000000) case final value?)
        'p_app_build': value,
      if (elapsedMs != null) 'p_elapsed_ms': elapsedMs.clamp(0, 300000),
    };
    await _write(() async {
      final prefs = await SharedPreferences.getInstance();
      final key = _queueKey(owner);
      final queue = _currentEntries(prefs, key);
      queue.add(jsonEncode(entry));
      if (queue.length > _queueLimit) {
        queue.removeRange(0, queue.length - _queueLimit);
      }
      await prefs.setStringList(key, queue);
    });
    unawaited(flush());
  }

  Future<void> flush() =>
      _upload ??= _send().whenComplete(() => _upload = null);

  Future<void> _send() async {
    if (_platform == null || !SupabaseUtils.isInitialized) return;
    final client = SupabaseUtils.getClientOrNull();
    final owner = client?.auth.currentUser?.id;
    if (client == null || owner == null) return;
    final key = _queueKey(owner);
    try {
      final prefs = await SharedPreferences.getInstance();
      await _write(() async {
        if (prefs.containsKey(key)) {
          await prefs.setStringList(key, _currentEntries(prefs, key));
        }
      });
      while (client.auth.currentUser?.id == owner) {
        final queue = prefs.getStringList(key);
        if (queue == null || queue.isEmpty) break;
        final entry = queue.first;
        final params = jsonDecode(entry) as Map<String, dynamic>;
        params.remove('captured_at');
        await client
            .rpc<void>('report_local_ai_diagnostic', params: params)
            .timeout(const Duration(seconds: 5));
        await _write(() async {
          final remaining = prefs.getStringList(key) ?? [];
          remaining.remove(entry);
          if (remaining.isEmpty) {
            await prefs.remove(key);
          } else {
            await prefs.setStringList(key, remaining);
          }
        });
      }
    } catch (_) {
      // Retry on the next app resume or diagnostic event.
    }
  }

  Future<void> _write(Future<void> Function() operation) =>
      _writes = _writes.then((_) => operation()).catchError((Object _) {});

  static List<String> _currentEntries(SharedPreferences prefs, String key) {
    final cutoff = DateTime.now().subtract(_maxAge).millisecondsSinceEpoch;
    return [
      for (final entry in prefs.getStringList(key) ?? const <String>[])
        if (_capturedAt(entry) >= cutoff) entry,
    ];
  }

  static int _capturedAt(String entry) {
    try {
      return (jsonDecode(entry) as Map<String, dynamic>)['captured_at'] as int;
    } catch (_) {
      return 0;
    }
  }

  static String _queueKey(String owner) => 'offline_ai_diagnostics.$owner';

  static int? _boundedInt(Object? value,
          {int min = -1000000, int max = 1000000}) =>
      value is int && value >= min && value <= max ? value : null;

  static String? get _platform => kIsWeb
      ? null
      : switch (defaultTargetPlatform) {
          TargetPlatform.iOS => 'ios',
          TargetPlatform.android => 'android',
          _ => null,
        };

  static Future<Map<Object?, Object?>> _readRuntime() async {
    try {
      return await channel
              .invokeMapMethod<Object?, Object?>('diagnosticsContext')
              .timeout(const Duration(seconds: 1)) ??
          const {};
    } catch (_) {
      return const {};
    }
  }
}
