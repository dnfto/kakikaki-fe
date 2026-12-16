import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_failure.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_search_index.dart';
import 'package:sqflite/sqflite.dart';

class OfflineDictionary {
  static const _bucket = 'dictionary-packs';
  static const _filename = 'jp-ko-v4.sqlite';
  static const _v3Filename = 'jp-ko-v3.sqlite';
  static const _previousFilename = 'jp-ko-v2.sqlite';
  static const _pilotFilename = 'jp-ko-pilot-v1.sqlite';
  static const version = 4;
  static const _maxBytes = 64 * 1024 * 1024;
  static const pageSize = 40;
  final _searchIndexes = <String, Future<DictionarySearchIndex>>{};

  Future<File> _pack([String name = _filename]) async =>
      File('${await getDatabasesPath()}/$name');

  bool get isSupported =>
      !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.android ||
        TargetPlatform.iOS ||
        TargetPlatform.macOS =>
          true,
        _ => false,
      };

  Future<int?> installedVersion() async {
    if (!isSupported) return null;
    if (await (await _pack()).exists()) return version;
    if (await (await _pack(_v3Filename)).exists()) return 3;
    if (await (await _pack(_previousFilename)).exists()) return 2;
    return await (await _pack(_pilotFilename)).exists() ? 1 : null;
  }

  Future<void> install() async {
    final bytes = await _downloadPack();
    final pack = await _pack();
    final cache = await pack.parent.create(recursive: true);
    final staging = await cache.createTemp('.dictionary-');
    try {
      final candidate = await File('${staging.path}/$_filename')
          .writeAsBytes(bytes, flush: true);
      final db =
          await openReadOnlyDatabase(candidate.path, singleInstance: false);
      try {
        final integrity = await db.rawQuery('PRAGMA quick_check(1)');
        final databaseVersion = await db.getVersion();
        final entries = await db.query('entries', columns: ['entry'], limit: 1);
        if (integrity.first.values.single != 'ok' ||
            databaseVersion != version ||
            entries.isEmpty) {
          throw DictionaryFailure.invalidPack;
        }
        jsonDecode(entries.single['entry'] as String);
      } finally {
        await db.close();
      }

      await candidate.rename(pack.path);
      _searchIndexes.remove(pack.path);
    } on DatabaseException {
      throw DictionaryFailure.invalidPack;
    } on FormatException {
      throw DictionaryFailure.invalidPack;
    } finally {
      await staging.delete(recursive: true);
    }
  }

  Future<Uint8List> _downloadPack() async {
    final client = SupabaseUtils.getClientOrNull();
    if (client == null) throw DictionaryFailure.serverUnavailable;
    if (client.auth.currentSession == null) {
      throw DictionaryFailure.signInRequired;
    }
    try {
      final status = await client.rpc<String>('dictionary_pack_status',
          params: {'p_version': version}).timeout(const Duration(seconds: 15));
      final failure = DictionaryFailure.forPackStatus(status);
      if (failure != null) throw failure;

      final bytes = await client.storage
          .from(_bucket)
          .download(_filename)
          .timeout(const Duration(seconds: 90));
      if (bytes.isEmpty || bytes.length > _maxBytes) {
        throw DictionaryFailure.invalidPack;
      }
      return bytes;
    } catch (error) {
      throw DictionaryFailure.fromRequest(error,
          fallback: DictionaryFailure.downloadFailed);
    }
  }

  /// Reads SQLite only. An empty query lists the installed entries.
  Future<List<Map<String, dynamic>>> search(String query,
      {int offset = 0, JLPTLevel? level}) async {
    final installed = await installedVersion();
    if (installed == null) return const [];
    final pack = await _packForVersion(installed);

    final term = query.trim();
    final pageOffset = offset < 0 ? 0 : offset;
    if (term.isNotEmpty || level != null || installed < version) {
      final index = await _searchIndex(pack, installed);
      return index.search(term,
          offset: pageOffset, limit: pageSize, level: level);
    }

    final db = await openReadOnlyDatabase(pack.path, singleInstance: false);
    try {
      final rows = await db.query(
        'entries',
        columns: ['entry'],
        orderBy: 'reading, word, pos',
        limit: pageSize,
        offset: pageOffset,
      );
      return rows
          .map((row) =>
              jsonDecode(row['entry'] as String) as Map<String, dynamic>)
          .toList();
    } finally {
      await db.close();
    }
  }

  /// Use the pack's primary key index instead of building the full search index.
  Future<List<Map<String, dynamic>>> entriesForWord(String word) async {
    final installed = await installedVersion();
    if (installed == null) return const [];
    final pack = await _packForVersion(installed);
    final db = await openReadOnlyDatabase(pack.path, singleInstance: false);
    try {
      final rows = await db.query('entries',
          columns: ['entry'], where: 'word = ?', whereArgs: [word]);
      return [
        for (final row in rows)
          jsonDecode(row['entry'] as String) as Map<String, dynamic>,
      ];
    } finally {
      await db.close();
    }
  }

  Future<List<Map<String, dynamic>>?> installedEntriesContaining(
    String kanji,
  ) async {
    final installed = await installedVersion();
    if (installed == null) return null;
    final pack = await _packForVersion(installed);
    final index = await _searchIndex(pack, installed);
    return index.entriesContaining(kanji);
  }

  /// A null result means there is no installed dictionary to sample.
  Future<List<Map<String, dynamic>>?> randomInstalledEntries(int limit) async {
    final installed = await installedVersion();
    if (installed == null) return null;
    final pack = await _packForVersion(installed);
    final db = await openReadOnlyDatabase(pack.path, singleInstance: false);
    try {
      final rows = await db.rawQuery(
        'SELECT entry FROM entries ORDER BY random() LIMIT ?',
        [limit],
      );
      return rows
          .map((row) =>
              jsonDecode(row['entry'] as String) as Map<String, dynamic>)
          .toList();
    } finally {
      await db.close();
    }
  }

  Future<File> _packForVersion(int installed) => _pack(switch (installed) {
        1 => _pilotFilename,
        2 => _previousFilename,
        3 => _v3Filename,
        _ => _filename,
      });

  Future<DictionarySearchIndex> _searchIndex(File pack, int installed) async {
    final pending = _searchIndexes.putIfAbsent(pack.path, () async {
      final legacyLevels = installed < 3
          ? (jsonDecode(await rootBundle
                      .loadString('assets/data/dictionary_jlpt_levels.json'))
                  as Map<String, dynamic>)
              .cast<String, String>()
          : const <String, String>{};
      final db = await openReadOnlyDatabase(pack.path, singleInstance: false);
      try {
        final rows = await db.query('entries',
            columns: ['entry'], orderBy: 'reading, word, pos');
        return DictionarySearchIndex(
          rows.map((row) => row['entry'] as String),
          legacyLevels: legacyLevels,
        );
      } finally {
        await db.close();
      }
    });
    try {
      return await pending;
    } catch (_) {
      if (identical(pending, _searchIndexes[pack.path])) {
        _searchIndexes.remove(pack.path);
      }
      rethrow;
    }
  }
}
