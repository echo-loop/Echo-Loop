/// 录音后端契约。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/speech_practice_models.dart';
import 'record_speech_practice_backend.dart';

/// 全应用共用一个录音后端；转录与评分由云端链路负责。
final speechPracticeBackendProvider = Provider<SpeechPracticeBackend>(
  (ref) => RecordSpeechPracticeBackend(),
);

/// 录音后端异常。
class SpeechPracticePlatformException implements Exception {
  /// 错误码。
  final String code;

  /// 错误消息。
  final String message;

  const SpeechPracticePlatformException(this.code, this.message);

  @override
  String toString() => 'SpeechPracticePlatformException($code, $message)';
}

/// 统一的录音后端接口。
abstract class SpeechPracticeBackend {
  /// 当前平台是否支持该能力。
  bool get isSupported;

  /// 获取麦克风权限状态。
  Future<SpeechPracticePermissionState> getPermissionStatus();

  /// 请求麦克风权限。
  Future<SpeechPracticePermissionState> requestPermissions();

  /// 录音事件流。
  Stream<SpeechPracticeEvent> get events;

  /// 准备录音器；iOS 上同时把音频会话切换为录音配置。
  Future<void> warmup({String locale = 'en-US'});

  /// 开始录音，返回录音文件路径。
  Future<String> startSession({
    required String promptId,
    String locale = 'en-US',
    bool streamAudio = false,
  });

  /// 停止录音。
  Future<SpeechPracticeStopResult> stopSession();

  /// 返回裁剪结果和文件时长，范围不匹配时保留原录音。
  Future<String> trimRecording(String filePath, SpeechTrimRange range);

  /// 取消当前录音，并删除未完成的录音文件。
  Future<void> cancelSession();

  /// 删除临时录音文件。
  Future<void> deleteRecording(String filePath);

  /// 释放录音器与麦克风，恢复播放用的音频会话。
  Future<void> shutdown();
}
