import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../database/app_database.dart';
import '../../../models/collection.dart' show CloudFolder, CollectionSource;
import '../../../services/app_logger.dart';
import '../../cloud_drive/cloud_drive_sync_key.dart';
import '../../cloud_drive/cloud_item_ref.dart';
import '../domain/favorite_sync_model.dart';
import 'cloud_drive_subscription_repository.dart';

/// 网盘合集文件的同步身份与本机条目之间的换算。只访问数据库，不请求网盘。
class CloudDriveItemResolver {
  CloudDriveItemResolver(this._db);

  final AppDatabase _db;

  /// 网盘文件所在合集的目录键，按音频 ID 索引；同一音频取第一个有效合集。
  Future<Map<String, String>> folderKeysByAudioId({String? audioItemId}) async {
    final links = _db.collectionAudioItems;
    final query = _db.select(links).join([
      innerJoin(
        _db.collections,
        _db.collections.id.equalsExp(links.collectionId),
      ),
    ]);
    Expression<bool> condition = _db.collections.source.equals(_source);
    if (audioItemId != null) {
      condition = condition & links.audioItemId.equals(audioItemId);
    }
    query.where(condition);
    final keys = <String, String>{};
    for (final row in await query.get()) {
      final folder = CloudDriveSubscriptionRepository.folderOf(
        row.readTable(_db.collections),
      );
      final key = folder == null ? null : CloudDriveSyncKey.of(folder);
      if (key == null) continue;
      keys.putIfAbsent(row.readTable(links).audioItemId, () => key);
    }
    return keys;
  }

  /// 文件对应的本机条目；合集或文件尚未到达时返回 null。
  Future<String?> localIdOf(CloudDriveAudioIdentity identity) async {
    final links = _db.collectionAudioItems;
    final query =
        _db.select(_db.audioItems).join([
            innerJoin(links, links.audioItemId.equalsExp(_db.audioItems.id)),
            innerJoin(
              _db.collections,
              _db.collections.id.equalsExp(links.collectionId),
            ),
          ])
          ..where(
            _db.audioItems.podcastEpisodeGuid.equals(_urlOf(identity)) &
                _isFolder(_db.collections, identity),
          )
          ..limit(1);
    return (await query.getSingleOrNull())?.readTable(_db.audioItems).id;
  }

  /// 文件对应的本机条目；合集已在本机但文件未列出时写入占位条目。
  ///
  /// 新设备未连接网盘时列不出目录，收藏和进度若等到列出后才出现，用户会以为没有同步。
  /// 占位条目与目录刷新写入的条目使用同一标识，刷新后直接沿用，不会重复。
  /// 合集不在本机（未订阅或已取消）时返回 null，记录保持待挂载。
  Future<String?> ensureItem(CloudDriveAudioIdentity identity) async {
    final existing = await localIdOf(identity);
    if (existing != null) return existing;
    final collection =
        await (_db.select(_db.collections)
              ..where((row) => _isFolder(row, identity))
              ..limit(1))
            .getSingleOrNull();
    if (collection == null) return null;
    final id = const Uuid().v4();
    final now = DateTime.now();
    final url = _urlOf(identity);
    await _db.audioItemDao.upsert(
      AudioItemsCompanion.insert(
        id: id,
        name: identity.fileName ?? identity.fileId,
        addedDate: now,
        updatedAt: now,
        podcastEpisodeGuid: Value(url),
        podcastEnclosureUrl: Value(url),
      ),
    );
    await _db.collectionDao.addAudio(collection.id, id);
    AppLogger.log(
      'UserSyncCloudDrive',
      '已为未列出的网盘文件写入占位条目 event=cloud_item_placeholder_created '
          'collection=${collection.id} item=$id named=${identity.fileName != null}',
    );
    return id;
  }

  static final _source = CollectionSource.cloudDrive.storageValue;

  /// 目录键在身份构造时已校验。
  static CloudFolder _folder(CloudDriveAudioIdentity identity) =>
      CloudDriveSyncKey.parse(identity.folderKey)!;

  Expression<bool> _isFolder(
    $CollectionsTable row,
    CloudDriveAudioIdentity identity,
  ) {
    final folder = _folder(identity);
    return row.source.equals(_source) &
        row.deletedAt.isNull() &
        row.cloudProvider.equals(folder.provider) &
        row.cloudAccountId.equals(folder.accountId) &
        row.cloudFolderPath.equals(folder.path);
  }

  static String _urlOf(CloudDriveAudioIdentity identity) {
    final folder = _folder(identity);
    return CloudItemRef(
      provider: folder.provider,
      accountId: folder.accountId,
      fileId: identity.fileId,
    ).uri.toString();
  }
}
