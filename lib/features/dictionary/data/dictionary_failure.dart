import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

enum DictionaryFailure implements Exception {
  signInRequired,
  connection,
  serverUnavailable,
  bookmarkFailed,
  bookmarkLimit,
  bookmarkVariantConflict,
  packNotPublished,
  downloadFailed,
  invalidPack;

  static DictionaryFailure? forPackStatus(String status) => switch (status) {
        'ready' => null,
        'not_published' => packNotPublished,
        _ => serverUnavailable,
      };

  static DictionaryFailure fromRequest(
    Object error, {
    required DictionaryFailure fallback,
  }) {
    if (error is DictionaryFailure) return error;
    if (error is TimeoutException ||
        error is SocketException ||
        error is http.ClientException ||
        error is AuthRetryableFetchException) {
      return connection;
    }
    if (error is AuthSessionMissingException ||
        error is AuthInvalidJwtException) {
      return signInRequired;
    }
    if (error is PostgrestException) {
      return switch (error.code) {
        'PGRST202' || 'PGRST205' || '42883' || '42P01' => serverUnavailable,
        'PGRST301' || 'PGRST302' || 'PGRST303' || '401' => signInRequired,
        _ => fallback,
      };
    }
    if (error is StorageException) {
      final status = error.statusCode ?? '';
      if (status.endsWith('SocketException') ||
          status == 'ClientException' ||
          status == 'AuthRetryableFetchException') {
        return connection;
      }
      return switch (status) {
        '401' ||
        'AuthSessionMissingException' ||
        'AuthInvalidJwtException' =>
          signInRequired,
        _ => fallback,
      };
    }
    return fallback;
  }
}
