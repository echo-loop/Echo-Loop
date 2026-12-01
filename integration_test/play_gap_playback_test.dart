/// 播放间隔（句间间隔）在 macOS 真实播放链路上的集成测试。
///
/// 用 ffmpeg 合成带明确句间空白的视频与音频材料（三句有声，句间各 1 秒静音），
/// 经真实 LearningSession 进入精听，走真实 media_kit 播放器与 MediaEngine，验证：
/// - 播放间隔开启时，每句的播放区间向相邻句中点扩展（首句从句首、末句到句尾），
///   相邻句区间首尾相接，句间空白被完整播放；
/// - 视频与音频素材分别由「视频素材 / 音频素材」开关决定，默认视频开、音频关；
/// - 播放间隔关闭（总开关或该素材类型关闭）时区间与原始字幕边界一致；
/// - 实际播放时长与区间时长一致（误差在输出缓冲允许范围内）。
///
/// 结论依据 PlayGap、MediaSentencePlayback、MediaEngine Range 日志断言。
///
/// 运行：flutter test integration_test/play_gap_playback_test.dart -d macos --flavor dev
library;

import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart' as db;
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/models/intensive_listen_settings.dart';
import 'package:echo_loop/models/media_load_result.dart';
import 'package:echo_loop/models/sentence.dart';
import 'package:echo_loop/providers/learning_session/intensive_listen_player_provider.dart';
import 'package:echo_loop/providers/learning_session/learning_session_provider.dart';
import 'package:echo_loop/providers/media_engine/media_engine_provider.dart';
import 'package:echo_loop/providers/settings_provider.dart';
import 'package:echo_loop/services/app_logger.dart';
import 'package:echo_loop/services/media_kit_player_backend.dart';
import 'package:echo_loop/services/media_session_router.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import '../test/helpers/mock_providers.dart';

const _mediaSeconds = 11;

/// 原始字幕边界（毫秒）：句间各有 1 秒静音，首句前 0.5 秒、末句后 1 秒。
const _sentenceCues = [(500, 3000), (4000, 6500), (7500, 10000)];

/// 播放间隔开启时的区间：相邻句在静音中点切分，首句从句首开始，末句到句尾结束。
const _gapRanges = [(500, 3500), (3500, 7000), (7000, 10000)];

/// 实际播放时长允许的误差：默认输出缓冲会让句尾提前或滞后约 200ms。
const _toleranceMs = 300;

final _startPattern = RegExp(
  r'event=sentence-start .*sentenceIndex=(\d+) rangeMs=(\d+)-(\d+) '
  r'originalMs=(\d+)-(\d+) gap=(on|off) startAtMs=(\S+)',
);
final _resultPattern = RegExp(
  r'event=sentence-result .*sentenceIndex=(\d+) elapsedMs=(\d+) result=(\S+)',
);
final _rangeReturnPattern = RegExp(
  r'return: id=(\d+) position=(-?\d+)ms result=(\S+) positionSource=(\w+)',
);

/// 一个测试场景：素材类型与播放间隔设置。为 null 的设置保持默认值。
class _Scenario {
  const _Scenario({
    required this.label,
    required this.isVideo,
    required this.expectGap,
    this.gapEnabled,
    this.gapAudio,
  });

  final String label;
  final bool isVideo;
  final bool expectGap;
  final bool? gapEnabled;
  final bool? gapAudio;
}

class _SentenceStart {
  _SentenceStart(
    this.index,
    this.startMs,
    this.endMs,
    this.gapOn,
    this.startAt,
  );

  final int index;
  final int startMs;
  final int endMs;
  final bool gapOn;
  final String startAt;
}

class _SentenceResult {
  _SentenceResult(this.index, this.elapsedMs, this.result);

  final int index;
  final int elapsedMs;
  final String result;
}

const _scenarios = [
  _Scenario(label: '视频素材·默认设置（播放间隔开、视频开）', isVideo: true, expectGap: true),
  _Scenario(label: '音频素材·默认设置（音频默认关）', isVideo: false, expectGap: false),
  _Scenario(
    label: '音频素材·打开音频开关',
    isVideo: false,
    expectGap: true,
    gapAudio: true,
  ),
  _Scenario(
    label: '视频素材·播放间隔总开关关闭',
    isVideo: true,
    expectGap: false,
    gapEnabled: false,
  ),
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory mediaDir;

  setUpAll(() async {
    // 与其它 macOS 媒体集成测试一致：先显示窗口。
    if (Platform.isMacOS) {
      await windowManager.ensureInitialized();
      await windowManager.show();
      await windowManager.focus();
    }
    mediaDir = await Directory.systemTemp.createTemp('play-gap-media-');
    await _generateMedia(mediaDir, 'gap-lesson.mp4', video: true);
    await _generateMedia(mediaDir, 'gap-lesson.m4a', video: false);
  });

  tearDownAll(() async {
    if (Platform.isMacOS) await windowManager.hide();
    await mediaDir.delete(recursive: true);
  });

  for (final scenario in _scenarios) {
    testWidgets(scenario.label, (tester) async {
      await _runIntensiveScenario(tester, scenario, mediaDir);
    }, timeout: const Timeout(Duration(minutes: 3)));
  }
}

