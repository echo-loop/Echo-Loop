import 'package:echo_loop/features/mini_player/domain/mini_window_geometry.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const main = ScreenWorkArea(
    bounds: Rect.fromLTWH(0, 25, 1440, 800),
    scale: 1,
  );
  const external = ScreenWorkArea(
    bounds: Rect.fromLTWH(1440, 0, 3840, 2080),
    scale: 2,
  );
  const mainWindow = Rect.fromLTWH(100, 100, 1100, 700);
  const size = Size(240, 100);

  Rect? resolve(
    Rect? saved, {
    Rect mainWindowBounds = mainWindow,
    List<ScreenWorkArea> workAreas = const [main, external],
  }) => resolveMiniWindowBounds(
    size: size,
    savedBounds: saved,
    mainWindowBounds: mainWindowBounds,
    workAreas: workAreas,
  );

  test('首次打开放在主窗口所在屏幕右下角，尺寸按该屏幕缩放比换算', () {
    expect(
      resolve(null),
      const Rect.fromLTWH(1440 - 24 - 240, 825 - 24 - 100, 240, 100),
    );
    expect(
      resolve(null, mainWindowBounds: mainWindow.shift(const Offset(2000, 0))),
      const Rect.fromLTWH(5280 - 48 - 480, 2080 - 48 - 200, 480, 200),
    );
  });

  test('沿用上次位置：靠右时固定右下角，靠左时固定左下角', () {
    expect(
      resolve(const Rect.fromLTWH(1300, 700, 44, 44)),
      const Rect.fromLTWH(1104, 644, 240, 100),
    );
    expect(
      resolve(const Rect.fromLTWH(50, 700, 44, 44)),
      const Rect.fromLTWH(50, 644, 240, 100),
    );
  });

  test('上次位置部分超出屏幕时收回可用区域内', () {
    expect(
      resolve(const Rect.fromLTWH(1250, 0, 240, 100), workAreas: const [main]),
      const Rect.fromLTWH(1200, 25, 240, 100),
    );
  });

  test('上次所在屏幕已断开时回到默认位置', () {
    expect(
      resolve(
        const Rect.fromLTWH(3000, 500, 480, 200),
        workAreas: const [main],
      ),
      const Rect.fromLTWH(1176, 701, 240, 100),
    );
  });
}
