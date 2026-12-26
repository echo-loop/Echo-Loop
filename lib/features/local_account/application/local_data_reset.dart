import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../database/app_database.dart';
import '../../../database/providers.dart';
import '../../../providers/audio_library_provider.dart';
import '../../../providers/collection_provider.dart';
import '../../../providers/learning_progress_provider.dart';
import '../../../providers/media_engine/media_engine_provider.dart';
import '../../../providers/media_playback/media_playback_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../providers/short_audio_player_provider.dart';
import '../../../providers/tag_provider.dart';
import '../../../services/app_logger.dart';
import '../../../services/bundled_example_installer.dart';
import '../../../utils/app_data_dir.dart';
import '../../english_level/data/english_level_store.dart';
import '../../english_level/providers/english_level_provider.dart';
import '../../onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import '../../user_sync/providers/user_sync_providers.dart';
import '../../user_sync/providers/user_sync_settings_providers.dart';

const _logTag = 'LocalDataReset';

/// 本机数据库文件；演示库一并删除，清空后回到正式库。
const _databaseFileNames = ['echo_loop.db', 'echo_loop_demo.db'];
const _databaseFileSuffixes = ['', '-wal', '-shm', '-journal'];

/// 应用数据目录下属于用户内容的目录：素材、字幕、波形、合集封面、导入临时文件、
/// 演示数据和播放封面。日志、缓存目录和已下载的离线资源（词典、发音、TTS 模型）
/// 不属于账号数据，保留以免重新下载。
const localUserContentDirectories = [
  'audios',
  'transcripts',
  'waveforms',
  'collection_covers',
  'tmp',
  'demo',
  'now_playing_artwork',
];

/// 清空本机数据时删除的偏好：同步设置与内置示例安装标记，删除后回到刚安装时的默认值，
/// 内置示例随之重新安装。界面、播放与学习等设备偏好保留。
const localUserPreferenceKeys = [
  userSyncSettingsPreferenceKey,
  BundledExampleInstaller.installedPreferenceKey,
  EnglishLevelStore.preferenceKey,
];

/// 文件被占用时的重试次数与间隔，合计最多等待约 3 秒。
const _maxDeleteAttempts = 16;
const _deleteRetryDelay = Duration(milliseconds: 200);

/// 删除文件或目录，被占用时短暂重试。
///
/// 数据库连接关闭返回后，后台 isolate 仍可能在释放文件句柄；Windows 不允许删除仍被
/// 打开的文件。重试后仍失败则抛出最后一次的异常。
Future<void> _deleteWithRetry(FileSystemEntity entity) async {
  for (var attempt = 1; ; attempt++) {
    try {
      await entity.delete(recursive: entity is Directory);
      return;
    } on FileSystemException catch (error) {
      if (attempt >= _maxDeleteAttempts) rethrow;
      if (attempt == 1) {
        AppLogger.log(
          _logTag,
          '文件暂时无法删除，稍后重试 event=delete_retry '
          'name=${p.basename(entity.path)} osError=${error.osError?.errorCode}',
        );
      }
      await Future<void>.delayed(_deleteRetryDelay);
    }
  }
}

/// 删除数据库文件与用户内容目录，返回删除的条目数。单项失败直接抛出，
/// 由调用方决定是否继续，避免把残留的旧账号数据当作已清空。
Future<int> deleteLocalUserFiles(Directory dataDirectory) async {
  var deleted = 0;
  for (final name in _databaseFileNames) {
    for (final suffix in _databaseFileSuffixes) {
      final file = File(p.join(dataDirectory.path, '$name$suffix'));
      if (await file.exists()) {
        await _deleteWithRetry(file);
        deleted++;
      }
    }
  }
  for (final name in localUserContentDirectories) {
    final directory = Directory(p.join(dataDirectory.path, name));
    if (await directory.exists()) {
      await _deleteWithRetry(directory);
      deleted++;
    }
  }
  return deleted;
}

/// 清空本机数据，恢复到刚安装的状态。
///
/// 依次释放播放器占用的素材文件、停止同步、关闭数据库、删除数据库与用户内容文件、
/// 重置相关偏好，再打开新的空数据库并重新安装内置示例。删除失败时仍会重新打开数据库，避免应用处于无库状态，
/// 失败向上抛出由界面提示。调用方随后负责更新本机数据的归属账号。
///
/// 使用容器而不是页面的 `ref`：清空期间页面可能被移除，流程仍须完整执行。
Future<void> resetLocalData(ProviderContainer container) async {
  final stopwatch = Stopwatch()..start();
  AppLogger.log(_logTag, '开始清空本机数据 event=reset_started');
  await container.read(mediaPlaybackProvider.notifier).releaseFromScreen();
  await container.read(mediaEngineProvider.notifier).unloadMedia();
  await container.read(shortAudioPlayerProvider).stop();
  AppLogger.log(_logTag, '播放器已释放素材文件 event=reset_media_released');
  await container.read(userSyncServiceProvider).suspendForDatabaseReplacement();
  await closeCurrentDatabase(
    studyTimeService: container.read(studyTimeServiceProvider),
  );
  AppLogger.log(_logTag, '旧数据库已关闭 event=reset_database_closed');
  final preferences = container.read(sharedPreferencesProvider);
  late final AppDatabase database;
  try {
    final deleted = await deleteLocalUserFiles(await getAppDataDirectory());
    for (final key in localUserPreferenceKeys) {
      await preferences.remove(key);
    }
    AppLogger.log(
      _logTag,
      '本机数据文件已删除 event=reset_files_deleted entries=$deleted',
    );
  } finally {
    // 无论删除是否完整都重新打开正式库，保证应用可继续使用。
    database = AppDatabase(openConnectionWithName(_databaseFileNames.first));
    switchAppDatabase(database, container.invalidate);
    container.invalidate(userSyncSettingsProvider);
    container.read(englishLevelProvider.notifier).clear();
  }
  if (container.read(appSettingsProvider).isDemoMode) {
    await container.read(appSettingsProvider.notifier).setDemoMode(false);
  }
  await BundledExampleInstaller(database, preferences).installOnFirstLaunch();
  await container.read(audioLibraryProvider.notifier).loadLibrary();
  await container.read(collectionListProvider.notifier).loadCollections();
  await container.read(tagListProvider.notifier).loadTags();
  await container.read(learningProgressProvider.notifier).loadAll();
  AppLogger.log(
    _logTag,
    '本机数据已清空 event=reset_completed elapsedMs=${stopwatch.elapsedMilliseconds}',
  );
}
