import 'dart:async';

import 'package:echo_loop/features/english_level/data/english_level_api.dart';
import 'package:echo_loop/features/english_level/domain/english_level.dart';
import 'package:echo_loop/features/english_level/providers/english_level_provider.dart';
import 'package:echo_loop/features/guided_lesson/data/guided_lesson_store.dart';
import 'package:echo_loop/features/level_assessment/data/reminder_store.dart';
import 'package:echo_loop/features/level_assessment/widgets/assessment_reminder.dart';
import 'package:echo_loop/features/level_assessment/widgets/assessment_reset_tile.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart';
import 'package:echo_loop/features/remote_config/remote_config.dart';
import 'package:echo_loop/features/remote_config/remote_config_providers.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/providers/time_provider.dart';
import 'package:echo_loop/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/mock_providers.dart';

class _Remote extends Mock implements EnglishLevelRemoteDataSource {}

void main() {
  late SharedPreferences preferences;
  late _Remote remote;
  late DateTime now;
  late WidgetRef ref;
  late BuildContext context;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    remote = _Remote();
    now = DateTime(2026, 12, 25);
    when(() => remote.fetch()).thenAnswer((_) async => null);
  });

  Future<void> pump(
    WidgetTester tester, {
    bool isEnabled = true,
    String? userId,
  }) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: Consumer(
              builder: (consumerContext, consumerRef, _) {
                context = consumerContext;
                ref = consumerRef;
                return const AssessmentResetTile(leading: Icon(Icons.replay));
              },
            ),
          ),
        ),
        GoRoute(
          path: AppRoutes.levelAssessment,
          builder: (_, state) => Text('测评页 ${state.extra}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          analyticsOverride(),
          sharedPreferencesProvider.overrideWithValue(preferences),
          englishLevelApiProvider.overrideWithValue(remote),
          nowProvider.overrideWithValue(() => now),
          remoteFeatureEnabledProvider(RemoteFeature.levelAssessment)
              .overrideWithValue(isEnabled),
        ],
        child: MaterialApp.router(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    unawaited(ref.read(englishLevelProvider.notifier).onAccountChanged(userId));
    await tester.pump();
  }

  Future<bool> show(WidgetTester tester, {bool canPresent = true}) async {
    final result = maybeShowAssessmentReminder(
      context,
      ref,
      canPresent: () => canPresent,
    );
    await tester.pumpAndSettle();
    final later = find.text('稍后');
    if (later.evaluate().isNotEmpty) await tester.tap(later);
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('选择稍后，三天后再提醒，最多三次', (tester) async {
    await pump(tester);
    expect(await show(tester), isTrue);
    expect(await show(tester), isFalse);
    for (final expected in [true, true, false]) {
      now = now.add(const Duration(days: 3));
      expect(await show(tester), expected);
    }
    expect(ReminderStore(preferences).read().shownCount, 3);
  });

  testWidgets('在开发者选项重置后，已有水平的账号会重新收到提醒', (tester) async {
    UserEnglishLevel? saved = UserEnglishLevel(
      low: EnglishLevel.b1,
      high: EnglishLevel.b1,
      source: EnglishLevelSource.manual,
      setAt: now,
    );
    when(() => remote.fetch()).thenAnswer((_) async => saved);
    when(() => remote.delete()).thenAnswer((_) async => saved = null);
    await ReminderStore(preferences).recordShown(now);
    await pump(tester, userId: 'user');
    expect(await show(tester), isFalse);

    await tester.tap(find.text('重置英语水平测评'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    verifyNever(() => remote.delete());

    await tester.tap(find.text('重置英语水平测评'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重置'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(await show(tester), isTrue);
    expect(
      GuidedLessonStore(preferences).read(),
      GuidedLessonRecord.reset,
      reason: '精听引导也可以重新体验',
    );
  });

  testWidgets('选择开始后进入测评', (tester) async {
    await pump(tester);
    unawaited(
      maybeShowAssessmentReminder(context, ref, canPresent: () => true),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始测评'));
    await tester.pumpAndSettle();
    expect(find.text('测评页 AssessmentSource.reminder'), findsOneWidget);
  });

  testWidgets('账号在其他设备已有水平，或暂时无法确认时，不提醒也不计次数', (tester) async {
    when(() => remote.fetch()).thenThrow(Exception('offline'));
    await pump(tester, userId: 'user');
    expect(await show(tester), isFalse);
    when(() => remote.fetch()).thenAnswer(
      (_) async => UserEnglishLevel(
        low: EnglishLevel.b1,
        high: EnglishLevel.b1,
        source: EnglishLevelSource.manual,
        setAt: now,
      ),
    );
    expect(await show(tester), isFalse);
    expect(ReminderStore(preferences).read().shownCount, 0);
  });

  testWidgets('功能关闭或首页不可见时不提醒', (tester) async {
    await pump(tester, isEnabled: false);
    expect(await show(tester), isFalse);
    await pump(tester);
    expect(await show(tester, canPresent: false), isFalse);
    expect(ReminderStore(preferences).read().shownCount, 0);
  });
}
