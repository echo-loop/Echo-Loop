/// 跟读录音自动回听（页面层）
///
/// 跟读页与难句补练的跟读模式共用。流程引擎进入 [ReviewingRecording] 后，由页面完成
/// 首次询问与录音播放，再通知引擎继续；阶段被打断时停止播放。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../models/speech_practice_models.dart';
import '../../providers/learning_settings_provider.dart';
import '../../providers/repeat_flow/repeat_flow_phase.dart';
import '../../providers/speech/speech_recording_controller.dart';
import '../../services/app_logger.dart';
import '../../services/audio_preview_controller.dart';
import '../dialogs/auto_playback_prompt_dialog.dart';

/// 跟读录音回放使用的试听控制器。
///
/// 自动回听与用户点击 badge 共用同一份播放状态；测试中可注入无平台依赖的替身。
final repeatRecordingPreviewProvider = Provider<AudioPreviewController>((ref) {
  final preview = AudioPreviewController();
  ref.onDispose(() => unawaited(preview.dispose()));
  return preview;
});

mixin RepeatRecordingReviewMixin<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  late final AudioPreviewController _preview;
  ProviderSubscription<String?>? _recordingPathSubscription;

  /// 当前流程阶段；没有跟读流程时为 null。
  RepeatFlowPhase? get repeatFlowPhase;

  /// 通知流程引擎本次回听已结束。
  void completeRecordingReview(int reviewId);

  @override
  void initState() {
    super.initState();
    _preview = ref.read(repeatRecordingPreviewProvider);
    // 录音被清除或换成新录音（切句、重播、重录）时，旧录音不能继续播放。
    _recordingPathSubscription = ref.listenManual<String?>(
      speechRecordingControllerProvider.select(
        (s) => s.currentAttempt?.filePath,
      ),
      (_, _) => _stopPreview(),
    );
  }

  @override
  void dispose() {
    _recordingPathSubscription?.close();
    _stopPreview();
    super.dispose();
  }

  /// 流程阶段变化时调用：进入回听阶段则开始，离开则停止播放。
  void handleRepeatFlowPhaseChanged(
    RepeatFlowPhase? previous,
    RepeatFlowPhase? next,
  ) {
    final previousId = _reviewIdOf(previous);
    final nextId = _reviewIdOf(next);
    if (previousId == nextId) return;
    if (previousId != null) _stopPreview();
    if (nextId != null) unawaited(_reviewRecording(nextId));
  }

  int? _reviewIdOf(RepeatFlowPhase? phase) =>
      phase is ReviewingRecording ? phase.reviewId : null;

  bool _isCurrentReview(int reviewId) =>
      mounted && _reviewIdOf(repeatFlowPhase) == reviewId;

  void _stopPreview() {
    if (_preview.isPlaying) unawaited(_preview.stop());
  }

  Future<void> _reviewRecording(int reviewId) async {
    // 本方法由状态监听触发，先让出当前通知，避免在通知过程中再次修改流程状态。
    await Future<void>.value();
    if (!_isCurrentReview(reviewId)) return;
    try {
      final attempt = ref
          .read(speechRecordingControllerProvider)
          .currentAttempt;
      final path = attempt?.filePath;
      if (attempt == null || path == null || path.isEmpty) return;

      await _maybeShowPrompt(attempt);
      if (!_isCurrentReview(reviewId)) return;
      if (!ref
          .read(learningSettingsProvider)
          .autoPlayListenAndRepeatRecording) {
        return;
      }
      final completed = await _preview.play(path);
      AppLogger.log(
        'RepeatReview',
        '自动回听${completed ? "播放结束" : "未播完"}: reviewId=$reviewId',
      );
    } finally {
      if (_isCurrentReview(reviewId)) completeRecordingReview(reviewId);
    }
  }

  /// 首次跟读完成后询问是否开启自动回听；已开启或已询问过则跳过。
  ///
  /// 识别失败时可能正在弹出登录或额度引导，留到下次录音再询问，避免弹窗叠加。
  Future<void> _maybeShowPrompt(SpeechPracticeAttempt attempt) async {
    final settings = ref.read(learningSettingsProvider);
    if (settings.autoPlayListenAndRepeatRecording ||
        settings.listenAndRepeatAutoPlaybackPromptShown ||
        attempt.isRecognitionFailure) {
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    final enabled = await showAutoPlaybackPromptDialog(
      context: context,
      title: l10n.listenAndRepeatAutoPlaybackPromptTitle,
      message: l10n.listenAndRepeatAutoPlaybackPromptMessage,
    );
    if (!mounted) return;
    AppLogger.log('RepeatReview', '首次询问自动回听: enabled=$enabled');
    final notifier = ref.read(learningSettingsProvider.notifier);
    await notifier.markListenAndRepeatAutoPlaybackPromptShown();
    if (enabled) await notifier.setAutoPlayListenAndRepeatRecording(true);
  }
}
