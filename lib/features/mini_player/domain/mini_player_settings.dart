import 'dart:ui';

/// 小窗样式；[auto] 跟随应用主题。
enum MiniPlayerStyle { light, dark, auto }

/// 字幕颜色预设；[standard] 用样式自带的中性色。
///
/// 每种颜色分浅底、深底两档，保证在两种小窗样式和画面上都看得清。
enum MiniSubtitleColor {
  standard(null, null),
  yellow(Color(0xFF8D6200), Color(0xFFFFD54F)),
  green(Color(0xFF2E7D32), Color(0xFF81C784)),
  blue(Color(0xFF1565C0), Color(0xFF64B5F6)),
  orange(Color(0xFFBF4F00), Color(0xFFFFB074)),
  pink(Color(0xFFAD1457), Color(0xFFF48FB1));

  const MiniSubtitleColor(this._onLight, this._onDark);

  final Color? _onLight;
  final Color? _onDark;

  /// 指定明暗背景上使用的颜色；null 表示沿用中性色。
  Color? resolve(Brightness brightness) =>
      brightness == Brightness.dark ? _onDark : _onLight;
}

/// 小窗外观设置，只影响小窗，不改变主播放页的显示设置。
class MiniPlayerSettings {
  const MiniPlayerSettings({
    this.showsSubtitle = true,
    this.showsVideo = false,
    this.opacity = defaultOpacity,
    this.subtitleFontSize,
    this.style = MiniPlayerStyle.dark,
    this.subtitleColor = MiniSubtitleColor.standard,
  });

  /// 默认略微透明，减少对桌面其他内容的干扰。
  static const defaultOpacity = 0.8;

  /// 再低就难以找到窗口并调回来。
  static const minimumOpacity = 0.2;

  /// 字幕字号的可调范围，自适应字号也限制在此范围内。
  static const minimumSubtitleFontSize = 13.0;
  static const maximumSubtitleFontSize = 48.0;

  final bool showsSubtitle;

  /// 是否显示视频画面；播放音频时不起作用。
  final bool showsVideo;

  /// 小窗背景（含视频画面）的不透明度，范围 [minimumOpacity] 到 1；
  /// 字幕、按钮和设置浮窗不受影响。
  final double opacity;

  /// 用户指定的字幕字号；为 null 时随小窗尺寸自适应。
  final double? subtitleFontSize;

  final MiniPlayerStyle style;
  final MiniSubtitleColor subtitleColor;

  MiniPlayerSettings copyWith({
    bool? showsSubtitle,
    bool? showsVideo,
    double? opacity,
    // 用函数包装，以便区分“不修改”和“改回自适应”。
    double? Function()? subtitleFontSize,
    MiniPlayerStyle? style,
    MiniSubtitleColor? subtitleColor,
  }) => MiniPlayerSettings(
    showsSubtitle: showsSubtitle ?? this.showsSubtitle,
    showsVideo: showsVideo ?? this.showsVideo,
    opacity: opacity ?? this.opacity,
    subtitleFontSize: subtitleFontSize == null
        ? this.subtitleFontSize
        : subtitleFontSize(),
    style: style ?? this.style,
    subtitleColor: subtitleColor ?? this.subtitleColor,
  );
}
