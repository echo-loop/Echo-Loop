import 'package:echo_loop/features/user_sync/domain/favorite_sync_handler.dart';
import 'package:echo_loop/features/user_sync/domain/favorite_sync_model.dart';
import 'package:echo_loop/features/user_sync/domain/sync_local_state.dart';
import 'package:echo_loop/features/user_sync/domain/sync_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

const subject = '40ad060f-0437-450a-b148-1a9be31e0684';
const remoteAudio = '7b9c2d1e-5f4a-4b3c-8d2e-1f0a9b8c7d6e';

Map<String, Object?> sentenceData({String key = subject}) => {
  'memorySubjectId': key,
  'audioSource': 'community',
  'remoteAudioId': remoteAudio,
  'podcastKey': null,
  'episodeGuid': null,
  'startMs': 1000,
  'endMs': 3000,
  'serverVersion': 9,
};

void main() {
  late List<String> restored;
  late FavoriteSyncHandler handler;

  setUp(() {
    restored = [];
    handler = FavoriteSyncHandler(
      entityType: favoriteSentenceEntityType,
      projectRecords: (_, __) async {},
      restoreLocal: (entityType, naturalKey) async {
        restored.add('$entityType/$naturalKey');
      },
    );
  });

  test('decodes an upsert into a live authoritative record', () {
    final record = handler.decode(
      SyncRemoteRecord.fromJson({
        'entityType': favoriteSentenceEntityType,
        'entityId': 'row-1',
        'naturalKey': subject,
        'operation': 'upsert',
        'data': sentenceData(),
      }),
    );

    expect(record.deleted, isFalse);
    expect(record.serverVersion, 9);
    expect(record.naturalKey, subject);
  });

  test('decodes a remote delete that carries only the key', () {
    final record = handler.decode(
      SyncRemoteRecord.fromJson({
        'entityType': favoriteSentenceEntityType,
        'entityId': 'row-1',
        'naturalKey': subject,
        'operation': 'delete',
        'data': {'memorySubjectId': subject, 'serverVersion': 10},
      }),
    );

    expect(record.deleted, isTrue);
    expect(record.serverVersion, 10);
  });

  test('refuses a record whose natural key does not match its sample', () {
    expect(
      () => handler.decode(
        SyncRemoteRecord.fromJson({
          'entityType': favoriteSentenceEntityType,
          'entityId': 'row-1',
          'naturalKey': '40ad060f-0437-450a-b148-1a9be31e0685',
          'operation': 'upsert',
          'data': sentenceData(),
        }),
      ),
      throwsFormatException,
    );
  });

  test('a delete intent matches a live baseline only when the baseline is a deleted record', () {
    final live = SyncAuthoritativeRecord(
      entityType: favoriteSentenceEntityType,
      naturalKey: subject,
      entityId: 'row-1',
      serverVersion: 9,
      deleted: false,
      data: sentenceData(),
    );
    final deleteIntent = SyncMutation(
      mutationId: 1,
      entityType: favoriteSentenceEntityType,
      naturalKey: subject,
      action: 'delete',
      baseVersion: 9,
      data: favoriteDeleteData(favoriteSentenceEntityType, subject),
    );

    expect(handler.matchesIntent(live, deleteIntent), isFalse);
    expect(handler.matchesIntent(null, deleteIntent), isTrue);
  });

  test(
    'a conflict saying the favorite is still live triggers a local restore',
    () async {
      final entry = SyncJournalEntry(
        mutation: SyncMutation(
          mutationId: 2,
          entityType: favoriteSentenceEntityType,
          naturalKey: subject,
          action: 'delete',
          baseVersion: 3,
          data: favoriteDeleteData(favoriteSentenceEntityType, subject),
        ),
        predecessorMutationId: null,
        createdAt: DateTime.utc(2026),
        firstSentAt: DateTime.utc(2026),
        result: SyncMutationResult.fromJson({
          'mutationId': 2,
          'status': 'conflict',
          'entityId': 'row-1',
          'naturalKey': subject,
          'currentState': 'favorited',
          'currentServerVersion': 9,
        }),
      );

      await handler.onLocalIntentFailed(
        SyncScope(userId: 'user-1', clientId: 'client-1'),
        entry,
      );

      expect(restored, ['$favoriteSentenceEntityType/$subject']);
    },
  );

  test('refuses a sentence whose range is out of order', () {
    expect(
      () => FavoriteSentenceData.decode({...sentenceData(), 'startMs': 5000}),
      throwsFormatException,
    );
  });
}
