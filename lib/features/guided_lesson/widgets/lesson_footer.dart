import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/common/playback_controls.dart';
import '../../../widgets/guide_flow.dart';
import '../domain/guided_lesson_state.dart';

/// 引导页底部：只有播放按钮；按需显示播放失败的处理和完成按钮。
class LessonFooter extends StatelessWidget {
  const LessonFooter({
    super.key,
    required this.state,
    required this.playGuideStep,
    required this.onTogglePlay,
    required this.onRetryPlayback,
    required this.onContinueWithoutAudio,
    required this.onFinish,
  });

  final GuidedLessonState state;
  final GuideStep playGuideStep;
  final VoidCallback onTogglePlay;
  final VoidCallback onRetryPlayback;
  final VoidCallback onContinueWithoutAudio;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: AppSpacing.l),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.m,
          AppSpacing.m,
          AppSpacing.m,
          0,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (state.failedPlayback != null)
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    l10n.guidedLessonPlaybackFailed,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                  TextButton(
                    onPressed: onRetryPlayback,
                    child: Text(l10n.retry),
                  ),
                  TextButton(
                    onPressed: onContinueWithoutAudio,
                    child: Text(l10n.guidedLessonContinueWithoutAudio),
                  ),
                ],
              ),
            GuideTarget(
              step: playGuideStep,
              onTargetTap: onTogglePlay,
              child: PlaybackCenterButton(
                onPressed: onTogglePlay,
                icon: playbackToggleGlyph(
                  state.playback == null
                      ? PlaybackToggleIcon.play
                      : PlaybackToggleIcon.pause,
                  color: theme.colorScheme.primary,
                  size: PlaybackControls.centerIconSize,
                ),
              ),
            ),
            if (state.isExploring) ...[
              const SizedBox(height: AppSpacing.s),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: onFinish,
                  child: Text(l10n.guidedLessonUnderstood),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
