import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:sqflite/sqflite.dart';

class OfflineDictionary {
  static const _bucket = 'dictionary-pilots';
  static const _filename = 'jp-ko-pilot-v1.sqlite';
  static const _version = 1;
  static const _maxBytes = 1048576;

  Future<File> _pack() async => File('${await getDatabasesPath()}/$_filename');

  Future<bool> isInstalled() async => (await _pack()).exists();

  Future<void> install() async {
    final client = SupabaseUtils.getClientOrNull();
    if (client == null) throw StateError('Dictionary download is unavailable');

    final pack = await _pack();
    final cache = await pack.parent.create(recursive: true);
    final staging = await cache.createTemp('.dictionary-');
    try {
      final publicUrl = client.storage.from(_bucket).getPublicUrl(_filename);
      final response = await http.get(Uri.parse(publicUrl)).timeout(
            const Duration(seconds: 30),
          );
      if (response.statusCode != 200 || response.bodyBytes.length > _maxBytes) {
        throw StateError('Invalid dictionary download');
      }

      final candidate = await File('${staging.path}/$_filename')
          .writeAsBytes(response.bodyBytes, flush: true);
      final db =
          await openReadOnlyDatabase(candidate.path, singleInstance: false);
      try {
        final integrity = await db.rawQuery('PRAGMA quick_check(1)');
        final version = await db.getVersion();
        final entries = await db.query('entries', columns: ['entry'], limit: 1);
        if (integrity.first.values.single != 'ok' ||
            version != _version ||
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
  Future<List<Map<String, dynamic>>> search(String query) async {
    final pack = await _pack();
    if (!await pack.exists()) return const [];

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
        orderBy: 'reading, word',
        limit: 40,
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
