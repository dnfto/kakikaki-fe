import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class KanjiDbHelper {
  static const _asset = 'assets/data/kanji.db';
  static const _version = 1;
  static Future<Database>? _database;
  static final Map<String, String> _svgCache = {};
  static final ideographPattern =
      RegExp(r'[\p{Unified_Ideograph}\uF900-\uFAFF〇々]', unicode: true);

  static Future<Database> get database => _database ??= _initDB();

  static Future<Database> _initDB() async {
    try {
      final directory =
          await Directory(await getDatabasesPath()).create(recursive: true);
      final path = join(directory.path, 'kanji-strokes-v$_version.db');
      final existing = await _openInstalled(path);
      if (existing != null) return existing;

      final bytes = await rootBundle.load(_asset);
      final temporary = await directory.createTemp('kanji-');
      try {
        final copy = await File(join(temporary.path, 'kanji.db')).writeAsBytes(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
            flush: true);
        await copy.rename(path);
      } finally {
        await temporary.delete(recursive: true);
      }
      return await _openInstalled(path) ??
          (throw const FormatException('Invalid KanjiVG asset'));
    } catch (_) {
      _database = null;
      rethrow;
    }
  }

  static Future<Database?> _openInstalled(String path) async {
    if (!await File(path).exists()) return null;
    Database? db;
    try {
      db = await openReadOnlyDatabase(path, singleInstance: false);
      if (await db.getVersion() == _version &&
          (await db.query('kanji_data', columns: ['svg_data'], limit: 1))
              .isNotEmpty) {
        return db;
      }
    } on DatabaseException {
      // Recopy an interrupted or damaged installation from the bundle.
    }
    await db?.close();
    return null;
  }

  /// 특정 한자(예: '領')를 넣으면 SVG 텍스트를 반환하는 함수
  static Future<String?> getSvgData(String kanji) async {
    // 캐시에서 먼저 확인
    if (_svgCache.containsKey(kanji)) {
      return _svgCache[kanji];
    }

    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'kanji_data',
      columns: ['svg_data'],
      where: 'character = ?',
      whereArgs: [kanji],
      limit: 1,
    );

    if (maps.isNotEmpty) {
      final svgData =
          utf8.decode(gzip.decode(maps.first['svg_data'] as Uint8List));
      _svgCache[kanji] = svgData; // 캐시에 저장
      return svgData;
    }
    return null; // DB에 해당 한자가 없을 경우
  }

  /// 캐시 초기화 (메모리 관리용)
  static void clearCache() {
    _svgCache.clear();
  }
}
