import 'dart:io';

import 'package:echo_loop/widgets/common/svg_action_icon.dart';

import 'package:echo_loop/features/media_readiness/media_readiness_provider.dart';
import 'package:echo_loop/features/media_readiness/media_readiness.dart';

import 'package:echo_loop/features/cloud_drive/cloud_failure.dart';

import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:path/path.dart' as p;

import 'package:shared_preferences/shared_preferences.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;

import 'package:echo_loop/widgets/manage_subtitles_sheet.dart';
import 'package:echo_loop/widgets/audio_list_tile.dart';

import 'package:echo_loop/providers/audio_library_provider.dart';
import 'package:echo_loop/features/audio_import/audio_import_provider.dart';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart' as db;
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/cloud_drive/cloud_source.dart';
import 'package:echo_loop/features/cloud_drive/cloud_subscriptions.dart';
import 'package:echo_loop/features/audio_import/audio_import_service.dart';
import 'package:echo_loop/providers/collection_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/mock_providers.dart' show usageOverride;

import 'package:flutter/material.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/widgets/import_audio_sheet.dart';
import 'package:echo_loop/features/baidu_netdisk/data/baidu_credential_repository.dart';
import 'package:echo_loop/features/baidu_netdisk/data/baidu_netdisk_api.dart';
import 'package:echo_loop/features/baidu_netdisk/models/baidu_account_profile.dart';
import 'package:echo_loop/features/baidu_netdisk/models/cloud_drive_models.dart';
import 'package:echo_loop/features/baidu_netdisk/providers/baidu_netdisk_providers.dart';

import 'package:echo_loop/widgets/cloud_account_button.dart';
import 'package:echo_loop/features/baidu_netdisk/models/baidu_oauth_session.dart';
import 'package:echo_loop/features/baidu_netdisk/models/baidu_oauth_session_status.dart';
import 'package:echo_loop/features/baidu_netdisk/models/baidu_credential_bundle.dart';
import 'package:echo_loop/features/baidu_netdisk/services/baidu_oauth_launcher.dart';

class _Launcher implements BaiduOAuthLauncher {
  @override
  Future<void> open(Uri authorizationUri) async {}
}

class _Credentials extends Fake implements BaiduCredentialRepository {
  String? token = 'test';
  @override
  Future<void> disconnect() async {
    token = null;
  }

  @override
  Future<BaiduOAuthSession> createSession(
    BaiduNetdiskPlatform platform, {
    bool forceLogin = false,
  }) async {
    expect(forceLogin, isTrue);
    return BaiduOAuthSession(
      sessionId: 'test',
      pollToken: 'test',
      authorizationUri: Uri.parse('https://example.invalid'),
      expiresAt: DateTime.now().add(const Duration(minutes: 5)),
      pollInterval: Duration.zero,
    );
  }

  @override
  Future<BaiduOAuthSessionStatus> fetchStatus(
    BaiduOAuthSession session,
  ) async => BaiduOAuthSessionStatus(
    phase: BaiduOAuthSessionPhase.completed,
    credential: BaiduCredentialBundle(
      accessToken: 'restored',
      refreshToken: 'test',
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
      scope: 'test',
    ),
  );
  @override
  Future<void> persistCompletedSession({
    required BaiduOAuthSession session,
    required BaiduCredentialBundle credential,
  }) async {
    token = credential.accessToken;
  }

  @override
  Future<void> consumeForceLoginOnce() async {}
  @override
  Future<String?> getValidAccessToken() async => token;
}

class _Drive extends Fake implements BaiduNetdiskApi {
  bool offline = false;
  int account = 1;
  int count = 1;
  final subtitles = <String>['other.lrc', '1.ass'];
  bool failSubtitle = false;
  final requests = <String>[];
  int reads = 0;
  int active = 0;
  int peak = 0;
  @override
  Future<BaiduAccountProfile> fetchAccountProfile({
    required String accessToken,
  }) async {
    if (offline) throw const SocketException('offline');
    return BaiduAccountProfile(
      uk: account,
      baiduName: 'User $account',
      vipType: 2,
    );
  }

