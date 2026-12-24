import 'dart:async';

import 'package:echo_loop/services/pronunciation/local_audio_clip_player.dart';

/// 短音频播放后端替身：记录打开与倍速，由测试发出完成、错误和位置事件。
class FakeAudioClipPlayerBackend implements AudioClipPlayerBackend {
  final rates = <double>[];

  @override
  Future<void> setRate(double rate) async => rates.add(rate);

  bool completeOnOpen = false;
  String? errorOnOpen;
  final completedController = StreamController<void>.broadcast();
  final errorController = StreamController<String>.broadcast();
  final positionController = StreamController<Duration>.broadcast();
  final firstOpen = Completer<void>();
  final opened = <String>[];
  final openedStarts = <Duration>[];
  Duration currentPosition = Duration.zero;
  int stops = 0;

  @override
  Stream<void> get completed => completedController.stream;
  @override
  Stream<String> get errors => errorController.stream;
  @override
  Stream<Duration> get positions => positionController.stream;
  @override
  Duration get position => currentPosition;
  @override
  Future<void> open(String filePath, {Duration start = Duration.zero}) async {
    opened.add(filePath);
    if (!firstOpen.isCompleted) firstOpen.complete();
    openedStarts.add(start);
    currentPosition = start;
    if (completeOnOpen) completedController.add(null);
    if (errorOnOpen case final message?) errorController.add(message);
  }

  int pauses = 0;
  int resumes = 0;
  @override
  Future<void> pause() async => pauses++;
  @override
  Future<void> resume() async => resumes++;

  @override
  Future<void> stop() async => stops++;
  @override
  Future<void> dispose() async {
    await completedController.close();
    await errorController.close();
    await positionController.close();
  }
}
