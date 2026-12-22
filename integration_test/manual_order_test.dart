/// 手动排序的 macOS 交互测试。
///
/// 真实页面、真实数据库文件与真实 Provider，覆盖：
/// - 资源库拖动合集、边缘自动滚动，重新启动后顺序保持；
/// - 自建合集内拖动文件，切换到其它排序再切回时恢复，重新启动后顺序保持；
/// - 两台设备通过偏好同步服务交换订阅类合集的顺序，自建合集留在原位。
///
/// 数据库与文件在临时目录，偏好使用内存实现，云端由内存数据源代替，不触碰本机数据。
/// 每个关键状态截图到临时目录（日志 MANUAL_ORDER_SCREENSHOT=路径）。
///
/// 运行：flutter test integration_test/manual_order_test.dart -d macos --flavor dev
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart' as db;
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import 'package:echo_loop/features/user_preferences/data/local_user_preferences_store.dart';
import 'package:echo_loop/features/user_preferences/data/user_preferences_api.dart';
import 'package:echo_loop/features/user_preferences/data/user_preferences_sync_service.dart';
import 'package:echo_loop/features/user_preferences/domain/user_preferences_document.dart';
import 'package:echo_loop/features/user_preferences/domain/user_preferences_sync_events.dart';
import 'package:echo_loop/features/remote_config/remote_config.dart';
import 'package:echo_loop/features/user_region/user_region_bootstrapper.dart';
import 'package:echo_loop/features/user_region/user_region_providers.dart';
import 'package:echo_loop/providers/audio_library_provider.dart';
import 'package:echo_loop/providers/collection_provider.dart';
import 'package:echo_loop/screens/collection_detail_screen.dart';
import 'package:echo_loop/screens/library_screen.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:echo_loop/utils/time_format.dart';
import 'package:echo_loop/widgets/audio_list_view.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import '../test/helpers/test_app.dart';

const _captureKey = ValueKey('manual-order-capture');
final _handles = find.byKey(const ValueKey('reorder_drag_handle'));

/// 只保存一份文档并校验修订号的云端替身，行为与偏好接口的约定一致。
class _InMemoryCloud implements UserPreferencesRemoteDataSource {
  UserPreferencesDocument? document;
  int revision = 0;

  UserPreferencesApiResult get _current =>
      UserPreferencesApiResult(document: document, revision: revision);

  @override
  Future<UserPreferencesApiResult> getCurrent({int? knownRevision}) async =>
      _current;

  @override
  Future<UserPreferencesApiResult> replace({
    required UserPreferencesDocument document,
    required int expectedRevision,
  }) async {
    if (expectedRevision != revision) throw UserPreferencesConflict(_current);
    this.document = document;
    revision++;
    return _current;
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Directory appDir;
  final openDatabases = <db.AppDatabase>[];

  setUpAll(() async {
    initTimeago();
    if (Platform.isMacOS) {
      await windowManager.ensureInitialized();
      await windowManager.show();
      await windowManager.focus();
      await windowManager.setAlwaysOnTop(true);
    }
  });

  tearDownAll(() async {
    if (Platform.isMacOS) {
      await windowManager.setAlwaysOnTop(false);
      await windowManager.hide();
    }
  });

  setUp(() async {
    appDir = await Directory.systemTemp.createTemp('manual-order-test-');
    appDataDirectoryOverride = appDir;
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    for (final database in openDatabases) {
      await database.close();
    }
    openDatabases.clear();
    appDataDirectoryOverride = null;
    await appDir.delete(recursive: true);
  });

  db.AppDatabase openDatabase(String name) {
    final database = db.AppDatabase(
      NativeDatabase(
        File('${appDir.path}/$name.db'),
        setup: db.configureAppDatabaseConnection,
      ),
    );
    openDatabases.add(database);
    return database;
  }

  Future<void> closeDatabase(db.AppDatabase database) async {
    openDatabases.remove(database);
    await database.close();
  }

  Future<void> insertCollection(
    db.AppDatabase database,
    String id,
    int day, {
    String? name,
    String? podcastUrl,
    bool pinned = false,
  }) => database.collectionDao.upsert(
    db.CollectionsCompanion.insert(
      id: id,
      name: name ?? id,
      createdDate: DateTime(2026, 1, 1).add(Duration(days: day)),
      updatedAt: DateTime(2026),
      isPinned: Value(pinned),
      source: Value(podcastUrl == null ? 'local' : 'podcast'),
      podcastInputUrl: Value(podcastUrl),
      podcastMetaJson: Value(podcastUrl == null ? null : '{}'),
    ),
  );

  /// 挂载页面并从数据库加载数据；每次都是全新的 Provider 容器，相当于重新启动。
  Future<ProviderContainer> launch(
    WidgetTester tester,
    db.AppDatabase database,
    Widget screen,
  ) async {
    await tester.pumpWidget(const SizedBox.shrink());
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      RepaintBoundary(
        key: _captureKey,
        child: createTestScreen(
          screen,
          locale: const Locale('zh'),
          overrides: [
            appDatabaseProvider.overrideWithValue(database),
            sharedPreferencesProvider.overrideWithValue(preferences),
            userRegionBootstrapProvider.overrideWith(
              (ref) async => const UserRegionBootstrapResult(
                isChinaUser: false,
                source: UserRegionDecisionSource.systemFallback,
                remoteConfig: RemoteConfig.defaults,
              ),
            ),
            audioLibraryProvider.overrideWith(AudioLibrary.new),
            collectionListProvider.overrideWith(CollectionList.new),
          ],
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byWidget(screen)),
    );
    await container.read(audioLibraryProvider.notifier).loadLibrary();
    await container.read(collectionListProvider.notifier).loadCollections();
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> capture(WidgetTester tester, String name) async {
    expect(tester.takeException(), isNull);
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_captureKey),
    );
    final directory = await Directory(
      '${Directory.systemTemp.path}/manual-order-$pid',
    ).create(recursive: true);
    final file = File('${directory.path}/$name.png');
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await file.writeAsBytes(data!.buffer.asUint8List());
    // ignore: avoid_print
    print('MANUAL_ORDER_SCREENSHOT=${file.path}');
  }

