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
    expect(find.text('尚未设置英语水平'), findsOneWidget);
    expect(find.text('去测评'), findsOneWidget);
    expect(find.textContaining('开始测评'), findsOneWidget);
    expect(find.text('手动设置'), findsOneWidget);
    expect(find.text('几乎听不懂英语'), findsNothing, reason: '选项只在弹窗中显示');

    container
        .read(englishLevelProvider.notifier)
        .saveAssessment(low: EnglishLevel.b1, high: EnglishLevel.b2);
    await tester.pump();
    expect(find.text('B1～B2'), findsNWidgets(2));
    // 日期只在水平页显示，入口不显示。
    expect(find.text('上次测评：2026年12月25日'), findsOneWidget);
    expect(find.text('能听懂熟悉话题的主要内容'), findsOneWidget);
    expect(find.text('能听懂较复杂的对话和长篇表达'), findsNothing);
    expect(find.textContaining('再次测评'), findsOneWidget);
  });

  testWidgets('在弹窗中手动设置：取消不改动，确定后生效', (tester) async {
    final container = await pump(tester);
    container
        .read(englishLevelProvider.notifier)
        .saveAssessment(low: EnglishLevel.b1, high: EnglishLevel.b2);
    await tester.pump();
    final assessed = container.read(englishLevelProvider);

    await tester.tap(find.text('手动设置'));
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, '确认');
    expect(tester.widget<FilledButton>(confirm).enabled, isFalse);
    await tester.tap(find.text('能听懂慢速、简单的日常对话'));
    await tester.pump();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(container.read(englishLevelProvider), same(assessed));

    await tester.tap(find.text('手动设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('能听懂慢速、简单的日常对话'));
    await tester.pump();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('由你手动设置'), findsOneWidget);
    expect(find.text('英语水平已设为 A2'), findsOneWidget);
    expect(container.read(englishLevelProvider)?.low, EnglishLevel.a2);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('弹窗默认选中当前等级，直接确定不改变测评结果的来源', (tester) async {
    final container = await pump(tester);
    container
        .read(englishLevelProvider.notifier)
        .saveAssessment(low: EnglishLevel.c1Plus, high: EnglishLevel.c1Plus);
    await tester.pump();
    final assessed = container.read(englishLevelProvider);
    await tester.tap(find.text('手动设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '确认'));
    await tester.pumpAndSettle();
    expect(container.read(englishLevelProvider), same(assessed));
  });

  testWidgets('测评关闭时仍可手动设置', (tester) async {
    final container = await pump(tester, canAssess: false);
    expect(find.textContaining('开始测评'), findsNothing);
    expect(find.text('去测评'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, '手动设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('几乎听不懂英语'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '确认'));
    await tester.pump();
    expect(container.read(englishLevelProvider)?.low, EnglishLevel.preA1);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('弹窗内容可滚动时，选项与按钮之间保留间距', (tester) async {
    await pump(tester, size: const Size(390, 600));
    await tester.ensureVisible(find.text('手动设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('手动设置'));
    await tester.pumpAndSettle();

    final scrollable = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(Scrollable),
    );
    expect(
      tester.state<ScrollableState>(scrollable).position.maxScrollExtent,
      greaterThan(0),
    );
    final confirm = find.widgetWithText(FilledButton, '确认');
    expect(
      tester.getRect(confirm).top - tester.getRect(scrollable).bottom,
      greaterThanOrEqualTo(16),
    );
  });

  testWidgets('小屏、两倍字号下页面和弹窗不溢出', (tester) async {
    final container = await pump(
      tester,
      textScale: 2,
      size: const Size(320, 900),
    );
    expect(tester.takeException(), isNull);
    container
        .read(englishLevelProvider.notifier)
        .saveAssessment(low: EnglishLevel.b2, high: EnglishLevel.c1Plus);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('手动设置'),
      80,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('手动设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('手动设置'));
    await tester.pumpAndSettle();
    expect(find.text('选择你的英语水平'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
