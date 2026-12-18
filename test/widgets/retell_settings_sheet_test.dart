import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/models/retell_settings.dart';
import 'package:echo_loop/providers/learning_session/retell_player_provider.dart';
import 'package:echo_loop/widgets/retell/retell_settings_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/mock_providers.dart';
import '../helpers/test_app.dart';

void main() {
  Widget createTestWidget({bool isAuthenticated = false}) {
    return createTestApp(
      Builder(
        builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () => showRetellSettingsSheet(context),
            child: const Text('Open Settings'),
          ),
        ),
      ),
      overrides: [
        retellPlayerProvider.overrideWith(() => TestRetellPlayer()),
        isAuthenticatedProvider.overrideWithValue(isAuthenticated),
      ],
    );
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.text('Open Settings'));
    await tester.pumpAndSettle();
  }

  testWidgets('默认显示 1.0x 播放速度滑块', (tester) async {
    await tester.pumpWidget(createTestWidget());
    await openSheet(tester);

    expect(find.text('Playback Speed'), findsOneWidget);
    expect(find.text('1.0x'), findsAtLeast(1));
    final slider = tester.widget<Slider>(find.byType(Slider).last);
    expect(slider.value, 6.0);
    expect(slider.min, 0);
    expect(slider.max, 12.0);
    expect(slider.divisions, 12);
  });

  testWidgets('重复次数包含新增档位和 Infinite ∞ 选项', (tester) async {
    await tester.pumpWidget(createTestWidget());
    await openSheet(tester);

    await tester.tap(find.byIcon(Icons.arrow_drop_down).first);
    await tester.pumpAndSettle();
    expect(find.text('Infinite ∞'), findsWidgets);
    for (final count in [20, 30, 40, 50]) {
      expect(find.text('$count'), findsOneWidget);
    }
  });

  testWidgets('滑块更新复述速度设置', (tester) async {
    await tester.pumpWidget(createTestWidget());
    await openSheet(tester);

    tester.widget<Slider>(find.byType(Slider).last).onChanged!(8);
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.text('Playback Speed')),
    );
    expect(container.read(retellPlayerProvider).settings.playbackSpeed, 1.2);
    expect(find.text('1.2x'), findsOneWidget);
  });

  testWidgets('小视口滚动内容后仍可通过固定关闭按钮关闭', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 320));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(createTestWidget());
    await openSheet(tester);

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -160),
    );
    await tester.pumpAndSettle();

    final closeButton = find.byKey(const Key('settings-sheet-close'));
    expect(closeButton, findsOneWidget);
    await tester.tap(closeButton);
    await tester.pumpAndSettle();
    expect(closeButton, findsNothing);
  });

  group('复述模式分段单选', () {
    RetellPromptLanguage promptLanguage(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.text('Playback Speed')))
            .read(retellPlayerProvider)
            .settings
            .promptLanguage;

    Future<void> tapTranslation(WidgetTester tester) async {
      final translation = find.text('Translation');
      await tester.ensureVisible(translation);
      await tester.pumpAndSettle();
      await tester.tap(translation);
      await tester.pumpAndSettle();
    }

    testWidgets('未登录点「看译文」弹登录提示，取消后仍停留在看英文', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await openSheet(tester);
      expect(promptLanguage(tester), RetellPromptLanguage.original);

      await tapTranslation(tester);
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(promptLanguage(tester), RetellPromptLanguage.original);
    });

    testWidgets('已登录点「看译文」直接切换', (tester) async {
      await tester.pumpWidget(createTestWidget(isAuthenticated: true));
      await openSheet(tester);

      await tapTranslation(tester);

      expect(find.byType(AlertDialog), findsNothing);
      expect(promptLanguage(tester), RetellPromptLanguage.translation);
    });
  });
}
