import 'package:echo_loop/features/audio_import/audio_import_models.dart';
import 'package:echo_loop/features/cloud_drive/cloud_failure.dart';
import 'package:echo_loop/features/cloud_drive/cloud_source.dart';
import 'package:echo_loop/features/media_readiness/media_provisioner.dart';
import 'package:echo_loop/features/media_readiness/media_readiness.dart';
import 'package:echo_loop/features/media_readiness/media_readiness_provider.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/providers/audio_library_provider.dart';
import 'package:echo_loop/widgets/media_readiness_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/mock_providers.dart';
import '../helpers/test_app.dart';

class _Ensurer extends Fake implements MediaEnsurer {
  final requested = <String>[];

  @override
  Future<void> ensure(String audioItemId) async => requested.add(audioItemId);
}

class _UnauthorizedDrive extends Fake implements CloudSource {
  @override
  Future<void> authorize(String accountId) async =>
      throw CloudFailure.authorization;
}

void main() {
  late _Ensurer ensurer;

  setUp(() => ensurer = _Ensurer());

  Future<void> tapPlay(
    WidgetTester tester,
    MediaReadiness readiness, {
    String enclosureUrl = 'https://example.org/1.mp3',
  }) async {
    final item = AudioItem(
      id: 'item',
      name: '第一课',
      addedDate: DateTime(2026),
      podcastEpisodeGuid: enclosureUrl,
      podcastEnclosureUrl: enclosureUrl,
    );
    await tester.pumpWidget(
      createTestApp(
        Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () => showMediaReadinessToast(context, ref, item.id),
            child: const Text('play'),
          ),
        ),
        locale: const Locale('zh'),
        overrides: [
          mediaReadinessProvider(item.id).overrideWithValue(readiness),
          mediaEnsurerProvider.overrideWithValue(ensurer),
          cloudSourcesProvider.overrideWithValue({
            'baidu': _UnauthorizedDrive(),
          }),
          audioLibraryProvider.overrideWith(
            () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
          ),
        ],
      ),
    );
    await tester.tap(find.text('play'));
    await tester.pumpAndSettle();
  }

  Future<void> dismissToasts(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  final cases = <(MediaReadiness, String)>[
    (const MediaDownloading(progress: 0.456), '正在下载 46%'),
    (const MediaDownloading(), '正在下载'),
    (const MediaQueued(), '排队中...'),
    (const MediaUnavailable(), '该文件已从共享合集中移除'),
    (const MediaFileMissing(), '音频文件不可用，无法播放。'),
    // 文件存在但解码失败。
    (const MediaReady(), '音频文件不可用，无法播放。'),
  ];
  for (final (readiness, message) in cases) {
    testWidgets('${readiness.runtimeType} 提示「$message」，不发起下载', (tester) async {
      await tapPlay(tester, readiness);
      expect(find.text(message), findsOneWidget);
      await tester.tap(find.text(message));
      await dismissToasts(tester);
      expect(ensurer.requested, isEmpty);
    });
  }

  testWidgets('未下载时点击提示才开始下载，并提示已开始', (tester) async {
    await tapPlay(tester, const MediaNotDownloaded());
    expect(ensurer.requested, isEmpty);

    await tester.tap(find.text('素材未下载，点击此处下载'));
    await tester.pumpAndSettle();
    expect(ensurer.requested, ['item']);
    expect(find.text('正在下载'), findsOneWidget);
    await dismissToasts(tester);
  });

  testWidgets('下载失败时提示原因，点击重试', (tester) async {
    await tapPlay(
      tester,
      const MediaFailed(
        AudioImportException(AudioImportFailureCode.network, 'offline'),
      ),
    );
    await tester.tap(find.text('网络异常，请检查网络后重试。\n素材下载失败，点击此处重试'));
    await tester.pump();
    expect(ensurer.requested, ['item']);
    await dismissToasts(tester);
  });

  testWidgets('网盘未授权时点击提示走统一授权引导，取消后不下载', (tester) async {
    await tapPlay(
      tester,
      const MediaNotDownloaded(),
      enclosureUrl: 'cloud://baidu/1/2.mp3',
    );
    await tester.tap(find.text('素材未下载，点击此处下载'));
    await dismissToasts(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await dismissToasts(tester);
    expect(ensurer.requested, isEmpty);
    expect(find.text('正在下载'), findsNothing);
  });
}