  @override
  Future<CloudDriveListPage> listDirectory({
    required String accessToken,
    String dir = '/',
    int start = 0,
    int limit = 1000,
  }) async {
    if (start == 0) reads++;
    final entries = dir == '/'
        ? [
            const CloudDriveEntry(
              fsId: 19,
              name: 'preview.mp3',
              path: '/preview.mp3',
              isDirectory: false,
              size: 5,
            ),
            const CloudDriveEntry(
              fsId: 20,
              name: 'English',
              path: '/English',
              isDirectory: true,
              size: 0,
            ),
          ]
        : [
            for (var i = 1; i <= count; i++)
              CloudDriveEntry(
                fsId: i,
                name: '$i.mp4',
                path: '/English/$i.mp4',
                isDirectory: false,
                size: 5,
              ),
            for (final (index, name) in subtitles.indexed)
              CloudDriveEntry(
                fsId: 100 + index,
                name: name,
                path: '/English/$name',
                isDirectory: false,
                size: 60,
              ),
            const CloudDriveEntry(
              fsId: 50,
              name: 'a.txt',
              path: '/English/a.txt',
              isDirectory: false,
              size: 3,
            ),
          ];
    return CloudDriveListPage(
      entries: entries.skip(start).take(1).toList(),
      nextStart: start + 1,
    );
  }