/// 合成 [_mediaSeconds] 秒材料：三段有声（与 [_sentenceCues] 对齐），其余为静音。
Future<void> _generateMedia(
  Directory dir,
  String fileName, {
  required bool video,
}) async {
  const audioExpr =
      "aevalsrc=exprs='0.4*sin(2*PI*440*t)*"
      "(between(t,0.5,3)+between(t,4,6.5)+between(t,7.5,10))'"
      ':s=44100:d=$_mediaSeconds';
  final session = await FFmpegKit.executeWithArguments([
    '-y',
    if (video) ...[
      '-f',
      'lavfi',
      '-i',
      'testsrc=size=320x240:rate=25:duration=$_mediaSeconds',
    ],
    '-f',
    'lavfi',
    '-i',
    audioExpr,
    if (video) ...['-map', '0:v', '-map', '1:a', '-c:v', 'mpeg4', '-q:v', '4'],
    '-c:a',
    'aac',
    '-b:a',
    '128k',
    '${dir.path}/$fileName',
  ]);
  expect(
    ReturnCode.isSuccess(await session.getReturnCode()),
    isTrue,
    reason: await session.getOutput(),
  );
}

/// 期望区间（毫秒）：开启时取 [_gapRanges]，关闭时取原始 cue 边界。
List<(int, int)> _expectedRanges({required bool gapOn}) =>
    gapOn ? _gapRanges : _sentenceCues;

Future<void> _runIntensiveScenario(
  WidgetTester tester,
  _Scenario scenario,
  Directory mediaDir,
) async {
  final fileName = scenario.isVideo ? 'gap-lesson.mp4' : 'gap-lesson.m4a';
  await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
  final database = db.AppDatabase(
    NativeDatabase.memory(setup: db.configureAppDatabaseConnection),
  );
  appDataDirectoryOverride = mediaDir;
  AppLogger.instance.clear();
  SharedPreferences.setMockInitialValues({});
  final prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(database),
      sharedPreferencesProvider.overrideWithValue(prefs),
      mediaSessionRouterProvider.overrideWithValue(
        MediaSessionRouter(defaultHandler: BaseAudioHandler()),
      ),
      mediaBackendFactoryProvider.overrideWithValue(
        () => MediaKitPlayerBackend(),
      ),
      analyticsOverride(),
      usageOverride(),
      ...studyTimeOverrides(),
    ],
  );

  try {
    final now = DateTime.now();
    await tester.runAsync(
      () => database
          .into(database.audioItems)
          .insert(
            db.AudioItemsCompanion.insert(
              id: fileName,
              name: fileName,
              audioPath: Value(fileName),
              addedDate: now,
              updatedAt: now,
            ),
          ),
    );
    final item = createTestAudioItem(
      id: fileName,
      name: fileName,
      audioPath: fileName,
      transcriptPath: null,
      transcriptSource: TranscriptSource.local,
      totalDuration: _mediaSeconds,
    );
    final sentences = [
      for (final (i, (start, end)) in _sentenceCues.indexed)
        Sentence(
          index: i,
          text: 'sentence ${i + 1}',
          startTime: Duration(milliseconds: start),
          endTime: Duration(milliseconds: end),
        ),
    ];

    // AppSettings 从 SharedPreferences 异步加载，设置写入前等待其完成。
    await _settle(tester, const Duration(milliseconds: 300));
    final settings = container.read(appSettingsProvider.notifier);
    if (scenario.gapEnabled != null) {
      await tester.runAsync(
        () => settings.setPlayGapEnabled(scenario.gapEnabled!),
      );
    }
    if (scenario.gapAudio != null) {
      await tester.runAsync(
        () => settings.setPlayGapForAudio(scenario.gapAudio!),
      );
    }

    final learning = container.read(learningSessionProvider.notifier);
    MediaLoadResult? loadResult;
    Object? loadError;
    unawaited(
      learning
          .enterIntensiveListenMode(
            item,
            sentences,
            settings: const IntensiveListenSettings(
              pauseMode: PauseMode.fixed,
              fixedPauseSeconds: 1,
            ),
          )
          .then(
            (result) {
              loadResult = result;
            },
            onError: (Object error) {
              loadError = error;
            },
          ),
    );
    await _waitUntilPumped(
      tester,
      () => loadResult != null || loadError != null,
      reason: '精听应加载完成',
      timeout: const Duration(seconds: 60),
    );
    if (loadError != null) fail('精听加载失败：$loadError');
    expect(loadResult, MediaLoadResult.ready, reason: '精听应加载完成');

    unawaited(
      container.read(intensiveListenPlayerProvider.notifier).startPlaying(),
    );
    await _waitUntilPumped(
      tester,
      () => _sentenceResults().length >= sentences.length,
      reason: '三句应全部播放结束',
      timeout: const Duration(seconds: 90),
    );

    _expectPlayGap(scenario, sentences.length);

    await tester.runAsync(() => learning.exitLearningMode());
  } finally {
    container.dispose();
    await tester.runAsync(() => database.close());
    appDataDirectoryOverride = null;
  }
}

