/// 精听设置底部弹窗
///
/// 支持配置每句循环次数和句间停顿模式（智能/固定/倍数）。
/// 所有修改即时生效（直接写回 Provider），设置仅对当次精听有效。
library;

import 'package:flutter/material.dart';

import '../common/app_dropdown.dart';
import '../common/app_sliding_segmented_control.dart';
import '../common/setting_labeled_row.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/dictation/widgets/sentence_practice_mode_hint.dart';
import '../../features/dictation/widgets/sentence_practice_mode_settings.dart';
import '../../l10n/app_localizations.dart';
import '../../models/intensive_listen_settings.dart';
import '../../models/repeat_count_options.dart';
import '../../providers/learning_session/intensive_listen_player_provider.dart';
import '../../theme/app_theme.dart';
import '../../utils/playback_speed.dart';
import '../common/settings_sheet_scaffold.dart';

/// 显示精听设置底部弹窗
void showIntensiveListenSettingsSheet({required BuildContext context}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (context) => const _IntensiveListenSettingsSheet(),
  );
}

/// 精听设置面板（即时生效，无需确认按钮）
class _IntensiveListenSettingsSheet extends ConsumerWidget {
  const _IntensiveListenSettingsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final settings = ref.watch(
      intensiveListenPlayerProvider.select((s) => s.settings),
    );

