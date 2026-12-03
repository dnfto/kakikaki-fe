import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:kakikaki/core/utils/log_utils.dart';
import 'package:kakikaki/features/diary/data/source/local_ai_diagnostics.dart';

enum AdminDiagnosticAiFailure implements Exception {
  unavailable,
  bridgeUnavailable,
  unsupportedLanguage,
  modelNotReady,
  disabled,
  busy,
  invalidResponse,
  rejected,
  failed,
}

class AdminDiagnosticAnalysis {
  const AdminDiagnosticAnalysis({
    required this.likelyCause,
    required this.recommendedFix,
  });

  final String likelyCause;
  final String recommendedFix;
}

class AdminDiagnosticAi {
  const AdminDiagnosticAi();

  static const _timeout = Duration(seconds: 90);
  static const _recoverableCodes = {
    'local_ai_invalid_response',
    'local_ai_input_too_long',
    'local_ai_failed',
  };

  Future<AdminDiagnosticAnalysis> analyze(
    Map<String, dynamic> row, {
    required String languageCode,
  }) async {
    final locale = switch (languageCode.split(RegExp('[-_]')).first) {
      'ko' => 'ko',
      'ja' => 'ja',
      _ => 'en',
    };
    final language = switch (locale) {
      'ko' => 'Korean',
      'ja' => 'Japanese',
      _ => 'English',
    };
    final diagnostic = _diagnosticFields(row);
    final evidence = '''
Diagnostic: ${jsonEncode(diagnostic)}
${_knownContext(diagnostic['code'])}
${diagnostic['phase'] == 'save' ? _saveContext : ''}
''';
    final instructions = '''
Help an app administrator understand this on-device AI diagnostic.
Write in $language. State the likely cause as a hypothesis and give up to three
short, reversible checks or fixes. Use only the diagnostic below and known
platform behavior. Never claim to have inspected the device. If the code is
undocumented or there is not enough information, say so. Avoid links and
instructions to delete data, disable protections, or disclose personal data.
$evidence
''';
    final compactPrompt = '''
Write in $language. Explain only what this app diagnostic suggests.
Use one sentence for the possible cause and up to three safe checks.
If the evidence is insufficient, say so. Do not claim to inspect the device.
Do not suggest deleting data, disabling protections or sharing personal data.
$evidence
Return two plain text sections starting on separate lines with exactly:
CAUSE:
FIX:
''';
    final elapsed = Stopwatch()..start();

    Future<AdminDiagnosticAnalysis> request(
      String method,
      String prompt, {
      String? structuredPrompt,
    }) async {
      final remaining = _timeout - elapsed.elapsed;
      if (remaining <= Duration.zero) throw TimeoutException('AI diagnosis');
      final response =
          await LocalAiDiagnostics.channel.invokeMethod<Object>(method, {
        'language': locale,
        'prompt': prompt,
        if (structuredPrompt != null) 'structuredPrompt': structuredPrompt,
      }).timeout(remaining);
      return _readAnalysis(response, allowLabels: structuredPrompt == null);
    }

    try {
      try {
        return await request(
          'analyzeDiagnostic',
          '''
$instructions
Return only a JSON object with a short string "likelyCause" and a string "recommendedFix".
''',
          structuredPrompt: instructions,
        );
      } on MissingPluginException {
        // Older native builds expose only the shared model's plain-text call.
        return await request('correct', compactPrompt);
      } on FormatException {
        // Ask for two labelled sections when guided output cannot be read.
      } on PlatformException catch (error) {
        if (!_recoverableCodes.contains(error.code)) rethrow;
      }
      return await request('analyzeDiagnostic', compactPrompt);
    } on MissingPluginException {
      throw _failure(AdminDiagnosticAiFailure.bridgeUnavailable);
    } on TimeoutException {
      throw _failure(AdminDiagnosticAiFailure.busy);
    } on FormatException {
      throw _failure(AdminDiagnosticAiFailure.invalidResponse);
    } on PlatformException catch (error) {
      final failure = switch (error.code) {
        'local_ai_disabled' => AdminDiagnosticAiFailure.disabled,
        'local_model_not_ready' ||
        'local_ai_model_not_ready' =>
          AdminDiagnosticAiFailure.modelNotReady,
        'local_ai_busy' ||
        'local_ai_device_limit' ||
        'local_ai_background_interrupted' =>
          AdminDiagnosticAiFailure.busy,
        'local_ai_unsupported_language' =>
          AdminDiagnosticAiFailure.unsupportedLanguage,
        'local_ai_invalid_response' => AdminDiagnosticAiFailure.invalidResponse,
        'local_ai_rejected' => AdminDiagnosticAiFailure.rejected,
        'local_ai_unavailable' ||
        'local_ai_unsupported_device' ||
        'local_ai_simulator_unavailable' =>
          AdminDiagnosticAiFailure.unavailable,
        _ => AdminDiagnosticAiFailure.failed,
      };
      throw _failure(failure, nativeError: error);
    }
  }

