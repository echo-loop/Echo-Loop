import 'dart:async';

import 'package:dio/dio.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/audio_import/audio_import_models.dart';
import 'package:echo_loop/features/audio_import/audio_import_provider.dart';
import 'package:echo_loop/features/audio_import/audio_import_service.dart';
import 'package:echo_loop/features/audio_import/embedded_subtitle_extractor.dart';
import 'package:echo_loop/features/audio_import/embedded_subtitle_provider.dart';
import 'package:echo_loop/features/baidu_netdisk/data/baidu_netdisk_import_service.dart';
import 'package:echo_loop/features/baidu_netdisk/models/cloud_drive_models.dart';
import 'package:echo_loop/features/baidu_netdisk/providers/baidu_netdisk_import_tasks_provider.dart';
import 'package:echo_loop/features/baidu_netdisk/providers/baidu_netdisk_providers.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/providers/audio_library_provider.dart';
import 'package:echo_loop/providers/collection_provider.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:ffmpeg_kit_flutter_new_min/stream_information.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_io/io.dart';

import '../../helpers/mock_providers.dart';

const _srt = '1\n00:00:00,080 --> 00:00:01,674\nHello world\n';

class _FakeExtractor extends EmbeddedSubtitleExtractor {
  _FakeExtractor(this.onExtract);

  final Future<String?> Function() onExtract;
  int callCount = 0;

  @override
  Future<String?> extractSrt(String mediaPath) {
    callCount++;
    return onExtract();
  }
}

/// 链接导入与播客下载都直接成功，不触网。
class _FakeImportService extends AudioImportService {
  _FakeImportService(this.item);

  final AudioItem item;

  @override
  Future<AudioItem> importFromUrl({
    required String url,
    required AudioLibrary audioLibrary,
    required AudioLibraryState audioLibraryState,
    CollectionList? collectionList,
    CollectionState? collectionState,
    String? collectionId,
    CancelToken? cancelToken,
    AudioImportProgressCallback? onProgress,
  }) async => item;

  @override
  Future<DownloadedAudio> downloadEpisodeToSandbox({
    required String url,
    required String displayName,
    String? enclosureType,
    CancelToken? cancelToken,
    AudioImportProgressCallback? onProgress,
  }) async => const DownloadedAudio(
    relativePath: 'audios/imported/episode.m4a',
    durationSeconds: 10,
    created: true,
  );
}

class _FakeBaiduImportService implements BaiduNetdiskImportService {
  _FakeBaiduImportService(this.item);

  final AudioItem item;

  @override
  Future<Map<int, BaiduDownloadLink>> fetchDownloadLinks({
    required List<CloudDriveEntry> entries,
  }) async => const {};

  @override
  Future<AudioItem> importAudio({
    required CloudDriveEntry entry,
    CloudDriveEntry? subtitleEntry,
    required AudioLibrary audioLibrary,
    required AudioLibraryState Function() readAudioLibraryState,
    CollectionList? collectionList,
    CollectionState? Function()? readCollectionState,
    String? collectionId,
    required Map<int, BaiduDownloadLink> downloadLinks,
    CancelToken? cancelToken,
    BaiduNetdiskImportProgressCallback? onProgress,
  }) async => item;
}

StreamInformation _stream(
  int index,
  String type,
  String codec, {
  String language = 'und',
  int forced = 0,
}) => StreamInformation({
  'index': index,
  'codec_type': type,
  'codec_name': codec,
  'tags': {'language': language},
  'disposition': {'forced': forced},
});

