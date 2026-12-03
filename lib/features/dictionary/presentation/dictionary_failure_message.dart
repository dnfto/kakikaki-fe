import 'package:flutter/material.dart';
import 'package:kakikaki/core/extension/context_extension.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_failure.dart';

String dictionaryFailureMessage(
    BuildContext context, DictionaryFailure failure) {
  final l10n = context.l10n;
  return switch (failure) {
    DictionaryFailure.signInRequired => l10n.dictionary_sign_in_required,
    DictionaryFailure.connection => l10n.network_connection_exception,
    DictionaryFailure.serverUnavailable => l10n.dictionary_server_unavailable,
    DictionaryFailure.bookmarkFailed => l10n.dictionary_bookmark_failed,
    DictionaryFailure.bookmarkLimit => l10n.dictionary_bookmark_limit,
    DictionaryFailure.bookmarkVariantConflict =>
      l10n.dictionary_bookmark_variant_conflict,
    DictionaryFailure.packNotPublished => l10n.dictionary_pack_unpublished,
    DictionaryFailure.downloadFailed => l10n.dictionary_download_failed,
    DictionaryFailure.invalidPack => l10n.dictionary_pack_invalid,
  };
}
