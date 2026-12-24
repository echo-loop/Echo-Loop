import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart' as db;
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/community_collections/data/community_collection_api.dart';
import 'package:echo_loop/features/community_collections/data/community_file_lifecycle.dart';
import 'package:echo_loop/features/community_collections/download/community_download_notifier.dart';
import 'package:echo_loop/features/community_collections/download/download_progress.dart';
import 'package:echo_loop/features/community_collections/models/community_collection_models.dart';
import 'package:echo_loop/features/user_region/user_region_providers.dart';
import 'package:echo_loop/providers/audio_library_provider.dart';
import 'package:echo_loop/providers/collection_provider.dart';
import 'package:echo_loop/providers/download_provider.dart';
import 'package:echo_loop/providers/transcript_change_sync_provider.dart';
import 'package:echo_loop/models/sentence.dart';
import 'package:echo_loop/services/background_file_download_service.dart';
import 'package:echo_loop/services/resource_download_registry.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/mock_providers.dart';

import 'package:echo_loop/database/app_database.dart'
    show configureAppDatabaseConnection;

class _MissingFileApi extends CommunityCollectionApi {
  _MissingFileApi() : super.withDio(Dio());

  @override
  Future<CommunityCollectionFileDetail> getFileDetail(
    String collectionId,
    String fileId, {
    CancelToken? cancelToken,
  }) async {
    throw CommunityFileNotFound(fileId);
  }
}

class _AvailableFileApi extends CommunityCollectionApi {
  _AvailableFileApi({this.gate, this.title = 'Episode'}) : super.withDio(Dio());
  final Future<void>? gate;
  final String title;

  @override
  Future<CommunityCollectionFileDetail> getFileDetail(
    String collectionId,
    String fileId, {
    CancelToken? cancelToken,
  }) async {
    await gate;
    return CommunityCollectionFileDetail(
      file: CommunityCollectionFile(
        id: 'file-1',
        title: title,
        description: null,
        mediaType: CommunityMediaType.audio,
        durationSec: 12,
        fileSizeBytes: 999,
        difficulty: null,
        publishedAt: null,
        sortOrder: 0,
        mediaUrl: 'https://example.invalid/episode.mp3',
        mediaUrlChina: 'https://cn.example/episode.mp3',
      ),
      subtitle: CommunitySubtitle(
        sentences: [
          CommunitySubtitleSentence(
            text: 'Hello world',
            startTime: Duration.zero,
            endTime: Duration(seconds: 2),
          ),
        ],
        words: [],
      ),
    );
  }
}

/// 学习进度同步失败，验证换字幕与同步在同一事务中回滚。
class _FailingTranscriptSync extends TranscriptChangeSync {
  _FailingTranscriptSync(super.ref);

  @override
  Future<void> apply(
    String audioItemId, {
    required List<Sentence> oldSentences,
    required List<Sentence> newSentences,
  }) async {
    throw StateError('sync failed');
  }
}

/// 首次获取详情时模拟 TLS 握手被断开，之后恢复正常，对应弱网下的瞬时失败。
class _FlakyFileApi extends _AvailableFileApi {
  int _detailRequests = 0;

  @override
  Future<CommunityCollectionFileDetail> getFileDetail(
    String collectionId,
    String fileId, {
    CancelToken? cancelToken,
  }) async {
    _detailRequests++;
    if (_detailRequests == 1) {
      throw DioException(
        requestOptions: RequestOptions(path: '/files/$fileId'),
        type: DioExceptionType.unknown,
        error: const HandshakeException(
          'Connection terminated during handshake',
        ),
      );
    }
    return super.getFileDetail(collectionId, fileId, cancelToken: cancelToken);
  }
}

class _FakeBackgroundDownloadRunner implements BackgroundDownloadRunner {
  String? enqueuedDisplayName;
  Uri? enqueuedUri;

  @override
  Future<BackgroundDownloadResult> enqueue({
    required Uri uri,
    required String savePath,
    String? displayName,
    required Map<String, String> headers,
    required BackgroundFileDownloadProgress? onProgress,
    required CancelToken? cancelToken,
  }) async {
    enqueuedDisplayName = displayName;
    enqueuedUri = uri;
    await File(savePath).parent.create(recursive: true);
    await File(savePath).writeAsBytes(const <int>[1, 2, 3]);
    onProgress?.call(3, null);
    return const BackgroundDownloadResult(
      status: BackgroundDownloadStatus.complete,
    );
  }
}