void main() {
  group('selectEmbeddedSubtitleStream', () {
    test('选中 m4a 内嵌的 mov_text 字幕轨', () {
      expect(
        selectEmbeddedSubtitleStream([
          _stream(0, 'audio', 'aac'),
          _stream(1, 'subtitle', 'mov_text'),
        ]),
        1,
      );
    });

    test('多条字幕优先英语，并跳过强制字幕和图形字幕', () {
      expect(
        selectEmbeddedSubtitleStream([
          _stream(1, 'subtitle', 'hdmv_pgs_subtitle', language: 'eng'),
          _stream(2, 'subtitle', 'subrip', language: 'chi'),
          _stream(3, 'subtitle', 'subrip', language: 'eng', forced: 1),
          _stream(4, 'subtitle', 'subrip', language: 'eng'),
        ]),
        4,
      );
    });

    test('没有文本字幕轨时返回 null', () {
      expect(
        selectEmbeddedSubtitleStream([
          _stream(0, 'audio', 'aac'),
          _stream(1, 'subtitle', 'hdmv_pgs_subtitle'),
          _stream(2, 'data', 'bin_data'),
        ]),
        isNull,
      );
    });
  });

  group('embeddedSubtitleAttacherProvider', () {
    late Directory dataDir;
    late TestAudioItemDao dao;
    late AudioItem item;

    setUp(() async {
      dataDir = await Directory.systemTemp.createTemp('embedded-subtitle-');
      appDataDirectoryOverride = dataDir;
      dao = TestAudioItemDao();
      item = createTestAudioItem().copyWith(
        transcriptPath: null,
        transcriptSource: null,
      );
    });

    tearDown(() async {
      appDataDirectoryOverride = null;
      await dataDir.delete(recursive: true);
    });

    ProviderContainer makeContainer(_FakeExtractor extractor) {
      final container = ProviderContainer(
        overrides: dedupeOverrides([
          audioItemDaoProvider.overrideWithValue(dao),
          audioLibraryProvider.overrideWith(
            () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
          ),
          embeddedSubtitleExtractorProvider.overrideWithValue(extractor),
          audioImportServiceProvider.overrideWithValue(
            _FakeImportService(item),
          ),
          baiduNetdiskImportServiceProvider.overrideWithValue(
            _FakeBaiduImportService(item),
          ),
        ]),
      );
      addTearDown(container.dispose);
      return container;
    }

    test('没有字幕时入库内嵌字幕', () async {
      final container = makeContainer(_FakeExtractor(() async => _srt));

      final attached = await container.read(embeddedSubtitleAttacherProvider)(
        item,
      );

      expect(attached.transcriptSource, TranscriptSource.local);
      expect(dao.transcriptSrtStore[item.id], contains('Hello world'));
      final saved = container.read(audioLibraryProvider).audioItems.single;
      expect(saved.hasTranscript, isTrue);
      expect(saved.sentenceCount, 1);
    });

    test('已有字幕或来源另外提供字幕时不提取', () async {
      final extractor = _FakeExtractor(() async => _srt);
      final attach = makeContainer(extractor)
          .read(embeddedSubtitleAttacherProvider);

      await attach(item.copyWith(transcriptSource: TranscriptSource.local));
      await attach(
        item.copyWith(
          podcastTranscriptUrl: 'https://example.com/ep1.srt',
          podcastTranscriptFormat: 'srt',
        ),
      );

      expect(extractor.callCount, 0);
      expect(dao.transcriptSrtStore, isEmpty);
    });

    test('提取期间用户已添加字幕时不覆盖', () async {
      late final ProviderContainer container;
      container = makeContainer(
        _FakeExtractor(() async {
          await container
              .read(audioLibraryProvider.notifier)
              .updateAudioItem(
                item.copyWith(transcriptSource: TranscriptSource.ai),
              );
          return _srt;
        }),
      );

      final attached = await container.read(embeddedSubtitleAttacherProvider)(
        item,
      );

      expect(attached.transcriptSource, TranscriptSource.ai);
      expect(dao.transcriptSrtStore, isEmpty);
    });

    test('提取失败时素材保持已导入、无字幕', () async {
      final container = makeContainer(
        _FakeExtractor(() async => throw StateError('ffmpeg failed')),
      );

      final attached = await container.read(embeddedSubtitleAttacherProvider)(
        item,
      );

      expect(attached.hasTranscript, isFalse);
      expect(dao.transcriptSrtStore, isEmpty);
    });

    test('链接导入完成时已挂载内嵌字幕', () async {
      final container = makeContainer(_FakeExtractor(() async => _srt));

      final imported = await container
          .read(audioImportControllerProvider.notifier)
          .importFromUrl('https://example.com/a.m4a');

      expect(imported?.hasTranscript, isTrue);
      expect(
        container.read(audioImportControllerProvider),
        isA<AudioImportCompleted>(),
      );
      expect(dao.transcriptSrtStore[item.id], contains('Hello world'));
    });

    test('百度网盘导入完成时已挂载内嵌字幕', () async {
      final container = makeContainer(_FakeExtractor(() async => _srt));

      final imported = await container.read(baiduImportItemRunnerProvider)(
        entry: const CloudDriveEntry(
          fsId: 1,
          name: 'a.m4a',
          path: '/a.m4a',
          isDirectory: false,
          size: 1,
        ),
        downloadLinks: const {},
        cancelToken: CancelToken(),
        onProgress: (_, _, _) {},
      );

      expect(imported.hasTranscript, isTrue);
      expect(dao.transcriptSrtStore[item.id], contains('Hello world'));
    });

    test('播客下载完成时已挂载内嵌字幕，并清除下载状态', () async {
      item = item.copyWith(
        audioPath: null,
        podcastEnclosureUrl: 'https://example.com/a.m4a',
      );
      final container = makeContainer(_FakeExtractor(() async => _srt));

      final ok = await container
          .read(podcastDownloadControllerProvider.notifier)
          .downloadPodcastEpisode(item);

      expect(ok, isTrue);
      expect(container.read(podcastDownloadControllerProvider), isEmpty);
      final saved = container.read(audioLibraryProvider).audioItems.single;
      expect(saved.audioPath, 'audios/imported/episode.m4a');
      expect(saved.hasTranscript, isTrue);
    });

    test('播客提取字幕期间取消并重新下载，旧任务结束不清除新任务的状态', () async {
      item = item.copyWith(
        audioPath: null,
        podcastEnclosureUrl: 'https://example.com/a.m4a',
      );
      final started = [Completer<void>(), Completer<void>()];
      final results = [Completer<String?>(), Completer<String?>()];
      var call = 0;
      final container = makeContainer(
        _FakeExtractor(() {
          final index = call++;
          started[index].complete();
          return results[index].future;
        }),
      );
      final notifier = container.read(
        podcastDownloadControllerProvider.notifier,
      );

      final first = notifier.downloadPodcastEpisode(item);
      await started[0].future;
      notifier.cancel(item.id);
      final second = notifier.downloadPodcastEpisode(item);
      await started[1].future;
      results[0].complete(null);
      await first;

      expect(
        container.read(podcastDownloadControllerProvider)[item.id],
        isA<AudioImportDownloading>(),
      );
      results[1].complete(null);
      await second;
      expect(container.read(podcastDownloadControllerProvider), isEmpty);
    });
  });
}
