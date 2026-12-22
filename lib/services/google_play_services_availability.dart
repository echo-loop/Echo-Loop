import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_logger.dart';

const _channel = MethodChannel('top.echo-loop/google_services');

/// 检测当前 Android 设备的 Google Play services 是否可用。
///
/// 各功能对版本的要求不同：调用方有明确要求时传入 [minVersion]（版本号），
/// 不传则按 Play services SDK 的默认最低版本判断。
/// 非 Android 平台没有 Play services，直接返回 false；缺失、被禁用、版本过低
/// 或检测失败也都视为不可用。
Future<bool> isGooglePlayServicesAvailable({int? minVersion}) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;

  try {
    final result = await _channel.invokeMapMethod<String, Object?>(
      'isGooglePlayServicesAvailable',
      {'minVersion': minVersion},
    );
    final isAvailable = result?['available'] == true;
    AppLogger.log(
      'GMS',
      'Google Play 服务检测 available=$isAvailable status=${result?['status']} '
          'installedVersion=${result?['installedVersion']} '
          'minVersion=${result?['minVersion']}',
    );
    return isAvailable;
  } on PlatformException catch (error) {
    AppLogger.log(
      'GMS',
      'Google Play 服务检测失败 code=${error.code} message=${error.message}',
    );
    return false;
  } on MissingPluginException catch (error) {
    AppLogger.log('GMS', 'Google Play 服务检测通道未注册: $error');
    return false;
  }
}
