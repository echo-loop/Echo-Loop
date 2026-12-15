import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/features/community_collections/data/community_collection_api.dart';
import 'package:echo_loop/features/community_collections/data/community_collection_repository.dart';
import 'package:echo_loop/features/user_sync/application/user_sync_service.dart';
import 'package:echo_loop/features/user_sync/data/account_study_data_cleaner.dart';
import 'package:echo_loop/features/user_sync/application/sync_manager.dart';
import 'package:echo_loop/features/user_sync/data/sync_repository.dart';
import 'package:echo_loop/features/user_sync/providers/user_sync_providers.dart';
import 'package:echo_loop/features/user_sync/widgets/user_sync_entry.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../integration_test/helpers/app_interaction_simulator.dart';
import 'memory_sync_server.dart';

/// 单一场景同时用于 widget 回归和已有原生交互模拟器入口。
void userSyncUiScenario({bool hasCloudHistory = false}) {
  testWidgets(hasCloudHistory ? '社区订阅三种策略显示及云端替换警告' : '社区订阅首次选择完整往返并保留安全确认日志', (
    tester,
  ) async {
    final database = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    final repository = SyncRepository(
      database: database,
      createClientId: () => 'ui-client',
    );
    final directory = Directory.systemTemp.createTempSync('user-sync-ui-');
    final apiDio = Dio();
    final collections = CommunityCollectionRepository(
      database: database,
      api: CommunityCollectionApi.withDio(apiDio),
      docsDir: () async => directory,
    );
    final server = MemoryServer()..version = hasCloudHistory ? 3 : 0;
    final service = UserSyncService(
      repository: repository,
      accountStudyData: AccountStudyDataCleaner(database: database),
      collections: collections,
      createRemote: (_) => server,
      currentUserId: () => 'user-a',
      refreshLocal: () async {},
      refreshContent: (_) async {},
    );
    final container = ProviderContainer(
      overrides: [userSyncServiceProvider.overrideWithValue(service)],
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.runAsync(() async {
        await service.dispose();
        await database.close();
        apiDio.close();
        directory.deleteSync(recursive: true);
      });
    });
    await tester.runAsync(() async {
      await database.collectionDao.upsert(
        CollectionsCompanion.insert(
          id: 'legacy',
          name: '旧订阅',
          source: const Value('community'),
          remoteId: const Value(collectionId),
          createdDate: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      );
      await service.onSessionChanged('user-a');
    });
    final simulator = AppInteractionSimulator(tester);
    await simulator.launch(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: ListView(children: [UserSyncTile(leading: Icon(Icons.sync))]),
          ),
        ),
      ),
    );
    await simulator.waitFor(find.widgetWithText(ListTile, '同步数据'));
    if (hasCloudHistory) {
      await simulator.tap(
        find.widgetWithText(ListTile, '同步数据'),
        action: 'open_initial_sync_choice',
      );
      expect(find.textContaining('当前只同步订阅关系'), findsOneWidget);
      expect(find.text('本机订阅 1 个 · 云端订阅 0 个'), findsOneWidget);
      expect(find.text('以云端为准'), findsOneWidget);
      expect(find.text('合并两端'), findsOneWidget);
      expect(find.text('以本机为准'), findsOneWidget);
      await simulator.tap(
        find.text('以云端为准'),
        action: 'select_cloud_subscriptions',
      );
      expect(find.textContaining('学习记录尚未上云'), findsOneWidget);
      final syncCompleted = service.states.firstWhere(
        (state) =>
            state.phase == SyncPhase.idle &&
            !state.awaitingChoice &&
            !state.isInitializing,
      );
      await tester.runAsync(() async {
        await simulator.tap(
          find.text('开始同步'),
          action: 'confirm_initial_sync_choice',
        );
        await syncCompleted.timeout(const Duration(seconds: 10));
      });
    } else {
      expect(find.byType(AlertDialog), findsNothing);
    }
    // 后台轮询可持续安排帧；等待明确业务目标，不要求原生窗口全局静止。
    await tester.pump(const Duration(milliseconds: 100));
    final client = await tester.runAsync(
      () => repository.getOrCreateClient('user-a'),
    );
    expect(client!.firstSyncCompleted, isTrue);
    expect(client.acknowledgedMutationId, hasCloudHistory ? 0 : 1);
    expect(server.subscribed, !hasCloudHistory);
    final messages = simulator.logsSinceLaunch
        .map((entry) => entry.message)
        .toList();
    final choice = messages.indexWhere(
      (message) => message.contains('event=initial_choice_saved'),
    );
    final completed = messages.indexWhere(
      (message) => message.contains('event=first_sync_completed'),
    );
    if (hasCloudHistory) expect(choice, greaterThanOrEqualTo(0));
    expect(completed, greaterThan(choice));
    expect(messages.any((message) => message.contains('同步业务失败')), isFalse);
  });
}
