import 'package:echo_loop/features/mini_player/data/mini_window_bounds_store.dart';
import 'package:echo_loop/features/mini_player/domain/mini_window_geometry.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('各布局共用宽度、分别记住高度，圆球不影响记录', () async {
    SharedPreferences.setMockInitialValues({});
    final store = MiniWindowBoundsStore(await SharedPreferences.getInstance());
    const bounds = Rect.fromLTWH(0, 0, 400, 150);

    await store.write(MiniWindowLayout.compact, bounds, const Size(400, 150));
    expect(store.readSize(MiniWindowLayout.compact), const Size(400, 150));
    expect(store.readSize(MiniWindowLayout.video), const Size(400, 135));
    expect(store.readSize(MiniWindowLayout.controls), const Size(400, 72));

    await store.write(MiniWindowLayout.orb, bounds, const Size(44, 44));
    expect(store.readSize(MiniWindowLayout.orb), const Size(44, 44));
    expect(store.readSize(MiniWindowLayout.compact), const Size(400, 150));
  });
}