/// 等待某条目的下载结束（状态不再是 [DownloadInProgress]），返回最终状态；成功后条目无状态，返回 null。
Future<DownloadProgress?> waitUntilSettled(
  ProviderContainer container,
  String audioItemId,
) {
  final settled = Completer<DownloadProgress?>();
  final subscription = container.listen(communityDownloadProvider, (_, next) {
    final progress = next[audioItemId];
    if (progress is! DownloadInProgress && !settled.isCompleted) {
      settled.complete(progress);
    }
  });
  return settled.future.whenComplete(subscription.close);
}

/// 记录每次提交并保持挂起，由测试决定何时完成，用于验证并发。
class _HoldingBackgroundDownloadRunner implements BackgroundDownloadRunner {
  final List<String> savePaths = [];
  final List<Completer<BackgroundDownloadResult>> pending = [];

  @override
  Future<BackgroundDownloadResult> enqueue({
    required Uri uri,
    required String savePath,
    String? displayName,
    required Map<String, String> headers,
    required BackgroundFileDownloadProgress? onProgress,
    required CancelToken? cancelToken,
  }) {
    savePaths.add(savePath);
    final completer = Completer<BackgroundDownloadResult>();
    pending.add(completer);
    return completer.future;
  }

  /// 写入目标文件后以完成结束，与真实下载的成功顺序一致。
  Future<void> complete(int index) async {
    await File(savePaths[index]).parent.create(recursive: true);
    await File(savePaths[index]).writeAsBytes(const <int>[1, 2, 3]);
    pending[index].complete(
      const BackgroundDownloadResult(status: BackgroundDownloadStatus.complete),
    );
  }
}

