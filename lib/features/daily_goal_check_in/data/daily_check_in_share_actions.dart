import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../services/temp_cleanup_service.dart';
import '../../../utils/save_file_dialog.dart';
import '../providers/daily_check_in_share_provider.dart';

abstract interface class DailyShareActions {
  Future<bool> save(PreparedDailyCheckInShare card);
  Future<void> share(PreparedDailyCheckInShare card, Rect origin);
}

final dailyShareActionsProvider = Provider<DailyShareActions>((ref) {
  // 换号后释放导出路径索引；系统正在使用的文件由过期清理接管。
  ref.watch(dailyShareUserIdProvider);
  ref.watch(dailyCheckInShareProvider.select((state) => state.card?.image));
  final actions = PlatformDailyShareActions();
  ref.onDispose(actions.clearMemoryCache);
  return actions;
});

class PlatformDailyShareActions implements DailyShareActions {
  static const _photoSaver = MethodChannel('top.echo-loop/photo_saver');
  Uint8List? _lastBytes;
  String? _lastPath;

  void clearMemoryCache() {
    _lastBytes = null;
    _lastPath = null;
  }

  @override
  Future<bool> save(PreparedDailyCheckInShare card) async {
    if (Platform.isAndroid) {
      // gal 只能写 Pictures，部分图库的「照片」页不展示，改由原生写入相机目录。
      // Android 9 及以前需要运行时授权，新系统直接返回 true。
      if (!await Gal.requestAccess()) {
        throw GalException(
          type: GalExceptionType.accessDenied,
          platformException: PlatformException(code: 'ACCESS_DENIED'),
          stackTrace: StackTrace.current,
        );
      }
      await _photoSaver.invokeMethod<void>('saveImage', {
        'bytes': card.image.pngBytes,
        'name': _name(card),
      });
      return true;
    }
    if (Platform.isIOS) {
      // iOS 写入自定义相册需要相册完整访问权限，保持只写入照片图库。
      await Gal.putImageBytes(card.image.pngBytes, name: _name(card));
      return true;
    }
    final path = await pickSavePath(fileName: '${_name(card)}.png');
    if (path == null) return false;
    await File(path).writeAsBytes(card.image.pngBytes, flush: true);
    return true;
  }

  @override
  Future<void> share(PreparedDailyCheckInShare card, Rect origin) async {
    await cleanupStaleDailyShareExportTemp();
    var path = _lastPath;
    if (!identical(_lastBytes, card.image.pngBytes) ||
        path == null ||
        !await File(path).exists()) {
      final directory = await (await getTemporaryDirectory()).createTemp(
        dailyShareExportTempPrefix,
      );
      path = '${directory.path}/${_name(card)}.png';
      await File(path).writeAsBytes(card.image.pngBytes, flush: true);
      _lastBytes = card.image.pngBytes;
      _lastPath = path;
    }
    await File('${File(path).parent.path}/$dailyShareExportLeaseName')
        .writeAsString('', flush: true);
    // 不在返回后删文件：macOS AirDrop 可能尚未读取图片。
    await Share.shareXFiles(
      [XFile(path, mimeType: 'image/png')],
      subject: 'Echo Loop',
      sharePositionOrigin: origin,
    );
  }

  String _name(PreparedDailyCheckInShare card) =>
      'Echo_Loop_${card.date.toIso8601String().substring(0, 10)}';
}