  Future<void> chooseSort(
    WidgetTester tester,
    Finder button,
    String label,
  ) async {
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  /// 用鼠标按住 [target]，分段移动 [dy]。
  Future<TestGesture> startDrag(
    WidgetTester tester,
    Finder target,
    double dy,
  ) async {
    final gesture = await tester.startGesture(
      tester.getCenter(target),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 20; i++) {
      await gesture.moveBy(Offset(0, dy / 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    return gesture;
  }

  Future<void> drop(WidgetTester tester, TestGesture gesture) async {
    await gesture.up();
    await tester.pumpAndSettle();
  }

  void usePhoneSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  final librarySort = find.byWidgetPredicate(
    (widget) => widget is PopupMenuButton<CollectionSortType>,
  );
  List<String> names(ProviderContainer container) => [
    for (final c in container.read(collectionListProvider).collections) c.name,
  ];

  testWidgets('资源库拖动合集并自动滚动，重新启动后顺序保持', (tester) async {
    usePhoneSize(tester);
    var database = openDatabase('library');
    for (var i = 0; i < 30; i++) {
      await insertCollection(database, '合集$i', 30 - i, pinned: i == 0);
    }
    var container = await launch(tester, database, const LibraryScreen());

    await chooseSort(tester, librarySort, '手动排序');
    await capture(tester, '01_library_reorder');

    // 合集1 拖过两个条目。
    final step =
        tester.getCenter(_handles.at(2)).dy -
        tester.getCenter(_handles.at(1)).dy;
    final drag = await startDrag(tester, _handles.at(1), step * 2);
    await capture(tester, '02_library_dragging');
    await drop(tester, drag);
    expect(names(container).take(4), ['合集0', '合集2', '合集3', '合集1']);

    // 停在底部边缘，列表持续自动滚动，条目落到首屏之外。
    final position = tester
        .state<ScrollableState>(
          find
              .ancestor(of: find.text('合集2'), matching: find.byType(Scrollable))
              .first,
        )
        .position;
    final edgeDrag = await startDrag(
      tester,
      _handles.at(1),
      840 - tester.getCenter(_handles.at(1)).dy,
    );
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    while (position.pixels < position.maxScrollExtent - 1 &&
        DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(position.pixels, closeTo(position.maxScrollExtent, 1));
    await drop(tester, edgeDrag);
    expect(names(container).last, '合集2');
    await capture(tester, '03_library_auto_scrolled');

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(_handles, findsNothing);

    final saved = names(container);
    await closeDatabase(database);
    database = openDatabase('library');
    container = await launch(tester, database, const LibraryScreen());
    expect(
      container.read(collectionListProvider).sortType,
      CollectionSortType.manual,
    );
    expect(names(container), saved);
  });

  testWidgets('自建合集内拖动文件，切换排序可恢复，重新启动后保持', (tester) async {
    usePhoneSize(tester);
    var database = openDatabase('detail');
    await insertCollection(database, 'c1', 1);
    for (var i = 0; i < 5; i++) {
      await database
          .into(database.audioItems)
          .insert(
            db.AudioItemsCompanion.insert(
              id: 'a$i',
              name: '文件$i',
              addedDate: DateTime(2026, 1, 9 - i),
              updatedAt: DateTime(2026),
            ),
          );
    }
    await database.collectionDao.addAudios('c1', [
      for (var i = 0; i < 5; i++) 'a$i',
    ]);
    const screen = CollectionDetailScreen(collectionId: 'c1');
    await launch(tester, database, screen);
    final sortButton = find.byType(AudioSortButton);

    List<String> shown() {
      final names = [for (var i = 0; i < 5; i++) '文件$i'];
      return names..sort(
        (a, b) => tester
            .getTopLeft(find.text(a))
            .dy
            .compareTo(tester.getTopLeft(find.text(b)).dy),
      );
    }

    await chooseSort(tester, sortButton, '手动排序');
    final step =
        tester.getCenter(_handles.at(1)).dy -
        tester.getCenter(_handles.at(0)).dy;
    final drag = await startDrag(tester, find.text('文件4'), -step * 3);
    await capture(tester, '04_detail_dragging');
    await drop(tester, drag);
    const manual = ['文件0', '文件4', '文件1', '文件2', '文件3'];
    expect(shown(), manual);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();

    await chooseSort(tester, sortButton, '名称 (Z-A)');
    expect(shown(), ['文件4', '文件3', '文件2', '文件1', '文件0']);
    await chooseSort(tester, sortButton, '手动排序');
    expect(shown(), manual);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();

    await closeDatabase(database);
    database = openDatabase('detail');
    await launch(tester, database, screen);
    expect(shown(), manual);
    await capture(tester, '05_detail_relaunched');
  });

  testWidgets('两台设备同步订阅合集的顺序，自建合集留在原位', (tester) async {
    usePhoneSize(tester);
    final cloud = _InMemoryCloud();

    Future<UserPreferencesSyncService> connect(
      ProviderContainer container,
    ) async {
      final preferences = await SharedPreferences.getInstance();
      final local = LocalUserPreferencesStore(preferences);
      final service = UserPreferencesSyncService(
        remote: cloud,
        local: local,
        preferences: preferences,
        apply: (document) async {
          await local.apply(document);
          await container
              .read(collectionListProvider.notifier)
              .reloadListPreferences();
        },
      );
      final changes = userPreferencesSyncEvents.changes.listen(
        (_) => service.onLocalPreferenceChanged(),
      );
      addTearDown(changes.cancel);
      addTearDown(service.dispose);
      await service.onSessionChanged('user-1');
      return service;
    }

    Future<db.AppDatabase> seed(String device) async {
      final database = openDatabase(device);
      for (final (index, name) in ['播客X', '播客Y', '播客Z'].indexed) {
        await insertCollection(
          database,
          '$device-$index',
          9 - index,
          name: name,
          podcastUrl: 'https://example.com/$index.xml',
        );
      }
      await insertCollection(database, '$device-local', 1, name: '$device自建');
      return database;
    }

    // 设备 A：把播客 X 拖到末尾，通过界面操作触发上传。
    final deviceA = await seed('A');
    var container = await launch(tester, deviceA, const LibraryScreen());
    final serviceA = await connect(container);
    await chooseSort(tester, librarySort, '手动排序');
    await drop(tester, await startDrag(tester, _handles.first, 500));
    expect(names(container), ['播客Y', '播客Z', 'A自建', '播客X']);
    // 等待防抖后的自动上传，不手动触发同步。
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    List<Object?> uploadedOrder() {
      final lists = cloud.document?.preferences['lists'];
      final order = lists is Map ? lists['collectionOrder'] : null;
      return order is List ? order : const [];
    }

    final preferencesA = await SharedPreferences.getInstance();
    List<String> syncedOrderA() => preferencesA
        .getStringList('collection_manual_order')!
        .where((key) => key.startsWith('sub:'))
        .toList();
    while (uploadedOrder().join() != syncedOrderA().join() &&
        DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(uploadedOrder(), syncedOrderA());
    expect(uploadedOrder(), hasLength(3));
    serviceA.dispose();

    // 设备 B：全新偏好与数据库，本地 ID 与设备 A 不同。
    SharedPreferences.setMockInitialValues({});
    final deviceB = await seed('B');
    container = await launch(tester, deviceB, const LibraryScreen());
    expect(names(container), ['播客X', '播客Y', '播客Z', 'B自建']);
    await connect(container);
    await tester.pumpAndSettle();
    expect(names(container), ['B自建', '播客Y', '播客Z', '播客X']);
    await capture(tester, '06_device_b_synced');
  });
}
