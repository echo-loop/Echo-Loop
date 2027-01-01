import 'dart:math' as math;
import 'dart:ui';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/mini_window_geometry.dart';

/// 小窗上次位置和尺寸的本机存储。
///
/// 位置和尺寸与本机屏幕绑定，不参与账号偏好同步。
class MiniWindowBoundsStore {
  const MiniWindowBoundsStore(this._prefs);

  static const _boundsKey = 'mini_player_window_bounds';

  final SharedPreferences _prefs;

  static const _widthKey = 'mini_player_width';

  static String _heightKey(MiniWindowLayout layout) =>
      'mini_player_content_height_${layout.name}';

  /// 上次的内容范围（系统坐标）；没有记录或内容无效时返回 null。
  Rect? readBounds() {
    if (_readNumbers(_boundsKey, 4)
        case [final left, final top, final width, final height]
        when width > 0 && height > 0) {
      return Rect.fromLTWH(left, top, width, height);
    }
    return null;
  }

  /// [layout] 的内容尺寸（逻辑像素）。
  ///
  /// 除圆球外各布局共用一个宽度，切换内容时小窗不会忽宽忽窄；可缩放的布局各自记住
  /// 高度。没有记录时用默认值。
  Size readSize(MiniWindowLayout layout) {
    if (layout == MiniWindowLayout.orb) return layout.defaultSize;
    final width = _readLength(_widthKey) ?? layout.defaultSize.width;
    final height = layout.isResizable
        ? _readLength(_heightKey(layout)) ?? layout.defaultSize.height
        : layout.defaultSize.height;
    // 最小尺寸可能在升级后变大。
    return Size(
      math.max(width, layout.minimumSize.width),
      math.max(height, layout.minimumSize.height),
    );
  }

  /// 保存内容范围 [bounds]（系统坐标）和 [layout] 的尺寸 [size]（逻辑像素）。
  Future<bool> write(MiniWindowLayout layout, Rect bounds, Size size) async {
    final current = readSize(layout);
    final isOrb = layout == MiniWindowLayout.orb;
    final results = await Future.wait([
      _writeNumbers(_boundsKey, [
        bounds.left,
        bounds.top,
        bounds.width,
        bounds.height,
      ]),
      // 没有调整过时不保存，以后修改默认尺寸仍能生效。
      if (!isOrb && size.width != current.width)
        _writeNumbers(_widthKey, [size.width]),
      if (layout.isResizable && size.height != current.height)
        _writeNumbers(_heightKey(layout), [size.height]),
    ]);
    return results.every((isSaved) => isSaved);
  }

  /// 已保存的正数长度；没有记录或内容无效时返回 null。
  double? _readLength(String key) => switch (_readNumbers(key, 1)) {
    [final value] when value > 0 => value,
    _ => null,
  };

  List<double>? _readNumbers(String key, int length) {
    final values = _prefs
        .getStringList(key)
        ?.map(double.tryParse)
        .whereType<double>()
        .where((value) => value.isFinite)
        .toList();
    return values?.length == length ? values : null;
  }

  Future<bool> _writeNumbers(String key, List<double> values) =>
      _prefs.setStringList(key, [for (final value in values) '$value']);
}