  @override
  Future<Map<int, BaiduDownloadLink>> fetchDownloadLinks({
    required String accessToken,
    required List<int> fsIds,
  }) async => {
    for (final id in fsIds)
      id: BaiduDownloadLink(fsId: id, dlink: 'https://example.invalid/$id'),
  };
  @override
  Future<void> downloadToFile({
    required String accessToken,
    required String dlink,
    required String savePath,
    required String displayName,
    String? resourceKey,
    CancelToken? cancelToken,
    void Function(int, int?)? onProgress,
  }) async {
    // 模拟接口也必须遵循原生后台下载器的路径限制。
    if (!p.isWithin((await getAppDataDirectory()).path, savePath)) {
      throw ArgumentError('目标路径不在应用数据目录内');
    }
    requests.add(dlink);
    if (failSubtitle && displayName.endsWith('.srt')) {
      throw const SocketException('模拟字幕下载中断');
    }
    active++;
    if (active > peak) peak = active;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await File(savePath).writeAsString(
      displayName.endsWith('.srt')
          ? '1\n00:00:00,000 --> 00:00:02,000\nHello world.\n'
          : displayName.endsWith('.lrc')
          ? '[00:00.00]Cloud lyrics\n[00:02.00]Second line\n'
          : displayName,
    );
    active--;
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('网盘订阅持久化、刷新合并与多文件并发下载', (tester) async {
    final database = db.AppDatabase(
      NativeDatabase.memory(setup: db.configureAppDatabaseConnection),
    );
    final drive = _Drive();
    final credentials = _Credentials();
    final dir = await Directory.systemTemp.createTemp('cloud-test');

    appDataDirectoryOverride = dir;
    addTearDown(() => appDataDirectoryOverride = null);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        usageOverride(),
        sharedPreferencesProvider.overrideWithValue(preferences),
        audioImportServiceProvider.overrideWith(
          (ref) => AudioImportService(
            cloudSources: ref.watch(cloudSourcesProvider),
            resolveDataDir: () async => dir,
            readDurationSeconds: (_) async => 5,
          ),
        ),
        baiduNetdiskApiProvider.overrideWithValue(drive),
        baiduOAuthLauncherProvider.overrideWithValue(_Launcher()),
        baiduCredentialRepositoryProvider.overrideWithValue(credentials),
      ],
    );

    addTearDown(() async {
      container.dispose();
      await database.close();
      await dir.delete(recursive: true);
    });
    final repo = container.read(cloudSubscriptionsProvider);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => chooseCloudFolder(context),
                child: const Text('Choose'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    expect(find.text('preview.mp3'), findsOneWidget);
    const waveform = 'assets/icon/waveform-6.svg';
    expect(
      find.byWidgetPredicate(
        (widget) => widget is SvgActionIcon && widget.assetName == waveform,
      ),
      findsOneWidget,
    );
    // 同时检查实际打包内容，避免只验证组件路径而漏掉资源声明。
    final bundle = DefaultAssetBundle.of(
      tester.element(find.text('preview.mp3')),
    );
    expect((await bundle.load(waveform)).lengthInBytes, greaterThan(0));
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('1.mp4'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is SvgActionIcon &&
            widget.assetName == 'assets/icon/video-2.svg',
      ),
      findsOneWidget,
    );
    expect(find.text('Baidu Netdisk'), findsNothing);
    expect(find.text('1.ass'), findsNothing);
    expect(find.text('other.lrc'), findsNothing);
    expect(find.text('a.txt'), findsNothing);
    expect(find.textContaining('New media is checked hourly'), findsNothing);
    await tester.tap(find.text('Subscribe to this folder'));
    for (
      var i = 0;
      i < 100 &&
          container
                  .read(collectionListProvider)
                  .rawCollections
                  .firstOrNull
                  ?.podcastLastRefreshedAt ==
              null;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    final id = container.read(collectionListProvider).rawCollections.single.id;
    final before = drive.reads;
    await container.read(collectionListProvider.notifier).loadCollections();
    final collection = container
        .read(collectionListProvider)
        .rawCollections
        .single;
    expect(collection.name, 'English');
    expect(collection.isCloudDrive, isTrue);
    expect(collection.podcastFeedUrl, isNull);
    expect(collection.cloudFolder, (
      provider: 'baidu',
      accountId: '1',
      path: '/English',
    ));
    drive.offline = true;
    var restored = false;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            appBar: AppBar(
              actions: [
                CloudAccountButton(
                  folder: collection.cloudFolder!,
                  onConnected: () async {
                    restored = true;
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tapAccount() async {
      await tester.tap(find.byKey(const ValueKey('cloud-account')));
      await tester.pumpAndSettle();
    }

    expect(find.byKey(const ValueKey('cloud-disconnected')), findsOneWidget);
    await tapAccount();
    expect(find.textContaining('Check your network'), findsOneWidget);
    drive.offline = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cloud-connected')), findsOneWidget);
    await tapAccount();
    expect(find.text('User 1'), findsOneWidget);
    expect(find.text('svip'), findsOneWidget);
    expect(find.text('ID 1'), findsNothing);
    expect(
      tester.getSize(find.byKey(const ValueKey('baidu-dialog-avatar'))),
      const Size.square(72),
    );
    await tester.tap(find.text('Disconnect Baidu Netdisk'));
    await tester.pumpAndSettle();
    expect(credentials.token, isNull);
    expect(find.byKey(const ValueKey('cloud-disconnected')), findsOneWidget);
    await tapAccount();
    expect(find.text('User 1'), findsOneWidget);
    drive.account = 2;
    await tester.tap(
      find.widgetWithText(FilledButton, 'Connect Baidu Netdisk'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Wrong account'), findsOneWidget);
    expect(credentials.token, isNull);
    expect(restored, isFalse);
    drive.account = 1;
    await tester.tap(
      find.widgetWithText(FilledButton, 'Connect Baidu Netdisk'),
    );
    await tester.pumpAndSettle();
    expect(restored, isTrue);
    expect(credentials.token, 'restored');
    expect(find.byKey(const ValueKey('cloud-connected')), findsOneWidget);
    await repo.refreshDue();
    expect(drive.reads, before);
    expect(
      container.read(audioLibraryProvider).audioItems.single.hasCloudSubtitle,
      isFalse,
    );
    drive.subtitles.addAll(['1.vtt', '1.SRT']);
    drive.count = 2;
    await Future.wait([repo.refresh(id), repo.refresh(id)]);
    expect(drive.reads, before + 1);
    credentials.token = null;
    await expectLater(repo.refresh(id), throwsA(CloudFailure.authorization));
    credentials.token = 'test';
    drive.account = 2;
    await expectLater(repo.refresh(id), throwsA(CloudFailure.accountChanged));
    drive.account = 1;
    final rows = await database.audioItemDao.getAllActive();
    expect(rows.length, 2);
    expect(rows.every((row) => row.audioPath == null), isTrue);
    expect(container.read(collectionListProvider).getAudioIds(id).length, 2);

    final controller = container.read(
      podcastDownloadControllerProvider.notifier,
    );
    final items = container.read(audioLibraryProvider).audioItems;
    final first = items.singleWhere((item) => item.name == '1.mp4');
    expect(first.podcastTranscriptFormat, 'srt');
    expect(
      items.singleWhere((item) => item.name == '2.mp4').hasCloudSubtitle,
      isFalse,
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: Column(
              children: [
                for (final item in items) AudioListTile(audioItem: item),
              ],
            ),
          ),
        ),
      ),
    );
    expect(
      find.byKey(const Key('audio_list_tile_transcript_badge')),
      findsOneWidget,
    );
    expect(drive.requests, isEmpty);
    credentials.token = null;
    expect(await controller.downloadPodcastEpisode(first), isFalse);
    expect(
      container.read(mediaReadinessProvider(first.id)),
      isA<MediaFailed>().having(
        (state) => state.error,
        '授权状态',
        CloudFailure.authorization,
      ),
    );
    expect(drive.requests, isEmpty);
    credentials.token = 'test';
    final downloads = await Future.wait(
      items.map(controller.downloadPodcastEpisode),
    );
    expect(downloads, [true, true]);
    expect(drive.peak, 2);
    Future<void> openSheet(String itemId) async {
      final item = container
          .read(audioLibraryProvider.notifier)
          .getItemById(itemId)!;
      final context = tester.element(find.byType(AudioListTile).first);
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => ManageSubtitlesSheet(audioItem: item),
      );
      await tester.pumpAndSettle();
      expect(find.text('Import from cloud drive'), findsOneWidget);
    }

    Future<void> download() async {
      await tester.tap(find.text('Download Subtitles'));
      await tester.pumpAndSettle();
    }

    await openSheet(first.id);
    expect(drive.requests, hasLength(2));
    drive.failSubtitle = true;
    await download();
    expect(find.textContaining('Failed to download subtitles'), findsOneWidget);
    expect(await database.audioItemDao.getTranscriptSrt(first.id), isNull);
    expect(
      container
          .read(audioLibraryProvider.notifier)
          .getItemById(first.id)!
          .isAudioReady,
      isTrue,
    );
    drive.failSubtitle = false;
    await download();
    expect(
      await database.audioItemDao.getTranscriptSrt(first.id),
      contains('Hello world.'),
    );
    expect(find.byType(ManageSubtitlesSheet), findsNothing);
    expect(drive.requests.where((url) => url.endsWith('/103')), hasLength(2));
    drive.subtitles.add('2.LRC');
    await repo.refresh(id);
    final second = items.singleWhere((item) => item.name == '2.mp4');
    await openSheet(second.id);
    await download();
    expect(
      await database.audioItemDao.getTranscriptSrt(second.id),
      contains('Cloud lyrics'),
    );
    expect(
      dir.listSync().where(
        (entry) => p.basename(entry.path).startsWith('cloud-subtitle-'),
      ),
      isEmpty,
    );
    drive.subtitles.clear();
    await repo.refresh(id);
    final cached = container
        .read(audioLibraryProvider.notifier)
        .getItemById(first.id)!;
    expect(cached.hasCloudSubtitle, isFalse);
    expect(cached.hasTranscript, isTrue);
    final saved = await database.audioItemDao.getAllActive();
    expect(saved.length, 2);
    for (final row in saved) {
      expect(row.audioPath, startsWith('videos/'));
      expect(File('${dir.path}/${row.audioPath}').existsSync(), isTrue);
    }
  });
}
