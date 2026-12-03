import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:kakikaki/features/diary/domain/model/diary_draft.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';

/// Account-scoped diary drafts stored on this device.
class DiaryDraftStore {
  DiaryDraftStore._();

  static final instance = DiaryDraftStore._();
  static const _storage = FlutterSecureStorage();
  final _changes = StreamController<String>.broadcast();
  Future<void>? _pendingWrite;

  Stream<String> get changes => _changes.stream;

  static String idFor(DateTime date, String? diaryId) {
    if (diaryId != null) return 'diary:$diaryId';
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return 'day:$year-$month-$day';
  }

  Future<List<DiaryDraft>> load(String userId) async {
    await _pendingWrite;
    final drafts = await _readAll(userId);
    return drafts.values.toList()
      ..sort((a, b) => b.savedAt.compareTo(a.savedAt));
  }

  Future<DiaryDraft?> read(String userId, String id) async {
    await _pendingWrite;
    final drafts = await _readAll(userId);
    return drafts[id];
  }

  Future<void> save(String userId, DiaryDraft draft) =>
      _mutate(userId, (drafts) {
        drafts[draft.id] = draft;
        return true;
      });

  Future<void> delete(String userId, String id) =>
      _mutate(userId, (drafts) => drafts.remove(id) != null);

  /// A saved draft survives processing whenever its text has since changed.
  Future<void> discardSubmitted(
      String userId, DiaryWritePayload payload) async {
    try {
      await _mutate(userId, (drafts) {
        final id = idFor(payload.date, payload.diaryId);
        if (drafts[id]?.content.trim() != payload.content.trim()) return false;
        drafts.remove(id);
        return true;
      });
    } catch (_) {
      // A storage error must not turn a saved diary into a failed submission.
    }
  }

  String _key(String userId) {
    if (userId.isEmpty) throw ArgumentError('A draft requires an account.');
    return 'diary_drafts.$userId';
  }

  Future<Map<String, DiaryDraft>> _readAll(String userId) async {
    final encoded = await _storage.read(key: _key(userId));
    if (encoded == null) return {};

    try {
      final json = jsonDecode(encoded) as List<dynamic>;
      final drafts = json.cast<Map<String, dynamic>>().map(DiaryDraft.fromJson);
      return {for (final draft in drafts) draft.id: draft};
    } on FormatException {
      throw const FormatException('Invalid diary draft storage.');
    } on TypeError {
      throw const FormatException('Invalid diary draft storage.');
    }
  }

  Future<void> _mutate(
    String userId,
    bool Function(Map<String, DiaryDraft> drafts) update,
  ) {
    final write = (_pendingWrite ?? Future<void>.value()).then((_) async {
      final drafts = await _readAll(userId);
      if (!update(drafts)) return;

      final key = _key(userId);
      if (drafts.isEmpty) {
        await _storage.delete(key: key);
      } else {
        await _storage.write(
          key: key,
          value:
              jsonEncode(drafts.values.map((draft) => draft.toJson()).toList()),
        );
      }
      _changes.add(userId);
    });
    // Report failures to the writer and let the following operation proceed.
    late final Future<void> pending;
    void clearPending() {
      if (identical(_pendingWrite, pending)) _pendingWrite = null;
    }

    pending = write.then<void>((_) => clearPending(),
        onError: (Object _, StackTrace __) => clearPending());
    _pendingWrite = pending;
    return write;
  }
}
