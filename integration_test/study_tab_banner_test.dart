import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:echo_loop/features/remote_config/remote_config.dart';
import 'package:echo_loop/features/remote_config/remote_config_service.dart';
import 'package:echo_loop/features/remote_config/remote_config_store.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/services/runtime_endpoint_router.dart';
import 'package:echo_loop/providers/learning_progress_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import "package:showcaseview/showcaseview.dart";

import "package:url_launcher_platform_interface/link.dart";

import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../test/helpers/study_screen_fixture.dart';

class _RecordingLauncher extends UrlLauncherPlatform {
  final urls = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    urls.add(url);
    return true;
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const backend = String.fromEnvironment('STUDY_TAB_BANNER_TEST_BACKEND');

  testWidgets('真实配置进入学习页，关闭记录持久化并可被强制显示覆盖', (tester) async {
    final showcase = ShowcaseView.register();
    addTearDown(showcase.unregister);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final dio = Dio(BaseOptions(baseUrl: backend))
      ..httpClientAdapter = IOHttpClientAdapter(
        createHttpClient: () => HttpClient()..findProxy = (_) => 'DIRECT',
      );
    addTearDown(() => dio.close(force: true));
    final service = RemoteConfigService(
      dio: dio,
      store: RemoteConfigStore(prefs),
    );
    final config = await service.fetchRemote();
    final banner = config.studyTabBanners.first;
    expect(banner.id, 'join-community-v1');
    expect(banner.zhCn.path, '/zh-CN/social');
    expect(banner.zhTw.title, '加入社群');
    expect(banner.en.path, '/en/social');
    expect(banner.forceShow, isFalse);

    final recommended = AudioItem(
      id: 'banner-integration-audio',
      name: 'Integration Audio',
      audioPath: 'audios/integration.mp3',
      addedDate: DateTime(2026, 12, 9),
    );
    Future<void> showStudy(RemoteConfig config) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        createStudyScreenTestWidget(
          prefs: prefs,
          audioItems: [recommended],
          progressState: const LearningProgressState(isLoading: false),
          recommendedMaterial: recommended,
          recentCompletions: const [],
          remoteConfig: config,
        ),
      );
      await tester.pumpAndSettle();
    }

    final close = find.byKey(const ValueKey('closeStudyTabBanner'));
    final title = find.text(banner.en.title);
    await showStudy(config);
    expect(title, findsOneWidget);
    final previousLauncher = UrlLauncherPlatform.instance;
    final launcher = _RecordingLauncher();
    UrlLauncherPlatform.instance = launcher;
    final wasChina = runtimeEndpointRouter.isChinaUser;
    addTearDown(() {
      UrlLauncherPlatform.instance = previousLauncher;
      runtimeEndpointRouter.updateFromUserRegion(isChinaUser: wasChina);
    });
    for (final isChina in [false, true]) {
      runtimeEndpointRouter.updateFromUserRegion(isChinaUser: isChina);
      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(
        launcher.urls.last,
        runtimeEndpointRouter.apiUri('/en/social').toString(),
      );
    }
    expect(
      launcher.urls.map((url) => Uri.parse(url).host).toSet(),
      hasLength(2),
    );
    const nextTitle = 'Next banner';
    final next = {
      ...banner.toJson(),
      'id': 'integration-next-banner',
      'translations': {
        'zh-CN': banner.zhCn.toJson(),
        'zh-TW': banner.zhTw.toJson(),
        'en': {...banner.en.toJson(), 'title': nextTitle},
      },
    };
    await showStudy(
      RemoteConfig.fromJson({
        ...config.toJson(),
        'studyTabBanners': [banner.toJson(), next],
      }),
    );
    expect(title, findsOneWidget);
    expect(find.text(nextTitle), findsNothing);
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(title, findsNothing);

    expect(find.text(nextTitle), findsOneWidget);
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(close, findsNothing);

    final cached = service.loadInitialFromCache();
    await showStudy(cached);
    expect(title, findsNothing);
    await showStudy(
      RemoteConfig.fromJson({
        ...cached.toJson(),
        'studyTabBanners': [
          {...banner.toJson(), 'forceShow': true},
        ],
      }),
    );
    expect(title, findsOneWidget);
    expect(close, findsNothing);

    await showStudy(
      RemoteConfig.fromJson({...cached.toJson(), 'studyTabBanners': []}),
    );
    expect(title, findsNothing);
    await showStudy(cached);
    expect(title, findsNothing);
  }, skip: backend.isEmpty);
}
