import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/models/favorite_review_settings.dart';
import 'package:echo_loop/providers/favorite_review_settings_provider.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:echo_loop/widgets/review/favorite_auto_advance_prompt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _promptTitle = '收藏复习自动推进？';

class _ReviewEntry extends ConsumerWidget {
  const _ReviewEntry();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ElevatedButton(
      key: const Key('open-review'),
      onPressed: () =>
          maybePromptFavoriteAutoAdvance(context: context, ref: ref),
      child: const Text('进入复习'),
    );
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ProviderContainer> pumpEntry(
    WidgetTester tester, {
    FavoriteReviewSettings? initial,
  }) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    if (initial != null) {
      await container
          .read(favoriteReviewSettingsProvider.notifier)
          .update(initial);
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.light(),
          home: const Scaffold(body: _ReviewEntry()),
        ),
      ),
    );
    return container;
  }

  Future<void> tapEntry(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('open-review')));
    await tester.pumpAndSettle();
  }

  testWidgets('首次进入且为手动模式时弹窗询问，点击开启后切换为自动模式', (tester) async {
    final container = await pumpEntry(tester);
    await tapEntry(tester);
    expect(find.text(_promptTitle), findsOneWidget);

    await tester.tap(find.text('开启'));
    await tester.pumpAndSettle();

    final settings = container.read(favoriteReviewSettingsProvider);
    expect(settings.isAutoAdvance, isTrue);
    expect(settings.hasShownAutoAdvancePrompt, isTrue);
    expect(find.text(_promptTitle), findsNothing);
  });

  testWidgets('点击暂不开启保持手动，且之后不再询问', (tester) async {
    final container = await pumpEntry(tester);
    await tapEntry(tester);
    await tester.tap(find.text('暂不开启'));
    await tester.pumpAndSettle();

    final settings = container.read(favoriteReviewSettingsProvider);
    expect(settings.isAutoAdvance, isFalse);
    expect(settings.hasShownAutoAdvancePrompt, isTrue);

    await tapEntry(tester);
    expect(find.text(_promptTitle), findsNothing);
  });

  testWidgets('已是自动模式时不弹窗', (tester) async {
    await pumpEntry(
      tester,
      initial: const FavoriteReviewSettings(
        advanceMode: FavoriteReviewAdvanceMode.auto,
      ),
    );
    await tapEntry(tester);
    expect(find.text(_promptTitle), findsNothing);
  });

  testWidgets('已弹出过询问后不再弹窗', (tester) async {
    await pumpEntry(
      tester,
      initial: const FavoriteReviewSettings(hasShownAutoAdvancePrompt: true),
    );
    await tapEntry(tester);
    expect(find.text(_promptTitle), findsNothing);
  });
}
