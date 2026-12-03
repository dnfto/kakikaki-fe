import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/features/diary/data/source/diary_draft_store.dart';
import 'package:kakikaki/features/diary/domain/model/diary_draft.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';

DiaryDraft _draft(
  DateTime date, {
  required String content,
  required DateTime savedAt,
  String? diaryId,
}) =>
    DiaryDraft(
      id: DiaryDraftStore.idFor(date, diaryId),
      date: date,
      content: content,
      savedAt: savedAt,
      diaryId: diaryId,
      topic: '公園',
      topicKo: '공원',
      useLocalAi: false,
      shareChoice: false,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final store = DiaryDraftStore.instance;

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('keeps concurrent drafts and their preferences scoped to the account',
      () async {
    final earlier = _draft(
      DateTime(2026, 12, 2),
      content: ' earlier draft ',
      savedAt: DateTime.utc(2026, 12, 2),
    );
    final later = _draft(
      DateTime(2026, 12, 3),
      content: 'later draft',
      savedAt: DateTime.utc(2026, 12, 3),
      diaryId: 'saved-diary',
    );
    final accountChanges = store.changes.take(3).toList();

    await Future.wait([
      store.save('account-a', earlier),
      store.save('account-a', later),
      store.save('account-b', later),
    ]);
    expect(await accountChanges, ['account-a', 'account-a', 'account-b']);
    expect(
      (await store.load('account-a')).map((draft) => draft.id),
      [later.id, earlier.id],
    );
    expect(await store.read('account-b', earlier.id), isNull);
    expect(earlier.id, 'day:2026-12-02');
    expect(later.id, 'diary:saved-diary');

    final saved = (await store.read('account-a', earlier.id))!;
    expect(saved.content, earlier.content);
    expect(saved.date, earlier.date);
    expect(saved.topic, '公園');
    expect(saved.topicKo, '공원');
    expect(saved.useLocalAi, isFalse);
    expect(saved.shareChoice, isFalse);
  });

  test('removes only the matching submitted revision on the same account',
      () async {
    final date = DateTime(2026, 12, 3);
    final draft = _draft(
      date,
      content: ' draft submitted ',
      savedAt: DateTime.utc(2026, 12, 3),
    );
    final editedDiary = _draft(
      date,
      content: draft.content,
      savedAt: draft.savedAt,
      diaryId: 'saved-diary',
    );
    final submitted = DiaryWritePayload(
      date: date,
      topic: draft.topic,
      content: draft.content.trim(),
    );

    await store.save('account-a', draft);
    await store.save('account-a', editedDiary);
    await store.save('account-b', draft);
    await store.discardSubmitted('account-a', submitted);
    expect(await store.read('account-a', draft.id), isNull);
    expect(await store.read('account-a', editedDiary.id), isNotNull);
    expect(await store.read('account-b', draft.id), isNotNull);

    await store.save(
      'account-a',
      _draft(date, content: 'newer revision', savedAt: draft.savedAt),
    );
    await store.discardSubmitted('account-a', submitted);
    expect(
        (await store.read('account-a', draft.id))?.content, 'newer revision');
    await store.delete('account-a', draft.id);
    expect(await store.read('account-a', draft.id), isNull);
  });

  test('a failed mutation preserves the saved value and releases the queue',
      () async {
    FlutterSecureStorage.setMockInitialValues({
      'diary_drafts.account-a': 'unreadable secure draft value',
    });
    final draft = _draft(
      DateTime(2026, 12, 3),
      content: 'new draft',
      savedAt: DateTime.utc(2026, 12, 3),
    );

    await expectLater(
        store.save('account-a', draft),
        throwsA(
            isA<FormatException>().having((e) => e.source, 'source', null)));
    expect(
        await const FlutterSecureStorage().read(key: 'diary_drafts.account-a'),
        'unreadable secure draft value');

    await store.save('account-b', draft);
    expect((await store.load('account-b')).single.content, draft.content);
  });
}
