/// 播放设置页面
///
/// 当前包含：
/// - 句间间隔：播放间隔总开关（默认开启），以及视频、音频素材各自的开关
///   （视频默认开启，音频默认关闭）
/// - 自动跳过静音开关（默认开启），与播放间隔互斥：对播放间隔生效的素材不再跳过
/// - 静音阈值选择（跳过静音生效时才显示，默认 2 秒）
/// - 播放原音时逐词高亮开关（默认开启）
/// - 暂停后从句首继续开关（默认关闭，关闭时从暂停的精确位置继续）
///
/// 后续若有更多播放相关参数（速率、间隔等），都加在这里。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:echo_loop/widgets/common/svg_action_icon.dart';

import '../l10n/app_localizations.dart';
import '../providers/settings_provider.dart';
import '../theme/app_theme.dart';

class PlaybackSettingsScreen extends ConsumerWidget {
  const PlaybackSettingsScreen({super.key});

  /// 阈值可选值（秒）
  static const _thresholdOptions = <int>[1, 2, 3, 5, 8, 10];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final settings = ref.watch(appSettingsProvider);
    final controller = ref.read(appSettingsProvider.notifier);
    final colorScheme = Theme.of(context).colorScheme;
    // 视频与音频素材都开启播放间隔时，跳过静音对所有素材都不生效。
    final skipSilenceEffective = !(settings.playGapEnabled &&
        settings.playGapForVideo &&
        settings.playGapForAudio);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.playbackSettings)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.m),
        children: [
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: _emojiIcon('🎞️'),
                  title: Text(l10n.playGapTitle),
                  subtitle: Text(
                    l10n.playGapDescription,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.6,
                      ),
                    ),
                  ),
                  value: settings.playGapEnabled,
                  onChanged: controller.setPlayGapEnabled,
                ),
                if (settings.playGapEnabled) ...[
                  const Divider(height: 1, indent: 72),
                  SwitchListTile(
                    contentPadding: const EdgeInsetsDirectional.only(
                      start: 72,
                      end: AppSpacing.m,
                    ),
                    title: Text(l10n.playGapVideoTitle),
                    value: settings.playGapForVideo,
                    onChanged: controller.setPlayGapForVideo,
                  ),
                  const Divider(height: 1, indent: 72),
                  SwitchListTile(
                    contentPadding: const EdgeInsetsDirectional.only(
                      start: 72,
                      end: AppSpacing.m,
                    ),
                    title: Text(l10n.playGapAudioTitle),
                    value: settings.playGapForAudio,
                    onChanged: controller.setPlayGapForAudio,
                  ),
                ],
                const Divider(height: 1, indent: 56),
                SwitchListTile(
                  secondary: _emojiIcon('🤫'),
                  title: Text(l10n.skipSilenceTitle),
                  subtitle: Text(
                    skipSilenceEffective
                        ? l10n.skipSilenceDescription
                        : l10n.skipSilenceTakenOverByPlayGap,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.6,
                      ),
                    ),
                  ),
                  value: settings.skipSilenceEnabled,
                  onChanged: skipSilenceEffective
                      ? controller.setSkipSilenceEnabled
                      : null,
                ),
                if (settings.skipSilenceEnabled && skipSilenceEffective) ...[
                  const Divider(height: 1, indent: 56),
                  ListTile(
                    leading: _emojiIcon('⏱️'),
                    title: Text(l10n.silenceThreshold),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.silenceThresholdValue(
                            settings.silenceThresholdSeconds,
                          ),
                          style: TextStyle(color: colorScheme.onSurfaceVariant),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                    onTap: () =>
                        _showThresholdDialog(context, settings, controller),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.m),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: _emojiIcon('🔤'),
                  title: Text(l10n.wordHighlightTitle),
                  subtitle: Text(
                    l10n.wordHighlightDescription,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.6,
                      ),
                    ),
                  ),
                  value: settings.wordHighlightEnabled,
                  onChanged: controller.setWordHighlightEnabled,
                ),
                const Divider(height: 1, indent: 56),
                SwitchListTile(
                  secondary: _emojiIcon('⏮️'),
                  title: Text(l10n.resumeFromSentenceStartTitle),
                  subtitle: Text(
                    settings.resumeFromSentenceStartEnabled
                        ? l10n.resumeFromSentenceStartEnabledDescription
                        : l10n.resumeFromSentenceStartDisabledDescription,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.6,
                      ),
                    ),
                  ),
                  value: settings.resumeFromSentenceStartEnabled,
                  onChanged: controller.setResumeFromSentenceStartEnabled,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 阈值选择对话框
  Future<void> _showThresholdDialog(
    BuildContext context,
    AppSettingsState settings,
    AppSettings controller,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.silenceThreshold),
        contentPadding: const EdgeInsets.symmetric(vertical: AppSpacing.s),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final value in _thresholdOptions)
                _buildThresholdOption(
                  dialogContext,
                  l10n,
                  settings,
                  controller,
                  value,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildThresholdOption(
    BuildContext context,
    AppLocalizations l10n,
    AppSettingsState settings,
    AppSettings controller,
    int seconds,
  ) {
    final isSelected = settings.silenceThresholdSeconds == seconds;
    return ListTile(
      leading: isSelected
          ? SvgActionIcon(
              assetName: 'assets/icon/check-circle-3.svg',
              color: Theme.of(context).colorScheme.primary,
            )
          : Icon(
              Icons.circle_outlined,
              color: Theme.of(context).colorScheme.outline,
            ),
      title: Text(l10n.silenceThresholdValue(seconds)),
      selected: isSelected,
      onTap: () {
        if (!isSelected) {
          controller.setSilenceThresholdSeconds(seconds);
        }
        Navigator.pop(context);
      },
    );
  }

  Widget _emojiIcon(String emoji) {
    return SizedBox(
      width: 32,
      height: 32,
      child: Center(child: Text(emoji, style: const TextStyle(fontSize: 22))),
    );
  }
}