Future<void> _until(bool Function() condition) async {
  for (var i = 0; i < 500 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  test('下载完成后立即用新字幕补全收藏词汇的来源句', () async {
    final database = db.AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    final directory = await Directory.systemTemp.createTemp(
      'favorite-text-download-',
    );
    appDataDirectoryOverride = directory;
    final now = DateTime.utc(2026);
    await database.collectionDao.upsert(
      db.CollectionsCompanion.insert(
        id: 'collection',
        name: '合集',
        source: const Value('community'),
        remoteId: const Value('remote-1'),
        createdDate: now,
        updatedAt: now,
      ),
    );
    await database.audioItemDao.upsert(
      db.AudioItemsCompanion.insert(
        id: 'audio-1',
        name: '音频',
        remoteAudioId: const Value('file-1'),
        addedDate: now,
        updatedAt: now,
      ),
    );
    await database.collectionDao.addAudio('collection', 'audio-1');
    await database.savedWordDao.saveWord(
      word: 'world',
      audioItemId: 'audio-1',
      sentenceStartMs: 0,
      sentenceEndMs: 2000,
    );
    await database.savedSenseGroupDao.saveSenseGroup(
      phraseText: 'hello world',
      displayText: 'Hello world',
      audioItemId: 'audio-1',
      sentenceStartMs: 0,
      sentenceEndMs: 2000,
    );
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        communityCollectionApiProvider.overrideWithValue(_AvailableFileApi()),
        isChinaUserProvider.overrideWithValue(false),
        backgroundFileDownloadServiceProvider.overrideWithValue(
          BackgroundFileDownloadService(
            runner: _FakeBackgroundDownloadRunner(),
            registry: ResourceDownloadRegistry(),
          ),
        ),
        audioLibraryProvider.overrideWith(() => TestAudioLibrary()),
        collectionListProvider.overrideWith(() => TestCollectionList()),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await database.close();
      appDataDirectoryOverride = null;
      await directory.delete(recursive: true);
    });

    await container
        .read(communityDownloadProvider.notifier)
        .start(audioItemId: 'audio-1', displayName: '音频');
    expect(await waitUntilSettled(container, 'audio-1'), isNull);

    final word = await database.savedWordDao.getByWord('world');
    final phrase = await database.savedSenseGroupDao.getByPhraseText(
      'hello world',
    );
    expect(word?.sentenceText, 'Hello world');
    expect(phrase?.sentenceText, 'Hello world');
  });

  test('同一远端合集换账号重新订阅后，旧下载响应不能写入新订阅', () async {
    final database = db.AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    final gate = Completer<void>();
    final runner = _FakeBackgroundDownloadRunner();
    final now = DateTime.utc(2026);
    await database.collectionDao.upsert(
      db.CollectionsCompanion.insert(
        id: 'old',
        name: '旧账号',
        source: const Value('community'),
        remoteId: const Value('remote-1'),
        syncOwnerUserId: const Value('user-a'),
        createdDate: now,
        updatedAt: now,
      ),
    );
    await database.audioItemDao.upsert(
      db.AudioItemsCompanion.insert(
        id: 'audio-1',
        name: '原名称',
        remoteAudioId: const Value('file-1'),
        addedDate: now,
        updatedAt: now,
      ),
    );
    await database.collectionDao.addAudio('old', 'audio-1');
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        communityCollectionApiProvider.overrideWithValue(
          _AvailableFileApi(gate: gate.future),
        ),
        backgroundFileDownloadServiceProvider.overrideWithValue(
          BackgroundFileDownloadService(runner: runner),
        ),
        audioLibraryProvider.overrideWith(() => TestAudioLibrary()),
        collectionListProvider.overrideWith(() => TestCollectionList()),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await database.close();
    });
    final notifier = container.read(communityDownloadProvider.notifier);
    expect(
      await notifier.start(audioItemId: 'audio-1', displayName: '旧下载'),
      StartResult.started,
    );
    final settled = waitUntilSettled(container, 'audio-1');
    await database.delete(database.collectionAudioItems).go();
    await database.collectionDao.hardDelete('old');
    await database.collectionDao.upsert(
      db.CollectionsCompanion.insert(
        id: 'new',
        name: '新账号',
        source: const Value('community'),
        remoteId: const Value('remote-1'),
        syncOwnerUserId: const Value('user-b'),
        createdDate: now,
        updatedAt: now,
      ),
    );
    await database.collectionDao.addAudio('new', 'audio-1');
    gate.complete();
    expect(await settled, isA<DownloadFailed>());
    expect(runner.enqueuedUri, isNull);
    expect((await database.audioItemDao.getById('audio-1'))!.name, '原名称');
    expect((await database.audioItemDao.getById('audio-1'))!.audioPath, isNull);
  });

  test('下载过程中原订阅消失后不写回媒体路径且退出进行中状态', () async {
    final database = db.AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    final directory = await Directory.systemTemp.createTemp(
      'stale-community-download-',
    );
    appDataDirectoryOverride = directory;
    final runner = _HoldingBackgroundDownloadRunner();
    final now = DateTime.utc(2026);
    await database.collectionDao.upsert(
      db.CollectionsCompanion.insert(
        id: 'old',
        name: '旧订阅',
        source: const Value('community'),
        remoteId: const Value('remote-1'),
        createdDate: now,
        updatedAt: now,
      ),
    );
    await database.audioItemDao.upsert(
      db.AudioItemsCompanion.insert(
        id: 'audio-1',
        name: '音频',
        remoteAudioId: const Value('file-1'),
        addedDate: now,
        updatedAt: now,
      ),
    );
    await database.collectionDao.addAudio('old', 'audio-1');
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        communityCollectionApiProvider.overrideWithValue(_AvailableFileApi()),
        isChinaUserProvider.overrideWithValue(false),
        backgroundFileDownloadServiceProvider.overrideWithValue(
          BackgroundFileDownloadService(
            runner: runner,
            registry: ResourceDownloadRegistry(),
          ),
        ),
        audioLibraryProvider.overrideWith(() => TestAudioLibrary()),
        collectionListProvider.overrideWith(() => TestCollectionList()),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await database.close();
      appDataDirectoryOverride = null;
      await directory.delete(recursive: true);
    });
    await container
        .read(communityDownloadProvider.notifier)
        .start(audioItemId: 'audio-1', displayName: '音频');
    await _until(() => runner.pending.isNotEmpty);
    expect(runner.pending.length, 1);
    final settled = waitUntilSettled(container, 'audio-1');
    await database.delete(database.collectionAudioItems).go();
    await database.collectionDao.hardDelete('old');
    await runner.complete(0);
    expect(await settled, isNull);
    expect((await database.audioItemDao.getById('audio-1'))!.audioPath, isNull);
    expect(
      await File('${directory.path}/audios/community/audio-1.mp3').exists(),
      isFalse,
    );
  });

  test('远端文件消失时下载不会永久停留在进行中', () async {
    final database = db.AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    final dataDirectory = await Directory.systemTemp.createTemp(
      'community-download-',
    );
    await database.collectionDao.upsert(
      db.CollectionsCompanion(
        id: const Value('collection-1'),
        name: const Value('Community'),
        createdDate: Value(DateTime(2026, 1, 1)),
        updatedAt: Value(DateTime(2026, 1, 1)),
        source: const Value('community'),
        remoteId: const Value('remote-1'),
      ),
    );
    await database.audioItemDao.upsert(
      db.AudioItemsCompanion(
        id: const Value('audio-1'),
        name: const Value('Missing file'),
        addedDate: Value(DateTime(2026, 1, 1)),
        updatedAt: Value(DateTime(2026, 1, 1)),
        remoteAudioId: const Value('file-1'),
      ),
    );
    await database
        .into(database.collectionAudioItems)
        .insert(
          db.CollectionAudioItemsCompanion(
            collectionId: const Value('collection-1'),
            audioItemId: const Value('audio-1'),
            addedAt: Value(DateTime(2026, 1, 1)),
          ),
        );

    final container = ProviderContainer(
      overrides: dedupeOverrides([
        appDatabaseProvider.overrideWithValue(database),
        communityCollectionApiProvider.overrideWithValue(_MissingFileApi()),
        communityFileLifecycleServiceProvider.overrideWithValue(
          CommunityFileLifecycleService(
            database: database,
            dataDir: () async => dataDirectory,
          ),
        ),
        audioLibraryProvider.overrideWith(() => TestAudioLibrary()),
        collectionListProvider.overrideWith(() => TestCollectionList()),
      ]),
    );
    addTearDown(() async {
      container.dispose();
      await database.close();
      if (await dataDirectory.exists()) {
        await dataDirectory.delete(recursive: true);
      }
    });

    final notifier = container.read(communityDownloadProvider.notifier);
    expect(
      await notifier.start(audioItemId: 'audio-1', displayName: 'Missing file'),
      StartResult.started,
    );
    expect(await waitUntilSettled(container, 'audio-1'), isA<DownloadFailed>());
    expect(
      container.read(communityDownloadProvider)['audio-1'],
      isA<DownloadFailed>(),
    );
  });

  test('社区字幕更新的学习进度同步失败时，新字幕一起回滚', () async {
    final database = db.AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    final now = DateTime(2026, 1, 1);
    const oldSrt = '1\n00:00:00,000 --> 00:00:02,000\nHelo world\n';
    await database.collectionDao.upsert(
      db.CollectionsCompanion(
        id: const Value('collection-1'),
        name: const Value('Community'),
        createdDate: Value(now),
        updatedAt: Value(now),
        source: const Value('community'),
        remoteId: const Value('remote-1'),
      ),
    );
    await database.audioItemDao.upsert(
      db.AudioItemsCompanion(
        id: const Value('audio-1'),
        name: const Value('Episode'),
        addedDate: Value(now),
        updatedAt: Value(now),
        remoteAudioId: const Value('file-1'),
        transcriptSrt: const Value(oldSrt),
      ),
    );
    await database
        .into(database.collectionAudioItems)
        .insert(
          db.CollectionAudioItemsCompanion(
            collectionId: const Value('collection-1'),
            audioItemId: const Value('audio-1'),
            addedAt: Value(now),
          ),
        );
    await database.bookmarkDao.addBookmark(
      db.BookmarksCompanion.insert(
        memorySubjectId: const Value('subject-0'),
        audioItemId: 'audio-1',
        sentenceText: 'Helo world',
        startTime: 0,
        endTime: 2,
        createdAt: now,
        updatedAt: now,
      ),
    );
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        appDatabaseProvider.overrideWithValue(database),
        communityCollectionApiProvider.overrideWithValue(
          _AvailableFileApi(title: 'Renamed Episode'),
        ),
        audioLibraryProvider.overrideWith(() => TestAudioLibrary()),
        collectionListProvider.overrideWith(() => TestCollectionList()),
        transcriptChangeSyncProvider.overrideWith(_FailingTranscriptSync.new),
      ]),
    );
    addTearDown(() async {
      container.dispose();
      await database.close();
    });

    await expectLater(
      container
          .read(communityDownloadProvider.notifier)
          .updateTranscript(audioItemId: 'audio-1'),
      throwsStateError,
    );

    expect(await database.audioItemDao.getTranscriptSrt('audio-1'), oldSrt);
    expect(
      (await database.audioItemDao.getById('audio-1'))!.name,
      'Episode',
      reason: '元数据与字幕一起回滚',
    );
    final bookmark = (await database.bookmarkDao.getByAudioId('audio-1'))
        .single;
    expect(bookmark.sentenceText, 'Helo world');
  });

  test('社区字幕更新后保留收藏句与学习进度，并按时间同步', () async {
    final database = db.AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    final now = DateTime(2026, 1, 1);
    await database.collectionDao.upsert(
      db.CollectionsCompanion(
        id: const Value('collection-1'),
        name: const Value('Community'),
        createdDate: Value(now),
        updatedAt: Value(now),
        source: const Value('community'),
        remoteId: const Value('remote-1'),
      ),
    );
    // 旧字幕：第 0 句有错字，第 1 句在新字幕中不存在。
    await database.audioItemDao.upsert(
      db.AudioItemsCompanion(
        id: const Value('audio-1'),
        name: const Value('Episode'),
        addedDate: Value(now),
        updatedAt: Value(now),
        remoteAudioId: const Value('file-1'),
        transcriptSrt: const Value(
          '1\n00:00:00,000 --> 00:00:02,000\nHelo world\n\n'
          '2\n00:00:02,000 --> 00:00:04,000\nBye\n',
        ),
      ),
    );
    await database
        .into(database.collectionAudioItems)
        .insert(
          db.CollectionAudioItemsCompanion(
            collectionId: const Value('collection-1'),
            audioItemId: const Value('audio-1'),
            addedAt: Value(now),
          ),
        );
    for (final (index, text, start, end) in [
      (0, 'Helo world', 0.0, 2.0),
      (1, 'Bye', 2.0, 4.0),
    ]) {
      await database.bookmarkDao.addBookmark(
        db.BookmarksCompanion.insert(
          memorySubjectId: Value('subject-$index'),
          audioItemId: 'audio-1',
          sentenceText: text,
          startTime: start,
          endTime: end,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    await database.learningProgressDao.upsert(
      db.LearningProgressesCompanion(
        audioItemId: const Value('audio-1'),
        currentStage: const Value('firstLearn'),
        currentSubStage: const Value('listenAndRepeat'),
        intensiveListenSentenceIndex: const Value(0),
        updatedAt: Value(now),
      ),
    );

    final container = ProviderContainer(
      overrides: dedupeOverrides([
        appDatabaseProvider.overrideWithValue(database),
        communityCollectionApiProvider.overrideWithValue(_AvailableFileApi()),
        audioLibraryProvider.overrideWith(() => TestAudioLibrary()),
        collectionListProvider.overrideWith(() => TestCollectionList()),
        analyticsOverride(),
        notificationPermissionOverride(),
        ...learningSettingsOverrides(),
      ]),
    );
    addTearDown(() async {
      container.dispose();
      await database.close();
    });

    final result = await container
        .read(communityDownloadProvider.notifier)
        .updateTranscript(audioItemId: 'audio-1');

    expect(result, SubtitleUpdateResult.updated);
    final bookmarks = await database.bookmarkDao.getByAudioId('audio-1');
    expect(bookmarks, hasLength(2), reason: '换字幕不清空收藏');
    expect(
      bookmarks.first.sentenceText,
      'Hello world',
      reason: '收藏文字改写为新字幕中对应的句子',
    );
    expect(bookmarks.last.sentenceText, 'Bye', reason: '来源句已删除时保持原样');
    expect(await database.bookmarkDao.getBookmarkedIndices('audio-1'), {0});
    final progress = await database.learningProgressDao.getByAudioId('audio-1');
    expect(progress, isNotNull, reason: '换字幕不清空学习进度');
    expect(progress!.currentSubStage, 'listenAndRepeat');
    expect(progress.intensiveListenSentenceIndex, 0);
  });

  test('文件大小元数据不准仍完成下载，且详情排序不覆盖合集排序', () async {
    final database = db.AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    final dataDirectory = await Directory.systemTemp.createTemp(
      'community-download-success-',
    );
    appDataDirectoryOverride = dataDirectory;
    await database.collectionDao.upsert(
      db.CollectionsCompanion(
        id: const Value('collection-1'),
        name: const Value('Community'),
        createdDate: Value(DateTime(2026, 1, 1)),
        updatedAt: Value(DateTime(2026, 1, 1)),
        source: const Value('community'),
        remoteId: const Value('remote-1'),
      ),
    );
    await database.audioItemDao.upsert(
      db.AudioItemsCompanion(
        id: const Value('audio-1'),
        name: const Value('Episode'),
        addedDate: Value(DateTime(2026, 1, 1)),
        updatedAt: Value(DateTime(2026, 1, 1)),
        remoteAudioId: const Value('file-1'),
      ),
    );
    await database
        .into(database.collectionAudioItems)
        .insert(
          db.CollectionAudioItemsCompanion(
            collectionId: const Value('collection-1'),
            audioItemId: const Value('audio-1'),
            addedAt: Value(DateTime(2026, 1, 1)),
            sortOrder: const Value(220),
          ),
        );

    final runner = _FakeBackgroundDownloadRunner();
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        appDatabaseProvider.overrideWithValue(database),
        communityCollectionApiProvider.overrideWithValue(_AvailableFileApi()),
        isChinaUserProvider.overrideWithValue(true),
        backgroundFileDownloadServiceProvider.overrideWithValue(
          BackgroundFileDownloadService(runner: runner),
        ),
        communityFileLifecycleServiceProvider.overrideWithValue(
          CommunityFileLifecycleService(
            database: database,
            dataDir: () async => dataDirectory,
          ),
        ),
        audioLibraryProvider.overrideWith(() => TestAudioLibrary()),
        collectionListProvider.overrideWith(() => TestCollectionList()),
      ]),
    );
    addTearDown(() async {
      container.dispose();
      await database.close();
      appDataDirectoryOverride = null;
      if (await dataDirectory.exists()) {
        await dataDirectory.delete(recursive: true);
      }
    });

    final notifier = container.read(communityDownloadProvider.notifier);
    expect(
      await notifier.start(audioItemId: 'audio-1', displayName: 'Episode'),
      StartResult.started,
    );
    expect(await waitUntilSettled(container, 'audio-1'), isNull);
    expect(runner.enqueuedDisplayName, 'Episode');
    expect(runner.enqueuedUri, Uri.parse('https://cn.example/episode.mp3'));
    final item = await database.audioItemDao.getById('audio-1');
    expect(item?.name, 'Episode');
    expect(item?.totalDuration, 12);
    expect(item?.audioPath, 'audios/community/audio-1.mp3');
    expect(await File('${dataDirectory.path}/${item?.audioPath}').length(), 3);
    final collectionAudioItem = await (database.select(
      database.collectionAudioItems,
    )..where((row) => row.collectionId.equals('collection-1'))).getSingle();
    expect(collectionAudioItem.sortOrder, 220);
  });

  test('不同条目可以同时下载，同一条目重复请求不会建第二个任务', () async {
    final database = db.AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    final dataDirectory = await Directory.systemTemp.createTemp(
      'community-concurrent-',
    );
    appDataDirectoryOverride = dataDirectory;
    await database.collectionDao.upsert(
      db.CollectionsCompanion(
        id: const Value('collection-1'),
        name: const Value('Community'),
        createdDate: Value(DateTime(2026, 1, 1)),
        updatedAt: Value(DateTime(2026, 1, 1)),
        source: const Value('community'),
        remoteId: const Value('remote-1'),
      ),
    );
    for (final id in ['audio-1', 'audio-2']) {
      await database.audioItemDao.upsert(
        db.AudioItemsCompanion(
          id: Value(id),
          name: Value(id),
          addedDate: Value(DateTime(2026, 1, 1)),
          updatedAt: Value(DateTime(2026, 1, 1)),
          remoteAudioId: Value('file-$id'),
        ),
      );
      await database
          .into(database.collectionAudioItems)
          .insert(
            db.CollectionAudioItemsCompanion(
              collectionId: const Value('collection-1'),
              audioItemId: Value(id),
              addedAt: Value(DateTime(2026, 1, 1)),
              sortOrder: Value(id == 'audio-1' ? 1 : 2),
            ),
          );
    }

    final runner = _HoldingBackgroundDownloadRunner();
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        appDatabaseProvider.overrideWithValue(database),
        communityCollectionApiProvider.overrideWithValue(_AvailableFileApi()),
        isChinaUserProvider.overrideWithValue(true),
        backgroundFileDownloadServiceProvider.overrideWithValue(
          BackgroundFileDownloadService(
            runner: runner,
            registry: ResourceDownloadRegistry(),
          ),
        ),
        communityFileLifecycleServiceProvider.overrideWithValue(
          CommunityFileLifecycleService(
            database: database,
            dataDir: () async => dataDirectory,
          ),
        ),
        audioLibraryProvider.overrideWith(() => TestAudioLibrary()),
        collectionListProvider.overrideWith(() => TestCollectionList()),
      ]),
    );
    addTearDown(() async {
      container.dispose();
      await database.close();
      appDataDirectoryOverride = null;
      await dataDirectory.delete(recursive: true);
    });

    final notifier = container.read(communityDownloadProvider.notifier);
    expect(
      await notifier.start(audioItemId: 'audio-1', displayName: 'Episode 1'),
      StartResult.started,
    );
    expect(
      await notifier.start(audioItemId: 'audio-2', displayName: 'Episode 2'),
      StartResult.started,
    );
    expect(
      await notifier.start(audioItemId: 'audio-1', displayName: 'Episode 1'),
      StartResult.alreadyRunning,
    );

    await _until(() => runner.pending.length == 2);
    expect(runner.pending, hasLength(2));
    expect(
      container.read(communityDownloadProvider).keys,
      unorderedEquals(['audio-1', 'audio-2']),
    );

    // 先订阅结束事件，再完成下载，避免错过结束时的状态变化。
    final first = waitUntilSettled(container, 'audio-1');
    final second = waitUntilSettled(container, 'audio-2');
    await runner.complete(0);
    await runner.complete(1);
    expect(await first, isNull);
    expect(await second, isNull);
  });

  test('下载失败后重试会重新开始，不被残留的失败状态拦截', () async {
    final database = db.AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    final dataDirectory = await Directory.systemTemp.createTemp(
      'community-retry-',
    );
    appDataDirectoryOverride = dataDirectory;
    await database.collectionDao.upsert(
      db.CollectionsCompanion(
        id: const Value('collection-1'),
        name: const Value('Community'),
        createdDate: Value(DateTime(2026, 1, 1)),
        updatedAt: Value(DateTime(2026, 1, 1)),
        source: const Value('community'),
        remoteId: const Value('remote-1'),
      ),
    );
    await database.audioItemDao.upsert(
      db.AudioItemsCompanion(
        id: const Value('audio-1'),
        name: const Value('Episode'),
        addedDate: Value(DateTime(2026, 1, 1)),
        updatedAt: Value(DateTime(2026, 1, 1)),
        remoteAudioId: const Value('file-1'),
      ),
    );
    await database
        .into(database.collectionAudioItems)
        .insert(
          db.CollectionAudioItemsCompanion(
            collectionId: const Value('collection-1'),
            audioItemId: const Value('audio-1'),
            addedAt: Value(DateTime(2026, 1, 1)),
          ),
        );

    final runner = _FakeBackgroundDownloadRunner();
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        appDatabaseProvider.overrideWithValue(database),
        communityCollectionApiProvider.overrideWithValue(_FlakyFileApi()),
        isChinaUserProvider.overrideWithValue(true),
        backgroundFileDownloadServiceProvider.overrideWithValue(
          BackgroundFileDownloadService(runner: runner),
        ),
        communityFileLifecycleServiceProvider.overrideWithValue(
          CommunityFileLifecycleService(
            database: database,
            dataDir: () async => dataDirectory,
          ),
        ),
        audioLibraryProvider.overrideWith(() => TestAudioLibrary()),
        collectionListProvider.overrideWith(() => TestCollectionList()),
      ]),
    );
    addTearDown(() async {
      container.dispose();
      await database.close();
      appDataDirectoryOverride = null;
      await dataDirectory.delete(recursive: true);
    });

    final notifier = container.read(communityDownloadProvider.notifier);
    expect(
      await notifier.start(audioItemId: 'audio-1', displayName: 'Episode'),
      StartResult.started,
    );
    expect(await waitUntilSettled(container, 'audio-1'), isA<DownloadFailed>());

    // 失败状态保留给 UI 展示，但不代表仍在下载，重试必须能重新开始。
    final retried = waitUntilSettled(container, 'audio-1');
    expect(
      await notifier.start(audioItemId: 'audio-1', displayName: 'Episode'),
      StartResult.started,
    );
    expect(await retried, isNull);
    expect(runner.enqueuedDisplayName, 'Episode');
    final item = await database.audioItemDao.getById('audio-1');
    expect(item?.audioPath, 'audios/community/audio-1.mp3');
  });
}
