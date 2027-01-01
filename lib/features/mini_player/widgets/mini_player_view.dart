import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/media_playback_state.dart';
import '../../../providers/media_playback/media_playback_provider.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/player_hotkey_scope.dart';
import '../../../widgets/study/study_activity_detector.dart';
import '../domain/mini_player_settings.dart';
import '../domain/mini_window_geometry.dart';
import '../providers/mini_player_provider.dart';
import '../providers/mini_player_settings_provider.dart';
import 'mini_player_controls.dart';
import 'mini_player_header.dart';
import 'mini_player_loop_panel.dart';
import 'mini_player_orb.dart';
import 'mini_player_resize_handles.dart';
import 'mini_player_settings_panel.dart';
import 'mini_player_subtitle.dart';
import 'mini_player_video.dart';

/// 小窗需要的播放信息；不含播放进度，避免每次进度更新都重建界面。
typedef _MiniPlaybackInfo = ({
  bool isPlaying,
  bool hasSentences,
  bool canGoPrevious,
  bool canGoNext,
  bool hasVideo,
  int? sentenceNumber,
  int sentenceCount,
  bool loopWhole,
  bool loopSentence,
  String? sentenceText,
  String mediaName,
});

_MiniPlaybackInfo _selectPlaybackInfo(MediaPlaybackState state) {
  final position = state.currentPlayablePosition;
  return (
    isPlaying: state.isPlaying,
    hasSentences: state.hasSentences,
    // 没有字幕时上一句 / 下一句是快退 / 快进，始终可用。
    canGoPrevious: !state.hasSentences || !state.isFirstSentence,
    canGoNext: !state.hasSentences || !state.isLastSentence,
    hasVideo: state.audioItem?.isVideo ?? false,
    // 仅看收藏时按收藏列表计数，与上一句 / 下一句的范围一致。
    sentenceNumber: position == null ? null : position + 1,
    sentenceCount: state.playableSentences.length,
    loopWhole: state.settings.loopWhole,
    loopSentence: state.settings.loopSentence,
    sentenceText: position == null
        ? null
        : state.playableSentences[position].text,
    mediaName: state.audioItem?.name ?? '',
  );
}

/// 迷你小窗界面，空白处可拖动窗口。
///
/// 为了不抢夺注意力，平时只显示字幕、画面或圆球；鼠标移入、触摸或使用键盘时才显示
/// 控制按钮。设置和循环设置以浮窗形式显示在小窗旁边，改动的效果可以直接看到。
class MiniPlayerView extends ConsumerStatefulWidget {
  const MiniPlayerView({super.key});

  @override
  ConsumerState<MiniPlayerView> createState() => _MiniPlayerViewState();
}

class _MiniPlayerViewState extends ConsumerState<MiniPlayerView> {
  static const _fadeDuration = Duration(milliseconds: 150);

  /// 触摸和键盘没有“移出”，操作后保留控制按钮的时长。
  static const _revealDuration = Duration(seconds: 3);

  /// 鼠标移出后稍等再收起，避免擦过边缘时闪动。
  static const _hideDelay = Duration(milliseconds: 300);

  /// 收起会改变窗口大小、让按钮整个消失，多留一会，避免正要点击时突然没了。
  static const _collapseDelay = Duration(seconds: 2);
  static const _controlsBottom = AppSpacing.xs;
  static const _videoSubtitleMinHeight = 60.0;
  static const _videoSubtitleHeightRatio = 0.3;
  static const _cornerRadius = 12.0;

  /// 深色样式与画面上的控件共用；画面上固定深色，不随小窗样式变化。
  static final _darkTheme = AppTheme.dark();
  static final _lightTheme = AppTheme.light();

  /// 小窗样式对应的主题，浮窗和内容共用。
  ThemeData _styleTheme() => switch (ref.watch(
    miniPlayerSettingsProvider.select((settings) => settings.style),
  )) {
    MiniPlayerStyle.light => _lightTheme,
    MiniPlayerStyle.dark => _darkTheme,
    MiniPlayerStyle.auto => Theme.of(context),
  };

