import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/audio_item.dart';
import '../../services/app_logger.dart';
import 'cloud_failure.dart';
import 'cloud_item_ref.dart';
import 'cloud_source.dart';

final cloudAccessProvider = Provider<CloudAccess>(CloudAccess.new);

/// 打开网盘素材前的授权判断，不含界面。
///
/// 界面统一通过 `ensureCloudAccess`（cloud_access_gate.dart）使用，不在各页面单独判断。
class CloudAccess {
  CloudAccess(this._ref);

  final Ref _ref;

  /// 校验需要请求网盘；超过该时长按网络失败处理，不让用户一直等待。
  static const _timeout = Duration(seconds: 6);

  /// 返回妨碍访问 [item] 的原因；非网盘素材和已下载的素材不需要授权，直接返回 null。
  Future<CloudFailure?> check(AudioItem item) async {
    final file = CloudItemRef.tryParse(item.podcastEnclosureUrl);
    if (file == null || item.isAudioReady) return null;
    final stopwatch = Stopwatch()..start();
    CloudFailure? failure;
    try {
      final source = _ref.read(cloudSourcesProvider)[file.provider];
      if (source == null) throw StateError('不支持的网盘 ${file.provider}');
      await source
          .authorize(file.accountId)
          .timeout(_timeout, onTimeout: () => throw CloudFailure.network);
    } catch (error) {
      failure = CloudFailure.from(error);
      if (failure == CloudFailure.unknown) {
        AppLogger.log('CloudAccess', '授权检查异常 类型=${error.runtimeType}');
      }
    }
    AppLogger.log(
      'CloudAccess',
      '授权检查完成 event=access_checked item=${item.id} provider=${file.provider} '
          'result=${failure?.name ?? 'granted'} '
          'durationMs=${stopwatch.elapsedMilliseconds}',
    );
    return failure;
  }
}