  static const _platforms = {
    'ios',
    'ios_simulator',
    'android',
    'macos',
    'other'
  };
  static const _numericFields = {
    'sdk_code',
    'underlying_code',
    'os_major',
    'os_minor',
    'app_build',
    'elapsed_ms',
  };
  static const _saveContext =
      'The save stage follows on-device generation and includes uploading or reading back the result.';

  static Map<String, Object> _diagnosticFields(Map<String, dynamic> row) {
    final platform = row['platform'];
    final phase = row['phase'];
    return {
      'platform': platform is String && _platforms.contains(platform)
          ? platform
          : 'other',
      'phase': phase is String &&
              LocalAiDiagnosticPhase.values.any((value) => value.name == phase)
          ? phase
          : 'unknown',
      'code': LocalAiDiagnosticCode.fromWire(
              row['code'] is String ? row['code'] as String : null)
          .value,
      for (final key in _numericFields)
        if (_safeNumber(row[key]) case final value?) key: value,
    };
  }

  static int? _safeNumber(Object? value) =>
      value is int && value >= -1000000 && value <= 2100000000 ? value : null;

  static String _knownContext(Object? code) => switch (code) {
        'model_not_ready' ||
        'downloadable' ||
        'downloading' =>
          'The on-device model can be unavailable while model files finish preparing.',
        'simulator_unavailable' =>
          'The iOS Simulator relies on Apple Intelligence on the host Mac. A simulator error alone does not prove the cause.',
        'disabled' =>
          'The runtime reported that Apple Intelligence was turned off.',
        'busy' ||
        'device_limit' =>
          'The model may be busy or limited by its current device budget.',
        'success' ||
        'available' =>
          'This event records success or availability. Do not invent a failure.',
        _ => '',
      };

  static AdminDiagnosticAiFailure _failure(
    AdminDiagnosticAiFailure failure, {
    PlatformException? nativeError,
  }) {
    final details = nativeError?.details;
    final sdkCode = _safeNumber(details is Map ? details['sdkCode'] : details);
    final underlyingCode =
        _safeNumber(details is Map ? details['underlyingCode'] : null);
    Log.w(
      'On-device diagnostic: ${failure.name}'
      '${sdkCode == null ? '' : ' (SDK $sdkCode)'}'
      '${underlyingCode == null ? '' : ' (underlying $underlyingCode)'}',
      name: 'AdminDiagnosticAi',
    );
    return failure;
  }

  static final _jsonObject = RegExp(r'\{(?:[^"{}]|"(?:[^"\\]|\\.)*")*\}');
  static final _closingFence = RegExp(r'\r?\n[ \t]*\x60{3,}[ \t]*$');
  static final _causeHeader = _headerPattern(
    r'CAUSE|LIKELY[ _]CAUSE|예상 원인|가능한 원인|推定原因|考えられる原因',
  );
  static final _fixHeader = _headerPattern(
    r'FIX|NEXT[ _]STEPS|RECOMMENDED[ _]FIX|해결 방법|권장 조치|対処法|解決方法',
  );

  static RegExp _headerPattern(String labels) => RegExp(
        r'^[ \t]*(?:#{1,6}[ \t]*)?(?:\*\*|__)?'
        '($labels)'
        r'(?:\*\*|__)?[ \t]*(?:[:：]|(?=\r?$))[ \t]*(?:\*\*|__)?[ \t]*',
        multiLine: true,
        caseSensitive: false,
      );

  static AdminDiagnosticAnalysis _readAnalysis(
    Object? response, {
    required bool allowLabels,
  }) {
    if (response is Map) return _readFields(response);
    if (response is String && response.length <= 32000) {
      for (final candidate in _jsonObject.allMatches(response)) {
        try {
          final decoded = jsonDecode(candidate[0]!);
          if (decoded is Map) return _readFields(decoded);
        } on FormatException {
          continue;
        }
      }
      if (allowLabels) {
        final text = response.trim().replaceFirst(_closingFence, '');
        final cause = _causeHeader.firstMatch(text);
        if (cause != null) {
          final sections = text.substring(cause.end);
          final fix = _fixHeader.firstMatch(sections);
          if (fix != null) {
            return AdminDiagnosticAnalysis(
              likelyCause: _requiredText(sections.substring(0, fix.start)),
              recommendedFix: _requiredText(sections.substring(fix.end)),
            );
          }
        }
      }
    }
    throw const FormatException('Invalid diagnostic analysis');
  }

  static AdminDiagnosticAnalysis _readFields(Map fields) {
    final fix = fields['recommendedFix'] ?? fields['recommended_fix'];
    return AdminDiagnosticAnalysis(
      likelyCause:
          _requiredText(fields['likelyCause'] ?? fields['likely_cause']),
      recommendedFix: _requiredText(
        fix is List && fix.isNotEmpty && fix.length <= 3
            ? fix.map(_requiredText).join('\n')
            : fix,
      ),
    );
  }

  static String _requiredText(Object? value) {
    final text = value is String ? value.trim() : '';
    if (text.isEmpty || text.runes.length > 2000) {
      throw const FormatException('Invalid diagnostic analysis field');
    }
    return text;
  }
}
