import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/features/daily_goal_check_in/providers/daily_check_in_share_presentation_provider.dart';
import 'package:echo_loop/features/english_level/data/english_level_api.dart';
import 'package:echo_loop/features/english_level/providers/english_level_provider.dart';
import 'package:echo_loop/features/local_account/data/last_account_store.dart';
import 'package:echo_loop/features/local_account/domain/last_signed_in_account.dart';
import 'package:echo_loop/features/local_account/providers/local_account_providers.dart';
import 'package:echo_loop/features/local_account/widgets/account_switch_gate.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import 'package:echo_loop/features/user_preferences/data/user_preferences_sync_service.dart';
import 'package:echo_loop/features/user_preferences/providers/user_preferences_sync_providers.dart';
import 'package:echo_loop/features/user_sync/application/user_sync_service.dart';
import 'package:echo_loop/features/user_sync/providers/user_sync_providers.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _SyncService extends Mock implements UserSyncService {}

class _PreferencesSync extends Mock implements UserPreferencesSyncService {}

class _AuthController extends Mock implements AuthController {}

class _LevelRemote extends Mock implements EnglishLevelRemoteDataSource {}

final _newSession = Session(
  accessToken: 'token-b',
  tokenType: 'bearer',
  user: User(
    id: 'user-b',
    appMetadata: const {'provider': 'email'},
    userMetadata: const {},
    aud: 'authenticated',
    email: 'bob@example.test',
    createdAt: '2026-01-01T00:00:00Z',
  ),
);

void main() {
  late ProviderContainer container;
  late _SyncService sync;
  late _PreferencesSync preferencesSync;
  late _AuthController auth;
  late _LevelRemote levelRemote;
  late int resets;

  Future<void> pumpGate(WidgetTester tester, {Object? resetFailure}) async {
    resets = 0;
    sync = _SyncService();
    preferencesSync = _PreferencesSync();
    auth = _AuthController();
    levelRemote = _LevelRemote();
    when(() => levelRemote.fetch()).thenAnswer((_) async => null);
    when(() => sync.onSessionChanged(any())).thenAnswer((_) async {});
    when(() => preferencesSync.onSessionChanged(any()))
        .thenAnswer((_) async {});
    when(() => auth.signOut()).thenAnswer((_) async {});
    SharedPreferences.setMockInitialValues({
      lastSignedInAccountPreferenceKey: const LastSignedInAccount(
        userId: 'user-a',
        email: 'alice@example.test',
      ).encode(),
    });
    final preferences = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        supabaseSessionProvider.overrideWithValue(AsyncData(_newSession)),
        userSyncServiceProvider.overrideWithValue(sync),
        userPreferencesSyncServiceProvider.overrideWithValue(preferencesSync),
        authControllerProvider.overrideWithValue(auth),
        englishLevelApiProvider.overrideWithValue(levelRemote),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: AccountSwitchGate(
              resetData: (_) async {
                resets++;
                if (resetFailure != null) throw resetFailure;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  LocalAccountController controller() =>
      container.read(localAccountProvider.notifier);
  LocalAccountState state() => container.read(localAccountProvider);

  Future<void> drainToast(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  testWidgets('登录其它账号时提示清空本机数据；取消则退出新账号，归属不变', (tester) async {
    await pumpGate(tester);
    expect(controller().resolveSession(_newSession), isNull);
    await tester.pumpAndSettle();
    expect(find.text('切换账号'), findsOneWidget);
    expect(find.textContaining('al***@example.test'), findsOneWidget);

    // 待确认期间记录打卡分享，也不能提前为新账号启动偏好同步。
    container
        .read(dailyShareDialogPresentationProvider)
        .didShow('user-b', '2026-12-28');
    await tester.pumpAndSettle();
    verifyNever(() => preferencesSync.onSessionChanged(any()));

    await tester.tap(find.text('取消登录'));
    await tester.pumpAndSettle();
    verify(() => auth.signOut()).called(1);
    expect(resets, 0);
    expect(state().switchCandidateUserId, isNull);
    expect(state().owner?.userId, 'user-a');
    verifyNever(() => sync.onSessionChanged(any()));
    verifyNever(() => preferencesSync.onSessionChanged(any()));
    verifyNever(() => levelRemote.fetch());
  });

  testWidgets('确认后清空本机数据，新账号成为归属账号并启动同步', (tester) async {
    await pumpGate(tester);
    controller().resolveSession(_newSession);
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空并继续'));
    await tester.pump();
    await tester.pump();
    expect(resets, 1);
    expect(state().owner?.userId, 'user-b');
    expect(state().switchCandidateUserId, isNull);
    verify(() => sync.onSessionChanged('user-b')).called(1);
    verify(() => preferencesSync.onSessionChanged('user-b')).called(1);
    verify(() => levelRemote.fetch()).called(1);
    verifyNever(() => auth.signOut());
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('已切换账号，本机数据已清空'), findsOneWidget);
    await drainToast(tester);
  });

  testWidgets('清空失败时提示并退出新账号，归属不变', (tester) async {
    await pumpGate(tester, resetFailure: StateError('模拟删除失败'));
    controller().resolveSession(_newSession);
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空并继续'));
    await tester.pump();
    await tester.pump();
    expect(resets, 1);
    verify(() => auth.signOut()).called(1);
    expect(state().owner?.userId, 'user-a');
    expect(state().switchCandidateUserId, isNull);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('清空本机数据失败，已退出新账号，请重试'), findsOneWidget);
    await drainToast(tester);
  });
}
