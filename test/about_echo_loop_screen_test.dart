import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/models/app_update_info.dart';
import 'package:echo_loop/providers/app_update_provider.dart';
import 'package:echo_loop/providers/package_info_provider.dart';
import 'package:echo_loop/screens/about_echo_loop_screen.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  testWidgets('帮助与支持各行标题左对齐', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appUpdateProvider.overrideWithBuild(
            (ref, notifier) => const AppUpdateInitial(),
          ),
          packageInfoProvider.overrideWithValue(
            PackageInfo(
              appName: 'Echo Loop',
              packageName: 'test',
              version: '1',
              buildNumber: '1',
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const AboutEchoLoopScreen(),
        ),
      ),
    );
    expect(find.text('意见反馈'), findsNothing);
    final left = tester.getTopLeft(find.text('FAQ')).dx;
    for (final label in ['反馈与建议', '检查更新']) {
      expect(tester.getTopLeft(find.text(label)).dx, left, reason: label);
    }
  });
}
