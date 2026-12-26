import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../../database/app_database.dart';
import '../../../services/app_logger.dart';
import '../domain/favorite_sync_model.dart';
import '../domain/audio_progress_payload.dart';
import '../domain/initial_sync_plan.dart';
import '../domain/payload_sync_handlers.dart';
import '../domain/sync_entity_handler.dart';
import '../domain/sync_local_state.dart';
import '../domain/sync_protocol.dart';
import '../domain/sync_snapshot_order.dart';
import 'favorite_sync_repository.dart';
import 'sync_repository.dart';

/// 只通过稳定的来源身份关联跨设备材料，本机文件不会进入同步队列。
class AudioProgressSync {
  AudioProgressSync(this.db, this.favorites, this.repository);

  bool changed = false;

  final AppDatabase db;
  final FavoriteSyncRepository favorites;
  final SyncRepository repository;
  // 冲突响应只给当前版本，不含快照内容；等本机基线达到该版本后再强制恢复。
  final Map<(String, String), int> _conflictedSnapshots = {};
  static const types = [
    audioProgressType,
    audioPositionType,
    audioCompletionType,
  ];
  static const _serializer = ValueSerializer.defaults(
    serializeDateTimeValuesAsString: false,
  );

  String _key(String type, Map<String, Object?> payload) {
    for (final field in [
      'audioSource',
      'remoteAudioId',
      'podcastKey',
      'episodeGuid',
    ]) {
      if (!payload.containsKey(field)) {
        throw FormatException('媒体进度缺少身份字段 $field');
      }
    }
    final identity = FavoriteAudioIdentity.decode(payload);
    final audioKey = switch (identity) {
      CommunityAudioIdentity(:final remoteAudioId) =>
        'community/$remoteAudioId',
      PodcastAudioIdentity(:final podcastKey, :final episodeGuid) =>
        'podcast/${sha256.convert(utf8.encode('$podcastKey\n$episodeGuid'))}',
      CloudDriveAudioIdentity(:final folderKey, :final fileId) =>
        'cloud_drive/${sha256.convert(utf8.encode('$folderKey\n$fileId'))}',
      null => throw const FormatException('媒体缺少同步身份'),
    };
    if (type != audioCompletionType) return audioKey;
    final time = parseSyncTimestamp(payload['completedAt']);
    return '$audioKey/${payload['stage']}/${payload['subStage']}/${time.millisecondsSinceEpoch}';
  }

  List<SyncEntityHandler> get handlers => [
    for (final type in types)
      if (type == audioCompletionType)
        PayloadSyncHandler.appendOnly(
          entityType: type,
          keyOfUpsert: (p) {
            validateAudioPayload(type, p);
            return _key(type, p);
          },
          project: (_, records) => _project(records),
          onIntentFailed: _reportFailed,
        )
      else
        PayloadSyncHandler.snapshot(
          entityType: type,
          keyOfUpsert: (p) {
            validateAudioPayload(type, p);
            return _key(type, p);
          },
          keyOfDelete: (p) => _key(type, p),
          project: (_, records) => _project(records),
          onIntentFailed: _reportFailed,
        ),
  ];

  Future<void> _reportFailed(SyncScope scope, SyncJournalEntry entry) async {
    AppLogger.log(
      'UserSync',
      '媒体进度同步操作未生效 entityType=${entry.mutation.entityType} result=${entry.result.runtimeType}',
    );
    if (entry.result is SyncMutationRejected) return;

    final baseline =
        (await repository.authoritativeRecords(
              scope,
              entityTypes: [entry.mutation.entityType],
            ))
            .where((record) => record.naturalKey == entry.mutation.naturalKey)
            .firstOrNull;
    if (baseline == null) {
      AppLogger.log(
        'UserSync',
        '媒体进度冲突暂不能恢复 event=progress_conflict_restore_deferred reason=baseline_missing',
      );
      return;
    }

    final minimumVersion = switch (entry.result) {
      SyncMutationConflict(:final currentServerVersion) => currentServerVersion,
      _ => baseline.serverVersion,
    };
    _conflictedSnapshots[(baseline.entityType, baseline.naturalKey)] =
        minimumVersion;
    await _project([baseline]);
  }

  Future<void> _project(List<SyncAuthoritativeRecord> records) async {
    final forceKeys = <(String, String)>{};
    for (final record in records) {
      final key = (record.entityType, record.naturalKey);
      final minimumVersion = _conflictedSnapshots[key];
      if (minimumVersion == null || record.serverVersion < minimumVersion) {
        continue;
      }
      forceKeys.add(key);
      _conflictedSnapshots.remove(key);
    }
    await project(records, forceKeys: forceKeys);
  }

