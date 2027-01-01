import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'app_logger.dart';
import 'media_session_router.dart';

/// 系统媒体会话注册器的可替换初始化函数，供启动编排和测试复用。
typedef BackgroundMediaSessionInitializer = Future<void> Function(
  MediaSessionRouter router,
);

/// 后台媒体会话协调器。
///
/// 前台播放由 MediaEngine 负责；AudioService 注册只是后台、锁屏和通知栏能力。
/// 两者分开初始化，避免系统媒体服务失败时连前台播放也被阻断。
class BackgroundMediaSessionCoordinator {
  BackgroundMediaSessionCoordinator({
    BackgroundMediaSessionInitializer? initializeSystemSession,
    Future<void> Function()? configureAudioSession,
  }) : _initializeSystemSession =
           initializeSystemSession ?? _initializeAudioService,
       _configureAudioSession =
           configureAudioSession ?? _configureSpeechSession;

  final BackgroundMediaSessionInitializer _initializeSystemSession;
  final Future<void> Function() _configureAudioSession;

  Future<void>? _initialization;
  bool _systemSessionReady = false;

  /// 当前进程是否已经注册了 AudioService 系统媒体会话。
  bool get isSystemSessionReady => _systemSessionReady;

  /// 播放链路用它接管系统媒体会话；即使 AudioService 失败也保持可用。
  ///
  /// 没有媒体在播放时由空闲 handler 占位，其状态为 idle，系统据此移除锁屏卡片。
  late final MediaSessionRouter router = MediaSessionRouter(
    defaultHandler: BaseAudioHandler(),
  );

  /// 尝试注册系统媒体会话；并发调用共享同一个 Future。
  ///
  /// 失败会保留前台播放核心并继续向上抛出，启动编排可把失败写入降级报告；
  /// 下一次播放再次调用时会自动重试。
  Future<void> initializeSystemSession() {
    if (_systemSessionReady) return Future<void>.value();
    final current = _initialization;
    if (current != null) return current;

    final operation = _initializeOnce();
    _initialization = operation;
    return operation.whenComplete(() => _initialization = null);
  }

  Future<void> _initializeOnce() async {
    try {
      await _configureAudioSession();
    } catch (error, stackTrace) {
      // AudioSession 配置失败不应阻断前台播放或后续 AudioService 注册。
      AppLogger.log(
        'BackgroundAudio',
        'audio session configuration degraded: $error\n$stackTrace',
      );
    }
    try {
      await _initializeSystemSession(router);
      _systemSessionReady = true;
      AppLogger.log('BackgroundAudio', 'system media session ready');
    } catch (error, stackTrace) {
      AppLogger.log(
        'BackgroundAudio',
        'system media session unavailable; foreground playback remains available: '
            '$error\n$stackTrace',
      );
      rethrow;
    }
  }
}

/// audio_service 在 Windows 上由 audio_service_win 实现；Linux 没有实现，只保留前台播放。
bool get _isSystemMediaSessionSupported => !kIsWeb && !Platform.isLinux;

/// audio_session 没有 Windows、Linux 实现。
bool get _isAudioSessionSupported =>
    !kIsWeb && !Platform.isWindows && !Platform.isLinux;

/// 声明本应用的音频用途；中断与拔出耳机由当前媒体 handler 自行订阅处理。
Future<void> _configureSpeechSession() async {
  if (!_isAudioSessionSupported) return;
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.speech());
}

StreamSubscription<Object>? _audioServiceErrorSubscription;

Future<void> _initializeAudioService(MediaSessionRouter router) async {
  if (!_isSystemMediaSessionSupported) {
    AppLogger.log('BackgroundAudio', '当前平台没有系统媒体会话，跳过注册');
    return;
  }
  _audioServiceErrorSubscription ??= AudioService.asyncError.listen((error) {
    AppLogger.log('BackgroundAudio', 'audio service async error: $error');
  });
  await AudioService.init(
    builder: () => router,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'app.echoloop.audio',
      androidNotificationChannelName: 'Echo Loop Playback',
      androidStopForegroundOnPause: false,
      // 通知 small icon：app logo 的白色剪影（Android 强制单色，彩色 logo 见封面图）。
      androidNotificationIcon: 'drawable/ic_stat_logo',
    ),
  );
}

final backgroundMediaSessionCoordinator = BackgroundMediaSessionCoordinator();

/// 播放入口触发后台媒体会话的静默重试，不阻塞当前前台播放。
void retryBackgroundMediaSessionOnPlayback() {
  unawaited(
    // 失败原因已由协调器记录，下一次播放会再次重试。
    backgroundMediaSessionCoordinator.initializeSystemSession().catchError(
      (_) {},
    ),
  );
}
