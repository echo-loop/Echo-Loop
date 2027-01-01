import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../domain/mini_player_settings.dart';
import '../providers/mini_player_settings_provider.dart';
import 'mini_player_panel_parts.dart';

/// 小窗旁的设置浮窗：显示内容开关、字幕字号与颜色、样式与不透明度，改动立即反映在小窗上。
class MiniPlayerSettingsPanel extends ConsumerWidget {
  const MiniPlayerSettingsPanel({
    super.key,
    required this.hasVideo,
    required this.autoFontSize,
    required this.subtitleBrightness,
  });

  /// 当前材料没有画面时不显示画面开关。
  final bool hasVideo;

  /// 自适应时字幕实际使用的目标字号，滑块据此显示。
  final double autoFontSize;

  /// 字幕背景的明暗，色块按它显示实际效果。
  final Brightness subtitleBrightness;

  static const _opacityStep = 0.02;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final settings = ref.watch(miniPlayerSettingsProvider);
    final notifier = ref.read(miniPlayerSettingsProvider.notifier);
    final manualFontSize = settings.subtitleFontSize;

    return MiniPanelCard(
      key: const ValueKey('mini-player-settings-panel'),
      children: [
        // 窄窗口或系统大字体下整体缩小，避免溢出。
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MiniPanelToggle(
                key: const ValueKey('mini-player-toggle-subtitle'),
                label: l10n.miniPlayerShowSubtitle,
                isSelected: settings.showsSubtitle,
                onChanged: notifier.setShowsSubtitle,
              ),
              if (hasVideo) ...[
                const SizedBox(width: AppSpacing.m),
                MiniPanelToggle(
                  key: const ValueKey('mini-player-toggle-video'),
                  label: l10n.miniPlayerShowVideo,
                  isSelected: settings.showsVideo,
                  onChanged: notifier.setShowsVideo,
                ),
              ],
            ],
          ),
        ),
        if (settings.showsSubtitle)
          MiniPanelSliderRow(
            sliderKey: const ValueKey('mini-player-font-size'),
            label: l10n.miniPlayerSubtitleSize,
            min: MiniPlayerSettings.minimumSubtitleFontSize,
            max: MiniPlayerSettings.maximumSubtitleFontSize,
            divisions:
                (MiniPlayerSettings.maximumSubtitleFontSize -
                        MiniPlayerSettings.minimumSubtitleFontSize)
                    .round(),
            value: manualFontSize ?? autoFontSize,
            valueLabel: (value) => '${value.round()}',
            onChanged: notifier.setSubtitleFontSize,
            trailing: MiniPanelChip(
              key: const ValueKey('mini-player-font-size-auto'),
              label: l10n.miniPlayerAutoSize,
              isSelected: manualFontSize == null,
              // 关闭自适应时沿用当前字号，避免画面跳变。
              onTap: () => notifier.setSubtitleFontSize(
                manualFontSize == null ? autoFontSize.roundToDouble() : null,
              ),
            ),
          ),
        if (settings.showsSubtitle)
          MiniPanelOptionRow(
            label: l10n.miniPlayerSubtitleColor,
            children: [
              for (final color in MiniSubtitleColor.values)
                MiniPanelSwatch(
                  key: ValueKey('mini-player-color-${color.name}'),
                  color:
                      color.resolve(subtitleBrightness) ??
                      // 默认色在画面上固定为白色，与字幕实际颜色一致。
                      (subtitleBrightness == Brightness.dark
                          ? Colors.white
                          : Colors.black87),
                  label: _colorName(l10n, color),
                  isSelected: settings.subtitleColor == color,
                  onTap: () => notifier.setSubtitleColor(color),
                ),
            ],
          ),
        MiniPanelOptionRow(
          label: l10n.miniPlayerStyle,
          children: [
            for (final style in MiniPlayerStyle.values) ...[
              if (style.index > 0) const SizedBox(width: 6),
              MiniPanelChip(
                key: ValueKey('mini-player-style-${style.name}'),
                label: switch (style) {
                  MiniPlayerStyle.light => l10n.miniPlayerStyleLight,
                  MiniPlayerStyle.dark => l10n.miniPlayerStyleDark,
                  MiniPlayerStyle.auto => l10n.miniPlayerStyleAuto,
                },
                isSelected: settings.style == style,
                onTap: () => notifier.setStyle(style),
              ),
            ],
          ],
        ),
        MiniPanelSliderRow(
          sliderKey: const ValueKey('mini-player-opacity'),
          label: l10n.miniPlayerOpacity,
          min: MiniPlayerSettings.minimumOpacity,
          max: 1,
          divisions: ((1 - MiniPlayerSettings.minimumOpacity) / _opacityStep)
              .round(),
          value: settings.opacity,
          valueLabel: (value) => '${(value * 100).round()}%',
          onChanged: notifier.setOpacity,
        ),
      ],
    );
  }

  String _colorName(AppLocalizations l10n, MiniSubtitleColor color) =>
      switch (color) {
        MiniSubtitleColor.standard => l10n.miniPlayerColorDefault,
        MiniSubtitleColor.yellow => l10n.miniPlayerColorYellow,
        MiniSubtitleColor.green => l10n.miniPlayerColorGreen,
        MiniSubtitleColor.blue => l10n.miniPlayerColorBlue,
        MiniSubtitleColor.orange => l10n.miniPlayerColorOrange,
        MiniSubtitleColor.pink => l10n.miniPlayerColorPink,
      };
}