  Map<String, Object?> _payload(
    String type,
    DataClass row,
    FavoriteAudioIdentity identity,
  ) => {
    ...identity.toFields(),
    for (final entry in row.toJson(serializer: _serializer).entries)
      if (audioPayloadFields[type]!.contains(entry.key))
        entry.key: entry.key.endsWith('At') && entry.value != null
            ? syncTimestamp(
                DateTime.fromMillisecondsSinceEpoch(entry.value as int),
              )
            : entry.value,
  };

  int _compare(String type, Map<String, Object?> a, Map<String, Object?> b) {
    final field = type == audioPositionType ? 'savedAt' : 'updatedAt';
    final byTime = parseSyncTimestamp(a[field])
        .compareTo(parseSyncTimestamp(b[field]));
    if (byTime != 0) return byTime;
    // 网盘文件名只用于显示，各设备可能不同；参与比较会让同一份进度反复上传。
    Map<String, Object?> comparable(Map<String, Object?> payload) => {
      ...payload,
    }..remove('cloudFileName');
    return canonicalSyncJson(comparable(a))
        .compareTo(canonicalSyncJson(comparable(b)));
  }

  /// 用户显式重置才上传删除；取消订阅与设备清理不会进入这里。
  Future<void> clearProgress(
    String userId,
    String id,
    Future<void> Function() clearLocal,
  ) => db.transaction(() async {
    final client = await repository.clientForUser(userId);
    final plan = client?.initialSyncPlanJson;
    final identity = await favorites.identityOfAudio(id);
    if (client != null &&
        plan != null &&
        identity != null &&
        InitialSyncPlan.decode(plan).entityTypes.contains(audioProgressType)) {
      final records = await repository.authoritativeRecords(
        client.scope,
        entityTypes: types,
      );
      final payload = identity.toFields();
      for (final type in [audioProgressType, audioPositionType]) {
        final key = _key(type, payload);
        final baseline = records
            .where((r) => r.entityType == type && r.naturalKey == key)
            .firstOrNull;
        await repository.enqueue(
          scope: client.scope,
          entityType: type,
          naturalKey: key,
          action: 'delete',
          baseVersion: baseline?.serverVersion,
          data: payload,
          writeLocal: (_) async {},
        );
      }
      await db.playbackStateDao.clearState(id);
    }
    await clearLocal();
  });

  Future<String?> reconcile(
    String type,
    SyncScope scope,
    List<SyncAuthoritativeRecord> records,
  ) async {
    final baseline = {
      for (final r in records.where((r) => r.entityType == type))
        r.naturalKey: r,
    };
    final pending = {
      for (final e in await repository.pendingMutations(scope))
        if (e.mutation.entityType == type) e.mutation.naturalKey: e.mutation,
    };
    final rows = switch (type) {
      audioProgressType => await db.select(db.learningProgresses).get(),
      audioPositionType => await db.select(db.playbackStates).get(),
      audioCompletionType => await db.select(db.stageCompletions).get(),
      _ => throw StateError('未知媒体进度实体'),
    };
    final identities = await favorites.identitiesByAudioId();
    for (final row in rows) {
      final id = row.toJson()['audioItemId'] as String;
      final identity = identities[id];
      if (identity == null) continue;
      final payload = _payload(type, row, identity);
      try {
        validateAudioPayload(type, payload);
      } on FormatException {
        AppLogger.log('UserSync', '媒体进度仅留本机 entityType=$type reason=invalid');
        continue;
      }
      final key = _key(type, payload);
      final record = baseline[key];
      final existing =
          pending[key]?.data ??
          (record == null || record.deleted
              ? null
              : syncPayloadOf(record.data));
      if (existing != null &&
          pending[key]?.action != 'delete' &&
          (type == audioCompletionType ||
              _compare(type, payload, existing) <= 0)) {
        continue;
      }
      await repository.enqueue(
        scope: scope,
        entityType: type,
        naturalKey: key,
        action: 'upsert',
        baseVersion: record?.serverVersion,
        data: payload,
        writeLocal: (_) async {},
        replaceUnsent: true,
      );
    }
    return null;
  }

  /// 订阅材料可能晚于进度到达；只在材料首次出现或重新挂载时重放基线。
  Map<String, FavoriteAudioIdentity> _attached = {};
  SyncScope? _attachedScope;

