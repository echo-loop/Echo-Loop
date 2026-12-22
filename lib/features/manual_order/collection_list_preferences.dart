import 'package:shared_preferences/shared_preferences.dart';

import 'collection_order_key.dart';
import 'manual_order.dart';

/// 合集列表的排序方式与手动顺序，负责本机读写以及与偏好同步文档的转换。
class CollectionListPreferences {
  const CollectionListPreferences(this._preferences);

  final SharedPreferences _preferences;

  static const _sortTypeKey = 'collection_sort_type';
  static const _manualOrderKey = 'collection_manual_order';

  /// 排序方式支持同步之后，用户是否选择过（或从云端收到过）排序方式。
  ///
  /// 旧版本留下的值不上传：否则较晚升级的设备会用旧选择覆盖其它设备刚调整的排序。
  static const _sortTypeSyncableKey = 'collection_sort_type_syncable';

  static const _sortTypeField = 'collectionSortType';
  static const _orderField = 'collectionOrder';

  /// 上传的条目上限，避免异常数据撑大整份偏好文档，导致其它偏好也无法同步。
  static const _maxSyncedKeys = 1000;

  String? get sortType => _preferences.getString(_sortTypeKey);

  List<String> get manualOrder =>
      _preferences.getStringList(_manualOrderKey) ?? const [];

  Future<void> saveSortType(String value) async {
    await _preferences.setString(_sortTypeKey, value);
    await _preferences.setBool(_sortTypeSyncableKey, true);
  }

  Future<void> saveManualOrder(List<String> keys) async {
    await _preferences.setStringList(_manualOrderKey, keys);
  }

  /// 写入同步文档的字段。未设置过的值不写出，避免被误判为本机修改而覆盖其它设备。
  Map<String, Object?> captureForSync() {
    final storedSortType = sortType;
    final syncedOrder = manualOrder
        .where(CollectionOrderKey.isSynced)
        .take(_maxSyncedKeys)
        .toList();
    return {
      if (storedSortType != null &&
          _preferences.getBool(_sortTypeSyncableKey) == true)
        _sortTypeField: storedSortType,
      if (syncedOrder.isNotEmpty) _orderField: syncedOrder,
    };
  }

  /// 应用同步文档。云端没有的字段清回未设置状态；自建合集的本机顺序始终保留。
  Future<void> applyFromSync(Map<String, Object?> fields) async {
    final remoteSortType = fields[_sortTypeField];
    if (remoteSortType is String) {
      await saveSortType(remoteSortType);
    } else if (_preferences.getBool(_sortTypeSyncableKey) == true) {
      await _preferences.remove(_sortTypeKey);
      await _preferences.remove(_sortTypeSyncableKey);
    }

    final remoteOrder = fields[_orderField];
    final syncedKeys = remoteOrder is List
        ? remoteOrder
              .whereType<String>()
              .where(CollectionOrderKey.isSynced)
              .toList()
        : const <String>[];
    final next = syncedKeys.isEmpty
        ? manualOrder.where((key) => !CollectionOrderKey.isSynced(key)).toList()
        : mergeManualOrder(previous: manualOrder, reordered: syncedKeys);
    if (next.isEmpty) {
      await _preferences.remove(_manualOrderKey);
    } else {
      await saveManualOrder(next);
    }
  }
}