  late final AppLifecycleListener _lifecycle;
  late final MiniPlayer _miniPlayer;
  bool _isActive = false;
  bool _isHovered = false;
  MiniPanel? _panel;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _miniPlayer = ref.read(miniPlayerProvider.notifier);
    // 点击其他应用时收起设置浮窗。
    _lifecycle = AppLifecycleListener(onInactive: () => _setPanel(null));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _hideTimer?.cancel();
    super.dispose();
  }

  void _setActive(bool isActive) {
    if (_isActive == isActive) return;
    setState(() => _isActive = isActive);
    _miniPlayer.setActive(isActive);
  }

  void _handleHover(bool isHovered) {
    _isHovered = isHovered;
    if (isHovered) {
      _hideTimer?.cancel();
      _setActive(true);
    } else {
      _hideAfter(_shrinksWhenIdle ? _collapseDelay : _hideDelay);
    }
  }

  /// 没有画面时，收起控制按钮会改变窗口大小：缩到只剩字幕或圆球。
  bool get _shrinksWhenIdle =>
      ref.read(miniPlayerProvider).frame?.layout != MiniWindowLayout.video;

  void _revealTemporarily() {
    _setActive(true);
    if (!_isHovered) _hideAfter(_revealDuration);
  }

  void _hideAfter(Duration delay) {
    _hideTimer?.cancel();
    _hideTimer = Timer(delay, () => _setActive(false));
  }

  void _setPanel(MiniPanel? panel) {
    if (_panel == panel) return;
    setState(() => _panel = panel);
    // 鼠标在浮窗上时已算移出小窗，关闭后不能立即收成圆球。须先于通知窗口调整。
    if (panel == null && !_isHovered && _shrinksWhenIdle) {
      _setActive(true);
      _hideAfter(_collapseDelay);
    }
    _miniPlayer.setPanel(panel);
  }

  /// 再次点击当前浮窗的按钮时关闭，否则切换到该浮窗。
  void _togglePanel(MiniPanel panel) =>
      _setPanel(_panel == panel ? null : panel);

  /// 处理播放快捷键之外的按键：Esc 关闭浮窗，Tab 等按键让控制按钮可见。
  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (_panel != null && event.logicalKey == LogicalKeyboardKey.escape) {
      _setPanel(null);
      return KeyEventResult.handled;
    }
    _revealTemporarily();
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final frame = ref.watch(miniPlayerProvider.select((state) => state.frame));
    if (frame == null) return const SizedBox.shrink();

    final info = ref.watch(mediaPlaybackProvider.select(_selectPlaybackInfo));
    final playback = ref.read(mediaPlaybackProvider.notifier);

    void togglePlayback() =>
        unawaited(info.isPlaying ? playback.pause() : playback.play());
    void goPrevious() => unawaited(playback.previousSentence());
    void goNext() => unawaited(playback.nextSentence());

    return StudyActivityDetector(
      onActivity: playback.markStudyActivity,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _handleKey,
        child: LearningHotkeyScope(
          onPlayPause: togglePlayback,
          onPrevious: goPrevious,
          onNext: goNext,
          child: MouseRegion(
            onEnter: (_) => _handleHover(true),
            onExit: (_) => _handleHover(false),
            child: Listener(
              onPointerDown: (event) {
                if (event.kind != PointerDeviceKind.mouse) _revealTemporarily();
              },
              child: _buildWindow(
                frame,
                info,
                MiniPlayerControls(
                  isPlaying: info.isPlaying,
                  hasSentences: info.hasSentences,
                  showsSettings: _panel == MiniPanel.settings,
                  showsLoopPanel: _panel == MiniPanel.loop,
                  loopWhole: info.loopWhole,
                  loopSentence: info.loopSentence,
                  onPlayPause: togglePlayback,
                  onPrevious: info.canGoPrevious ? goPrevious : null,
                  onNext: info.canGoNext ? goNext : null,
                  onToggleSettings: () => _togglePanel(MiniPanel.settings),
                  onToggleLoopPanel: () => _togglePanel(MiniPanel.loop),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 在透明窗口中摆放小窗内容和浮窗。
  Widget _buildWindow(
    MiniWindowFrame frame,
    _MiniPlaybackInfo info,
    Widget controls,
  ) {
    // 调整窗口途中按目标尺寸摆放，避免内容被压缩。
    final fixedSize = frame.isSettled ? null : frame.windowSize;
    return Padding(
      padding: frame.hidden,
      child: OverflowBox(
        alignment: frame.anchor,
        minWidth: fixedSize?.width,
        maxWidth: fixedSize?.width,
        minHeight: fixedSize?.height,
        maxHeight: fixedSize?.height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: frame.insets,
              child: _buildContent(frame, info, controls),
            ),
            if (frame.panel case final panel?) _buildPanel(frame, panel, info),
          ],
        ),
      ),
    );
  }

  /// 浮窗放在预留区域中靠近内容的一侧，高度随内容增减。
  Widget _buildPanel(
    MiniWindowFrame frame,
    MiniPanel panel,
    _MiniPlaybackInfo info,
  ) {
    final isBelow = frame.isPanelBelow;
    final theme = _styleTheme();
    // 到位后用户可能缩放过小窗，自适应字号按当前内容尺寸计算。
    final contentSize = frame.isSettled
        ? (frame.hidden + frame.insets + frame.chrome).deflateSize(
            MediaQuery.sizeOf(context),
          )
        : frame.contentSize;
    return Positioned(
      left: 0,
      right: 0,
      top: isBelow ? null : 0,
      bottom: isBelow ? 0 : null,
      height: frame.insets.vertical - miniPanelGap,
      child: Align(
        alignment: isBelow ? Alignment.topCenter : Alignment.bottomCenter,
        child: SizedBox(
          width: miniPanelWidth,
          child: Theme(
            data: theme,
            child: switch (panel) {
              MiniPanel.settings => MiniPlayerSettingsPanel(
                hasVideo: info.hasVideo,
                autoFontSize: MiniPlayerSubtitle.fontSizeFor(
                  contentSize,
                  layout: frame.layout,
                ),
                subtitleBrightness: frame.layout == MiniWindowLayout.video
                    ? Brightness.dark
                    : theme.brightness,
              ),
              MiniPanel.loop => const MiniPlayerLoopPanel(),
            },
          ),
        ),
      ),
    );
  }

  Widget _buildContent(
    MiniWindowFrame frame,
    _MiniPlaybackInfo info,
    Widget controls,
  ) {
    final layout = frame.layout;
    final header = MiniPlayerHeader(
      sentenceNumber: info.sentenceNumber,
      sentenceCount: info.sentenceCount,
      onRestore: () => unawaited(_miniPlayer.close()),
    );
    final opacity = ref.watch(
      miniPlayerSettingsProvider.select((settings) => settings.opacity),
    );
    final isVideo = layout == MiniWindowLayout.video;
    final styleTheme = _styleTheme();
    final theme = isVideo ? _darkTheme : styleTheme;
    final borderRadius = switch (layout) {
      MiniWindowLayout.compact ||
      MiniWindowLayout.video ||
      MiniWindowLayout.controls => _cornerRadius,
      MiniWindowLayout.orb => layout.defaultSize.height / 2,
    };
    return Theme(
      data: theme,
      child: Material(
        key: const ValueKey('mini-player-view'),
        // 透明度只作用于背景，文字和图标保持清晰。视频布局由画面层充当背景。
        color: isVideo
            ? Colors.transparent
            : theme.colorScheme.surface.withValues(alpha: opacity),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadius),
          side: BorderSide(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.1),
          ),
        ),
        child: MiniPlayerResizeHandles(
          // 控制条的高度由窗口的尺寸限制固定。
          isEnabled: layout != MiniWindowLayout.orb,
          onResizeStart: (edge) => unawaited(_miniPlayer.startResizing(edge)),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            // 排除触控板：双指滑动用于滚动长字幕，不应拖动窗口。
            supportedDevices: const {
              PointerDeviceKind.mouse,
              PointerDeviceKind.touch,
              PointerDeviceKind.stylus,
            },
            onPanStart: (_) => unawaited(_miniPlayer.startDragging()),
            child: switch (layout) {
              MiniWindowLayout.orb => MiniPlayerOrb(
                onActivate: _revealTemporarily,
              ),
              MiniWindowLayout.controls => Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  SizedBox(height: MiniPlayerHeader.height, child: header),
                  controls,
                ],
              ),
              MiniWindowLayout.compact || MiniWindowLayout.video => _buildMedia(
                info,
                chrome: frame.chrome,
                showsVideo: isVideo,
                backgroundOpacity: opacity,
                header: header,
                controls: controls,
              ),
            },
          ),
        ),
      ),
    );
  }

  Widget _buildMedia(
    _MiniPlaybackInfo info, {
    required bool showsVideo,
    required EdgeInsets chrome,
    required double backgroundOpacity,
    required Widget header,
    required Widget controls,
  }) {
    // 纯字幕布局等窗口扩展出位置后才显示按钮，平时按钮不能挡住字幕或响应点击。
    final showsControls = showsVideo
        ? _isActive || _panel != null
        : chrome != EdgeInsets.zero;
    final isInteractive = showsVideo || showsControls;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _fadeDuration;
    return LayoutBuilder(
      builder: (context, constraints) {
        // 画面布局的按钮盖在画面上，字幕须让出位置；纯字幕布局的按钮在扩展部分。
        final contentHeight = showsVideo
            ? constraints.maxHeight - miniControlsExtent - miniHeaderHeight
            // 系统可能把窗口限制得比预期矮。
            : math.max(
                0.0,
                constraints.maxHeight - chrome.vertical - AppSpacing.xs * 2,
              );
        final fontSize = MiniPlayerSubtitle.fontSizeFor(
          showsVideo
              ? constraints.biggest
              : chrome.deflateSize(constraints.biggest),
          layout: showsVideo
              ? MiniWindowLayout.video
              : MiniWindowLayout.compact,
        );
        // 纯字幕布局收起后按钮的位置就是字幕，淡出会叠在字幕上。
        final chromeDuration = showsVideo || showsControls
            ? duration
            : Duration.zero;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (showsVideo)
              Opacity(
                opacity: backgroundOpacity,
                child: const MiniPlayerVideo(),
              ),
            if (showsVideo)
              // 上下压暗，保证任意画面上的按钮都看得清，又不影响查看画面。
              IgnorePointer(
                child: AnimatedOpacity(
                  opacity: showsControls ? 1 : 0,
                  duration: duration,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.6),
                          Colors.black.withValues(alpha: 0),
                          Colors.black.withValues(alpha: 0),
                          Colors.black.withValues(alpha: 0.75),
                        ],
                        stops: const [0, 0.3, 0.5, 1],
                      ),
                    ),
                  ),
                ),
              ),
            AnimatedPadding(
              // 窗口扩展是一步完成的，纯字幕布局的留白必须同步，字幕才不会移动。
              duration: showsVideo ? duration : Duration.zero,
              curve: Curves.easeOut,
              padding: EdgeInsets.fromLTRB(
                AppSpacing.m,
                showsVideo
                    ? (showsControls ? miniHeaderHeight : AppSpacing.xs)
                    : chrome.top + AppSpacing.xs,
                AppSpacing.m,
                showsVideo
                    ? (showsControls ? miniControlsExtent : AppSpacing.xs)
                    : chrome.bottom + AppSpacing.xs,
              ),
              child: Align(
                alignment: showsVideo
                    ? Alignment.bottomCenter
                    : Alignment.center,
                child: _buildSubtitle(
                  info,
                  showsVideo: showsVideo,
                  fontSize: fontSize,
                  // 限制画面字幕占用的高度，小窗口保底能放下两行。
                  maxHeight: showsVideo
                      ? math.min(
                          contentHeight,
                          math.max(
                            _videoSubtitleMinHeight,
                            constraints.maxHeight * _videoSubtitleHeightRatio,
                          ),
                        )
                      : contentHeight,
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: MiniPlayerHeader.height,
              child: AnimatedOpacity(
                key: const ValueKey('mini-player-header'),
                opacity: showsControls ? 1 : 0,
                duration: chromeDuration,
                alwaysIncludeSemantics: true,
                child: IgnorePointer(ignoring: !isInteractive, child: header),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: _controlsBottom,
              height: MiniPlayerControls.height,
              child: AnimatedOpacity(
                key: const ValueKey('mini-player-controls'),
                opacity: showsControls ? 1 : 0,
                duration: chromeDuration,
                // 隐藏时仍可被读屏和键盘访问。
                alwaysIncludeSemantics: true,
                child: IgnorePointer(
                  ignoring: !isInteractive,
                  child: Center(child: controls),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSubtitle(
    _MiniPlaybackInfo info, {
    required bool showsVideo,
    required double fontSize,
    required double maxHeight,
  }) {
    final showsSubtitle = ref.watch(
      miniPlayerSettingsProvider.select((settings) => settings.showsSubtitle),
    );
    final manualFontSize = ref.watch(
      miniPlayerSettingsProvider.select(
        (settings) => settings.subtitleFontSize,
      ),
    );
    final sentenceText = showsSubtitle ? info.sentenceText : null;
    if (showsVideo) {
      if (sentenceText == null) return const SizedBox.shrink();
      return DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(AppSpacing.xs),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s),
          child: MiniPlayerSubtitle(
            text: sentenceText,
            preferredFontSize: manualFontSize ?? fontSize,
            isFixedSize: manualFontSize != null,
            maxHeight: maxHeight,
            isOverVideo: true,
          ),
        ),
      );
    }
    // 没有字幕的材料显示名称，避免小窗空白。
    return MiniPlayerSubtitle(
      text: sentenceText ?? info.mediaName,
      preferredFontSize: manualFontSize ?? fontSize,
      isFixedSize: manualFontSize != null,
      maxHeight: maxHeight,
      isPlaceholder: sentenceText == null,
    );
  }
}
