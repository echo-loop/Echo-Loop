import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/subtitle_text_prefs_provider.dart';
import '../domain/mini_player_settings.dart';
import '../domain/mini_window_geometry.dart';
import '../providers/mini_player_settings_provider.dart';

/// 小窗字幕：字号以 [preferredFontSize] 为上限，取能在 [maxHeight] 内完整显示的最大值，
/// 最小字号仍放不下时可滚动。
///
/// 高度上限由调用方给出而不取实际空间，控制按钮显隐时字号因此不会跳动。
class MiniPlayerSubtitle extends ConsumerWidget {
  const MiniPlayerSubtitle({
    super.key,
    required this.text,
    required this.preferredFontSize,
    required this.maxHeight,
    this.isFixedSize = false,
    this.isPlaceholder = false,
    this.isOverVideo = false,
  });

  static const _baseFontSize = 16.0;
  static const _fontSizeStep = 2.0;
  static const _placeholderScale = 13 / 16;

  static const _videoBaseFontSize = 14.0;
  static const _videoMaximumFontSize = 28.0;

  /// 随小窗缩放的目标字号，缩放比取宽高中放大较少的一边。
  ///
  /// 纯字幕布局以字幕为主体，从 16 起等比放大；画面上的字幕是辅助信息，按缩放比的
  /// 平方根放大并设较低上限，避免遮挡画面。
  static double fontSizeFor(
    Size windowSize, {
    required MiniWindowLayout layout,
  }) {
    final scale = math.min(
      windowSize.width / layout.defaultSize.width,
      windowSize.height / layout.defaultSize.height,
    );
    final isOverVideo = layout == MiniWindowLayout.video;
    final fontSize = isOverVideo
        ? _videoBaseFontSize * math.sqrt(scale)
        : _baseFontSize * scale;
    return fontSize.clamp(
      MiniPlayerSettings.minimumSubtitleFontSize,
      isOverVideo
          ? _videoMaximumFontSize
          : MiniPlayerSettings.maximumSubtitleFontSize,
    );
  }

  final String text;
  final double preferredFontSize;

  /// 用户指定了字号时不再为放下内容而缩小。
  final bool isFixedSize;
  final double maxHeight;

  /// 是否为材料名、提示等非字幕内容，用弱化样式显示。
  final bool isPlaceholder;

  /// 是否叠在画面上；加深色底保证在任意画面上可读。
  final bool isOverVideo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final prefs = ref.watch(subtitleTextPrefsProvider);
    final presetColor = ref
        .watch(
          miniPlayerSettingsProvider.select(
            (settings) => settings.subtitleColor,
          ),
        )
        .resolve(isOverVideo ? Brightness.dark : colorScheme.brightness);
    final baseStyle = DefaultTextStyle.of(context).style.copyWith(
      height: 1.35,
      // 不用纯黑或纯白，降低换句时的视觉跳动。
      // 占位文字不是字幕，不套用字幕颜色。
      color: presetColor != null && !isPlaceholder
          ? presetColor
          : isOverVideo
          ? Colors.white.withValues(alpha: 0.9)
          : colorScheme.onSurface.withValues(alpha: isPlaceholder ? 0.6 : 0.8),
    );
    final styles = isPlaceholder
        ? [
            baseStyle.copyWith(
              fontSize: math.max(
                MiniPlayerSettings.minimumSubtitleFontSize,
                preferredFontSize * _placeholderScale,
              ),
            ),
          ]
        : isFixedSize
        ? [prefs.applyTo(baseStyle.copyWith(fontSize: preferredFontSize))]
        : [
            for (
              var size = preferredFontSize;
              size > MiniPlayerSettings.minimumSubtitleFontSize;
              size -= _fontSizeStep
            )
              prefs.applyTo(baseStyle.copyWith(fontSize: size)),
            prefs.applyTo(
              baseStyle.copyWith(
                fontSize: MiniPlayerSettings.minimumSubtitleFontSize,
              ),
            ),
          ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final style = styles.firstWhere(
          (style) => _fits(context, style, constraints.maxWidth),
          orElse: () => styles.last,
        );
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            // 换句后回到开头。
            key: ValueKey(text),
            child: Text(text, style: style, textAlign: TextAlign.center),
          ),
        );
      },
    );
  }

  bool _fits(BuildContext context, TextStyle style, double maxWidth) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: TextAlign.center,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout(maxWidth: maxWidth);
    final fits = painter.height <= maxHeight;
    painter.dispose();
    return fits;
  }
}
