import 'package:echo_loop/features/account_usage/domain/account_usage.dart';
import 'package:echo_loop/features/account_usage/providers/account_usage_provider.dart';
import 'package:echo_loop/features/account_usage/screens/account_usage_screen.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

AccountUsage _usage() => AccountUsage(
  plan: 'free',
  periods: [
    CreditPeriodUsage(
      type: 'weekly',
      resetAt: DateTime.utc(2026, 12, 1, 2, 30),
      limit: 100,
      used: 50,
    ),
  ],
);

Future<void> _pumpScreen(
  WidgetTester tester,
  Override override, {
  bool largeTextInDarkMode = false,
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [override],
      child: MaterialApp(
        locale: locale,
        supportedLocales: const [Locale('en'), Locale('zh')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: largeTextInDarkMode ? AppTheme.dark() : AppTheme.light(),
        builder: largeTextInDarkMode
            ? (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(2),
                  disableAnimations: true,
                ),
                child: child!,
              )
            : null,
        home: const AccountUsageScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('展示当前周期、百分比和重置时间', (tester) async {
    await _pumpScreen(
      tester,
      accountUsageProvider.overrideWith((ref) => Future.value(_usage())),
    );

    expect(find.text('Free plan'), findsOneWidget);
    expect(find.text('Current Week'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    final localReset = _usage().periods.single.resetAt.toLocal();
    final resetLabel = DateFormat.MMMd('en').add_jm().format(localReset);
    expect(find.text('Resets $resetLabel'), findsOneWidget);
    expect(find.text('Used: 50 / 100'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      0.5,
    );
  });

  testWidgets('中文窄屏和大字体显示本周用量', (tester) async {
    await tester.binding.setSurfaceSize(const Size(375, 550));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpScreen(
      tester,
      accountUsageProvider.overrideWith((ref) => Future.value(_usage())),
      largeTextInDarkMode: true,
      locale: const Locale('zh'),
    );

    expect(find.text('本周'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('已用 50 / 100'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('付费套餐显示会员名称', (tester) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final paidUsage = AccountUsage(plan: 'plus', periods: _usage().periods);

    await _pumpScreen(
      tester,
      accountUsageProvider.overrideWith((ref) => Future.value(paidUsage)),
    );

    expect(find.text(l10n.premiumTitle), findsOneWidget);
    expect(find.text(l10n.usagePlusDescription), findsOneWidget);
    expect(find.textContaining('Used:'), findsNothing);
    expect(find.text('Current Week'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('加载失败后点击重试会重新请求并展示数据', (tester) async {
    var requestCount = 0;
    await _pumpScreen(
      tester,
      accountUsageProvider.overrideWith((ref) {
        requestCount++;
        if (requestCount == 1) {
          return Future<AccountUsage?>.error(StateError('offline'));
        }
        return Future.value(_usage());
      }),
    );

    expect(find.text("Couldn't load usage. Tap to retry."), findsOneWidget);
    expect(find.text('Current Week'), findsNothing);

    await tester.tap(find.text("Couldn't load usage. Tap to retry."));
    await tester.pumpAndSettle();

    expect(requestCount, 2);
    expect(find.text('Current Week'), findsOneWidget);
  });
}
