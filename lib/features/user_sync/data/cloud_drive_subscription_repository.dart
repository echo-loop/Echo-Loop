import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../database/app_database.dart' as db;
import '../../../models/collection.dart';
import '../../cloud_drive/cloud_drive_sync_key.dart';
import '../domain/cloud_drive_subscription_sync_handler.dart';
import 'keyed_subscription_repository.dart';

/// 网盘目录订阅：键为服务商、账号与目录路径。合集名称和封面只保存在本机。
class CloudDriveSubscriptionRepository extends KeyedSubscriptionRepository {
  CloudDriveSubscriptionRepository(super.database, super.removal);

  static CloudFolder? folderOf(db.Collection row) =>
      switch ((row.cloudProvider, row.cloudAccountId, row.cloudFolderPath)) {
        (final provider?, final accountId?, final path?) => (
          provider: provider,
          accountId: accountId,
          path: path,
        ),
        _ => null,
      };

  @override
  String get source => CollectionSource.cloudDrive.storageValue;

  @override
  String get entityType => cloudDriveSubscriptionEntityType;

  @override
  String get keyField => 'folderKey';

  @override
  String? syncKeyOf(db.Collection row) => switch (folderOf(row)) {
    final folder? => CloudDriveSyncKey.of(folder),
    null => null,
  };

  @override
  String? syncKeyOfCollection(Collection collection) =>
      switch (collection.cloudFolder) {
        final folder? => CloudDriveSyncKey.of(folder),
        null => null,
      };

  @override
  bool isSameLocalOnly(db.Collection row, Collection collection) =>
      collection.cloudFolder != null && folderOf(row) == collection.cloudFolder;

  @override
  db.CollectionsCompanion rowOf(Collection collection, String? userId) {
    final folder = collection.cloudFolder;
    if (folder == null) throw ArgumentError('网盘合集缺少目录');
    return _row(
      id: collection.id,
      name: collection.name,
      createdDate: collection.createdDate,
      folder: folder,
      userId: userId,
    );
  }

  @override
  db.CollectionsCompanion placeholderOf(String key, String userId) {
    final folder = CloudDriveSyncKey.parse(key);
    if (folder == null) throw const FormatException('网盘订阅自然键无效');
    return _row(
      id: const Uuid().v4(),
      name: CloudDriveSyncKey.defaultName(folder),
      createdDate: DateTime.now(),
      folder: folder,
      userId: userId,
    );
  }

  db.CollectionsCompanion _row({
    required String id,
    required String name,
    required DateTime createdDate,
    required CloudFolder folder,
    required String? userId,
  }) => db.CollectionsCompanion.insert(
    id: id,
    name: name,
    createdDate: createdDate,
    updatedAt: createdDate,
    source: Value(source),
    syncOwnerUserId: Value(userId),
    cloudProvider: Value(folder.provider),
    cloudAccountId: Value(folder.accountId),
    cloudFolderPath: Value(folder.path),
  );
}