  Future<void> projectNewMaterials(SyncScope scope) async {
    final records = [
      for (final record in await repository.authoritativeRecords(
        scope,
        entityTypes: types,
      ))
        if (types.contains(record.entityType) && !record.deleted)
          (FavoriteAudioIdentity.decode(record.data), record),
    ];
    // 网盘文件不必等目录列出：合集已在本机时先写入占位条目，未授权的设备也能看到进度。
    var current = await favorites.identitiesByAudioId();
    final unlisted = {
      for (final (identity, _) in records)
        if (identity is CloudDriveAudioIdentity) identity,
    }.difference(current.values.toSet());
    var created = false;
    for (final identity in unlisted) {
      created |= await favorites.ensureLocalAudio(identity) != null;
    }
    if (created) {
      current = await favorites.identitiesByAudioId();
      changed = true;
    }
    final previous = identical(scope, _attachedScope)
        ? _attached
        : const <String, FavoriteAudioIdentity>{};
    final added = {
      for (final entry in current.entries)
        if (previous[entry.key] != entry.value) entry.value,
    };
    if (added.isNotEmpty) {
      await project([
        for (final (identity, record) in records)
          if (added.contains(identity)) record,
      ]);
    }
    _attached = current;
    _attachedScope = scope;
  }

  Future<void> project(
    List<SyncAuthoritativeRecord> records, {
    Set<(String, String)> forceKeys = const {},
  }) async {
    for (final r in records) {
      final payload = syncPayloadOf(r.data);
      final identity = FavoriteAudioIdentity.decode(payload)!;
      final id = await favorites.localAudioIdOf(identity);
      if (id == null) continue;
      final json = <String, Object?>{
        'audioItemId': id,
        for (final e in payload.entries)
          if (!identity.toFields().containsKey(e.key))
            e.key: e.key.endsWith('At') && e.value != null
                ? parseSyncTimestamp(e.value).millisecondsSinceEpoch
                : e.value,
      };
      switch (r.entityType) {
        case audioProgressType:
          final force = forceKeys.contains((r.entityType, r.naturalKey));
          final query = db.select(db.learningProgresses)
            ..where((t) => t.audioItemId.equals(id));
          final local = await query.getSingleOrNull();
          if (r.deleted && local != null) {
            changed = true;
            await (db.delete(
              db.learningProgresses,
            )..where((t) => t.audioItemId.equals(id))).go();
          } else if (!r.deleted &&
              (local == null ||
                  force ||
                  _compare(
                        audioProgressType,
                        payload,
                        _payload(r.entityType, local, identity),
                      ) >
                      0)) {
            changed = true;
            await db
                .into(db.learningProgresses)
                .insertOnConflictUpdate(
                  // 断点等可空字段的 null 是云端明确清除，不能被 Drift 当作未提供。
                  LearningProgressesData.fromJson(
                    json,
                    serializer: _serializer,
                  ).toCompanion(false),
                );
          }
        case audioPositionType:
          final force = forceKeys.contains((r.entityType, r.naturalKey));
          final local = await (db.select(
            db.playbackStates,
          )..where((t) => t.audioItemId.equals(id))).getSingleOrNull();
          if (r.deleted && local != null) {
            changed = true;
            await (db.delete(
              db.playbackStates,
            )..where((t) => t.audioItemId.equals(id))).go();
          } else if (!r.deleted &&
              (local == null ||
                  force ||
                  _compare(
                        audioPositionType,
                        payload,
                        _payload(r.entityType, local, identity),
                      ) >
                      0)) {
            changed = true;
            await db
                .into(db.playbackStates)
                .insertOnConflictUpdate(
                  PlaybackState.fromJson(json, serializer: _serializer),
                );
          }
        case audioCompletionType:
          final event = StageCompletion.fromJson({
            ...json,
            'id': 0,
          }, serializer: _serializer);
          final existing =
              await (db.select(db.stageCompletions)
                    ..where(
                      (t) =>
                          t.audioItemId.equals(id) &
                          t.stage.equals(event.stage) &
                          t.subStage.equals(event.subStage) &
                          t.completedAt.equals(event.completedAt),
                    )
                    ..limit(1))
                  .getSingleOrNull();
          if (existing == null) {
            changed = true;
            await db
                .into(db.stageCompletions)
                .insert(
                  event.toCompanion(false).copyWith(id: const Value.absent()),
                );
          }
      }
    }
  }
}