    return SettingsSheetScaffold(
      title: l10n.intensiveListenSettings,
      subtitle: l10n.intensiveListenSettingsTemporaryHint,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 练习模式与挖空比例（与底部快捷按钮共用同一份设置）
          SentencePracticeModeSettings(
            mode: settings.practiceMode,
            blankRatioPercent: settings.blankRatioPercent,
            onModeChanged: (value) {
              showPracticeModeSwitchHint(
                context,
                previous: settings.practiceMode,
                selected: value,
              );
              ref
                  .read(intensiveListenPlayerProvider.notifier)
                  .updateSettings(settings.copyWith(practiceMode: value));
            },
            onBlankRatioChanged: (value) => ref
                .read(intensiveListenPlayerProvider.notifier)
                .updateSettings(settings.copyWith(blankRatioPercent: value)),
          ),
          const SizedBox(height: AppSpacing.l),

          // 听写总是等用户作答后再切句，控制模式不生效，因此隐藏；
          // 用户原来的选择保留，切回盲听后继续使用。
          if (!settings.practiceMode.isDictation) ...[
            _buildControlModeSection(l10n, theme, settings, ref),
            const SizedBox(height: AppSpacing.l),
          ],

          // 播放速度（手动/自动模式下都生效）
          _buildPlaybackSpeedSection(l10n, theme, settings, ref),

          const SizedBox(height: AppSpacing.l),

          // 两种控制模式共用循环次数与停顿设置。
          _buildRepeatCountRow(l10n, theme, settings, ref),
          if (settings.repeatCount != 1)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.intensiveListenAnnotationReplayUsesRepeatCount),
              value: settings.annotationReplayUsesRepeatCount,
              onChanged: (value) {
                ref
                    .read(intensiveListenPlayerProvider.notifier)
                    .updateSettings(
                      settings.copyWith(annotationReplayUsesRepeatCount: value),
                    );
              },
            ),
          const SizedBox(height: AppSpacing.l),

          // 句间停顿
          Text(
            l10n.intensiveListenPauseLabel,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.s),

          // 模式切换
          _buildPauseModeSelector(l10n, settings, ref),
          const SizedBox(height: AppSpacing.m),

          // 模式详情
          _buildPauseModeDetail(l10n, theme, settings, ref),
        ],
      ),
    );
  }

  /// 播放速度滑块
  ///
  /// 速度仅对当前会话生效，使用统一离散档位。
  Widget _buildPlaybackSpeedSection(
    AppLocalizations l10n,
    ThemeData theme,
    IntensiveListenSettings settings,
    WidgetRef ref,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingLabeledRow(
          label: Text(
            l10n.playbackSpeed,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          trailing: Text(
            _formatSpeed(settings.playbackSpeed),
            textAlign: TextAlign.right,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Slider(
          value: playbackSpeedSliderValue(settings.playbackSpeed),
          min: 0,
          max: (kUnifiedPlaybackSpeeds.length - 1).toDouble(),
          divisions: kUnifiedPlaybackSpeeds.length - 1,
          label: _formatSpeed(settings.playbackSpeed),
          onChanged: (value) {
            final speed = playbackSpeedFromSliderValue(value);
            ref
                .read(intensiveListenPlayerProvider.notifier)
                .updateSettings(settings.copyWith(playbackSpeed: speed));
          },
        ),
      ],
    );
  }

  /// 统一显示速度标签：始终保留一位小数。
  String _formatSpeed(double speed) => formatPlaybackSpeedLabel(speed);

  /// 控制模式选择区域
  Widget _buildControlModeSection(
    AppLocalizations l10n,
    ThemeData theme,
    IntensiveListenSettings settings,
    WidgetRef ref,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.listenAndRepeatControlModeLabel,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: AppSpacing.s),
        SizedBox(
          width: double.infinity,
          child: AppSlidingSegmentedControl<ShadowingControlMode>(
            semanticsLabel: l10n.listenAndRepeatControlModeLabel,
            segments: [
              AppSlidingSegment(
                value: ShadowingControlMode.auto,
                label: l10n.listenAndRepeatControlModeAuto,
                icon: Icons.bolt_rounded,
              ),
              AppSlidingSegment(
                value: ShadowingControlMode.manual,
                label: l10n.listenAndRepeatControlModeManual,
                icon: Icons.touch_app_rounded,
              ),
            ],
            selected: settings.controlMode,
            onSelected: (value) {
              ref
                  .read(intensiveListenPlayerProvider.notifier)
                  .updateSettings(settings.copyWith(controlMode: value));
            },
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            Icon(
              Icons.info_outline,
              size: 14,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                settings.isManualMode
                    ? l10n.intensiveListenControlModeManualDesc
                    : l10n.intensiveListenControlModeAutoDesc,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant.withValues(
                    alpha: 0.6,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 每句循环次数选择行
  Widget _buildRepeatCountRow(
    AppLocalizations l10n,
    ThemeData theme,
    IntensiveListenSettings settings,
    WidgetRef ref,
  ) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            l10n.intensiveListenRepeatCount,
            style: theme.textTheme.bodyLarge,
          ),
        ),
        const SizedBox(width: AppSpacing.s),
        AppDropdown<int>(
          value: settings.repeatCount,
          items: [
            ...kRepeatCountOptions.where((count) => count != 0).map((count) {
              return DropdownMenuItem(
                value: count,
                child: Text(l10n.intensiveListenRepeatCountValue(count)),
              );
            }),
            DropdownMenuItem(value: 0, child: Text(l10n.infiniteRepeat)),
          ],
          onChanged: (value) {
            if (value != null) {
              ref
                  .read(intensiveListenPlayerProvider.notifier)
                  .updateSettings(settings.copyWith(repeatCount: value));
            }
          },
        ),
      ],
    );
  }

  /// 停顿模式切换（分段单选）
  Widget _buildPauseModeSelector(
    AppLocalizations l10n,
    IntensiveListenSettings settings,
    WidgetRef ref,
  ) {
    return SizedBox(
      width: double.infinity,
      child: AppSlidingSegmentedControl<PauseMode>(
        semanticsLabel: l10n.intensiveListenPauseLabel,
        segments: [
          AppSlidingSegment(
            value: PauseMode.smart,
            label: l10n.pauseModeSmart,
            icon: Icons.bolt_rounded,
          ),
          AppSlidingSegment(
            value: PauseMode.fixed,
            label: l10n.pauseModeFixed,
            icon: Icons.timer_outlined,
          ),
          AppSlidingSegment(
            value: PauseMode.multiplier,
            label: l10n.pauseModeMultiplier,
            icon: Icons.straighten_rounded,
          ),
        ],
        selected: settings.pauseMode,
        onSelected: (value) {
          ref
              .read(intensiveListenPlayerProvider.notifier)
              .updateSettings(settings.copyWith(pauseMode: value));
        },
      ),
    );
  }

  /// 停顿模式详情区域
  Widget _buildPauseModeDetail(
    AppLocalizations l10n,
    ThemeData theme,
    IntensiveListenSettings settings,
    WidgetRef ref,
  ) {
    switch (settings.pauseMode) {
      case PauseMode.smart:
        return Row(
          children: [
            Icon(
              Icons.info_outline,
              size: 14,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                l10n.intensiveListenPauseSmartDesc,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant.withValues(
                    alpha: 0.6,
                  ),
                ),
              ),
            ),
          ],
        );

      case PauseMode.fixed:
        final options = IntensiveListenSettings.fixedPauseOptions;
        var idx = options.indexOf(settings.fixedPauseSeconds);
        if (idx < 0) idx = 2; // 回退到 3 秒
        return Row(
          children: [
            Expanded(
              child: Slider(
                value: idx.toDouble(),
                min: 0,
                max: (options.length - 1).toDouble(),
                divisions: options.length - 1,
                label: '${options[idx]}s',
                onChanged: (v) {
                  ref
                      .read(intensiveListenPlayerProvider.notifier)
                      .updateSettings(
                        settings.copyWith(
                          fixedPauseSeconds: options[v.round()],
                        ),
                      );
                },
              ),
            ),
            SizedBox(
              width: 36,
              child: Text(
                '${settings.fixedPauseSeconds}s',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        );

      case PauseMode.multiplier:
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              l10n.intensiveListenPauseMultiplierLabel,
              style: theme.textTheme.bodyLarge,
            ),
            AppDropdown<double>(
              value: settings.pauseMultiplier,
              items: IntensiveListenSettings.multiplierOptions.map((value) {
                return DropdownMenuItem(
                  value: value,
                  child: Text(
                    l10n.intensiveListenPauseMultiplierValue(
                      value.toStringAsFixed(
                        value == value.roundToDouble() ? 0 : 1,
                      ),
                    ),
                  ),
                );
              }).toList(),
              onChanged: (value) {
                if (value != null) {
                  ref
                      .read(intensiveListenPlayerProvider.notifier)
                      .updateSettings(
                        settings.copyWith(pauseMultiplier: value),
                      );
                }
              },
            ),
          ],
        );
    }
  }
}