/// 让真实异步（原生播放器事件、文件 IO）与 Flutter 帧同时推进一段时间。
///
/// media_kit 的原生回调需要帧循环配合，单纯 runAsync 等待会卡在 open / setProperty。
Future<void> _settle(WidgetTester tester, Duration duration) async {
  final end = DateTime.now().add(duration);
  do {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  } while (DateTime.now().isBefore(end));
}

Future<void> _waitUntilPumped(
  WidgetTester tester,
  bool Function() condition, {
  required String reason,
  required Duration timeout,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('超时：$reason');
    }
    await _settle(tester, const Duration(milliseconds: 100));
  }
}

/// 核对本次播放的设置生效情况、每句区间与实际播放时长。
void _expectPlayGap(_Scenario scenario, int sentenceCount) {
  final gapLog = AppLogger.instance.entries.lastWhere(
    (entry) =>
        entry.tag == 'PlayGap' &&
        entry.message.contains('event=ranges-built source=intensiveListen'),
    orElse: () => fail('缺少 ranges-built 日志，播放间隔未参与精听'),
  );
  final expectedReason = scenario.expectGap
      ? 'enabled=true reason=on'
      : 'enabled=false reason=';
  expect(
    gapLog.message,
    contains(expectedReason),
    reason: '${scenario.label}：播放间隔生效状态不符：${gapLog.message}',
  );

  final starts = _sentenceStarts();
  expect(starts.map((start) => start.index).toList(), [
    for (var i = 0; i < sentenceCount; i++) i,
  ], reason: '应按顺序播放每一句');

  final expected = _expectedRanges(gapOn: scenario.expectGap);
  for (final (i, start) in starts.indexed) {
    final (rangeStart, rangeEnd) = expected[i];
    expect(start.gapOn, scenario.expectGap, reason: '第 ${i + 1} 句 gap 标记不符');
    expect(
      (start.startMs, start.endMs),
      (rangeStart, rangeEnd),
      reason: '${scenario.label}：第 ${i + 1} 句区间应为 $rangeStart-$rangeEnd ms',
    );
    expect(start.startAt, 'none', reason: '逐句播放不应从句中续播');
  }

  if (scenario.expectGap) {
    for (var i = 0; i + 1 < starts.length; i++) {
      expect(
        starts[i].endMs,
        starts[i + 1].startMs,
        reason: '第 ${i + 1} 句与下一句区间应首尾相接（播放头无跳动）',
      );
    }
  }

  final results = _sentenceResults();
  for (final (i, result) in results.indexed) {
    expect(
      result.result,
      contains('completed'),
      reason: '第 ${i + 1} 句应自然播完，实际 ${result.result}',
    );
    final (rangeStart, rangeEnd) = expected[i];
    expect(
      result.elapsedMs.toDouble(),
      closeTo((rangeEnd - rangeStart).toDouble(), _toleranceMs),
      reason: '${scenario.label}：第 ${i + 1} 句实际播放时长应接近区间时长',
    );
  }

  final returns = _rangeReturns();
  for (final (i, position) in returns.indexed) {
    final (_, rangeEnd) = expected[i];
    expect(
      position.toDouble(),
      closeTo(rangeEnd.toDouble(), _toleranceMs),
      reason: '第 ${i + 1} 句区间结束时播放头应停在 $rangeEnd ms 附近',
    );
  }
}

List<_SentenceStart> _sentenceStarts() {
  final starts = <_SentenceStart>[];
  for (final entry in AppLogger.instance.entries) {
    if (entry.tag != 'MediaSentencePlayback') continue;
    final match = _startPattern.firstMatch(entry.message);
    if (match == null) continue;
    starts.add(
      _SentenceStart(
        int.parse(match.group(1)!),
        int.parse(match.group(2)!),
        int.parse(match.group(3)!),
        match.group(6) == 'on',
        match.group(7)!,
      ),
    );
  }
  return starts;
}

List<_SentenceResult> _sentenceResults() {
  final results = <_SentenceResult>[];
  for (final entry in AppLogger.instance.entries) {
    if (entry.tag != 'MediaSentencePlayback') continue;
    final match = _resultPattern.firstMatch(entry.message);
    if (match == null) continue;
    results.add(
      _SentenceResult(
        int.parse(match.group(1)!),
        int.parse(match.group(2)!),
        match.group(3)!,
      ),
    );
  }
  return results;
}

/// MediaEngine 区间返回时的实际播放头位置（毫秒），按返回顺序排列。
List<int> _rangeReturns() {
  final positions = <int>[];
  for (final entry in AppLogger.instance.entries) {
    if (entry.tag != 'MediaEngine Range') continue;
    final match = _rangeReturnPattern.firstMatch(entry.message);
    if (match == null) continue;
    positions.add(int.parse(match.group(2)!));
  }
  return positions;
}
