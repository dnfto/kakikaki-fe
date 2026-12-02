import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:sqflite/sqflite.dart';

class OfflineDictionary {
  static const _bucket = 'dictionary-packs';
  static const _filename = 'jp-ko-v2.sqlite';
  static const _pilotFilename = 'jp-ko-pilot-v1.sqlite';
  static const version = 2;
  static const _maxBytes = 16 * 1024 * 1024;
  static const pageSize = 40;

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
    return await (await _pack(_pilotFilename)).exists() ? 1 : null;
  }

  Future<void> install() async {
    final client = SupabaseUtils.getClientOrNull();
    if (client == null) throw StateError('Dictionary download is unavailable');

    final pack = await _pack();
    final cache = await pack.parent.create(recursive: true);
    final staging = await cache.createTemp('.dictionary-');
    try {
      final bytes = await client.storage
          .from(_bucket)
          .download(_filename)
          .timeout(const Duration(seconds: 30));
      if (bytes.length > _maxBytes) {
        throw StateError('Invalid dictionary download');
      }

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
          throw StateError('Invalid dictionary database');
        }
        jsonDecode(entries.single['entry'] as String);
      } finally {
        await db.close();
      }

      await candidate.rename(pack.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }

  /// Reads SQLite only. An empty query lists the installed entries.
  Future<List<Map<String, dynamic>>> search(String query,
      {int offset = 0}) async {
    final installed = await installedVersion();
    if (installed == null) return const [];
    final pack = await _pack(installed == 1 ? _pilotFilename : _filename);

    final term = query.trim();
    final pattern =
        "%${term.replaceAll('!', '!!').replaceAll('%', '!%').replaceAll('_', '!_')}%";
    final db = await openReadOnlyDatabase(pack.path, singleInstance: false);
    try {
      final rows = await db.query(
        'entries',
        columns: ['entry'],
        where: term.isEmpty
            ? null
            : "word LIKE ? ESCAPE '!' OR reading LIKE ? ESCAPE '!'",
        whereArgs: term.isEmpty ? null : [pattern, pattern],
        orderBy: 'reading, word, pos',
        limit: pageSize,
        offset: offset,
      );
      return rows
          .map((row) =>
              jsonDecode(row['entry'] as String) as Map<String, dynamic>)
          .toList();
    } finally {
      await db.close();
    }
  }
}
