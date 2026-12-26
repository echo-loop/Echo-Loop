import 'package:echo_loop/features/english_level/domain/english_level.dart';
import 'package:echo_loop/features/english_level/providers/english_level_provider.dart';
import 'package:echo_loop/features/english_level/screens/english_level_screen.dart';
import 'package:echo_loop/features/english_level/widgets/english_level_tile.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart';
import 'package:echo_loop/features/remote_config/remote_config.dart';
import 'package:echo_loop/features/remote_config/remote_config_providers.dart';
import 'package:echo_loop/providers/time_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_app.dart';

void main() {
  late SharedPreferences preferences;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
  });

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    bool canAssess = true,
    double textScale = 1,
    Size size = const Size(390, 1200),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      createTestApp(
        const Column(
          children: [
            Material(child: EnglishLevelTile()),
            Expanded(child: EnglishLevelScreen()),
          ],
        ),
        locale: const Locale('zh'),
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          nowProvider.overrideWithValue(() => DateTime(2026, 12, 25, 10)),
          remoteFeatureEnabledProvider(RemoteFeature.levelAssessment)
              .overrideWithValue(canAssess),
        ],
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(EnglishLevelScreen)),
    );
  }

  testWidgets('未设置时提示去测评，得出结果后显示范围和日期', (tester) async {
    final container = await pump(tester);
    expect(find.text('未设置'), findsNWidgets(2));
    expect(find.text('去测评'), findsOneWidget);
    expect(find.text('开始测评'), findsOneWidget);

    container
        .read(englishLevelProvider.notifier)
        .saveAssessment(low: EnglishLevel.b1, high: EnglishLevel.b2);
    await tester.pump();
    expect(find.text('B1～B2'), findsNWidgets(2));
    expect(find.text('上次测评：2026年12月25日'), findsNWidgets(2));
    expect(find.text('来自听力测评'), findsOneWidget);
    expect(find.text('重新测评'), findsOneWidget);
  });

  testWidgets('自行选择后可以撤销，恢复原来的测评结果', (tester) async {
    final container = await pump(tester);
    container
        .read(englishLevelProvider.notifier)
        .saveAssessment(low: EnglishLevel.b1, high: EnglishLevel.b2);
    await tester.pump();
    await tester.tap(find.text('能听懂慢速的日常对话'));
    await tester.pumpAndSettle();
    expect(find.text('由你自行选择'), findsOneWidget);
    expect(find.text('英语水平已设为 A2'), findsOneWidget);
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(find.text('B1～B2'), findsNWidgets(2));
    expect(find.text('来自听力测评'), findsOneWidget);
  });

  testWidgets('测评关闭时仍可自行选择', (tester) async {
    final container = await pump(tester, canAssess: false);
    expect(find.text('开始测评'), findsNothing);
    expect(find.text('去测评'), findsNothing);
    await tester.tap(find.text('几乎听不懂英语'));
    await tester.pump();
    expect(container.read(englishLevelProvider)?.low, EnglishLevel.preA1);
    await tester.pumpAndSettle();
  });

  testWidgets('小屏、两倍字号下不溢出', (tester) async {
    await pump(tester, textScale: 2, size: const Size(320, 900));
    expect(tester.takeException(), isNull);
  });
}
