/// 录音按钮（共享组件）
///
/// 圆形按钮 + 话筒图标。录音中等待开口时话筒缓慢明暗变化；检测到人声时
/// 换成小幅起伏的声波条。动画只在按钮内部，避免分散跟读和复述的注意力。
/// 三种模式：idle（待录音）、recording（录音中）、disabled（禁用）。
///
/// **纯展示组件**：只接收 UI 数据和回调，不依赖任何 Provider 状态类型。
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 录音按钮模式
enum RecordingButtonMode {
  /// 待录音（蓝色麦克风，可点击）
  idle,

  /// 录音中（红色，动画随人声变化）
  recording,

  /// 禁用（灰显麦克风，不可点击）
  disabled,
}

const _buttonSize = 56.0;
const _iconSize = 28.0;

/// 录音按钮
class RecordingButton extends StatefulWidget {
  /// 显示模式
  final RecordingButtonMode mode;

  /// 此刻是否检测到人声，仅在录音中生效
  final bool isVoiceActive;

  /// 点击回调
  final VoidCallback onTap;

  const RecordingButton({
    super.key,
    required this.mode,
    this.isVoiceActive = false,
    required this.onTap,
  });

  @override
  State<RecordingButton> createState() => _RecordingButtonState();
}

class _RecordingButtonState extends State<RecordingButton>
    with SingleTickerProviderStateMixin {
  /// 一轮动画的时长；话筒明暗和声波条都在一轮内首尾相接。
  static const _cycleDuration = Duration(milliseconds: 2400);

  /// 等待开口时话筒最暗的不透明度
  static const _micMinOpacity = 0.35;

  late final AnimationController _controller;
  late final Animation<double> _micOpacity;
  bool _reduceMotion = false;

  bool get _isRecording => widget.mode == RecordingButtonMode.recording;
  bool get _showsVoice => _isRecording && widget.isVoiceActive;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _cycleDuration);
    // 幅度要能一眼看出仍在聆听，否则用户会以为录音卡住了。
    final fade = CurveTween(curve: Curves.easeInOut);
    _micOpacity = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 1, end: _micMinOpacity).chain(fade),
        weight: 1,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: _micMinOpacity, end: 1).chain(fade),
        weight: 1,
      ),
    ]).animate(_controller);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant RecordingButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode) _syncAnimation();
  }

  void _syncAnimation() {
    if (_isRecording && !_reduceMotion) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.reset();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDisabled = widget.mode == RecordingButtonMode.disabled;
    final bgColor = _isRecording ? colors.error : colors.primaryContainer;
    final iconColor = _isRecording ? colors.onError : colors.primary;

    return IgnorePointer(
      ignoring: isDisabled,
      child: Opacity(
        opacity: isDisabled ? 0.45 : 1.0,
        child: SizedBox.square(
          dimension: _buttonSize,
          child: Material(
            shape: const CircleBorder(),
            color: bgColor,
            elevation: _isRecording ? 4 : 1,
            shadowColor: bgColor.withValues(alpha: 0.4),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.onTap,
              customBorder: const CircleBorder(),
              child: Center(
                child: AnimatedSwitcher(
                  duration: _reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 160),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(scale: animation, child: child),
                  ),
                  child: _showsVoice
                      ? CustomPaint(
                          key: const ValueKey('recording-voice-bars'),
                          size: const Size.square(_iconSize),
                          painter: _VoiceBarsPainter(
                            animation: _controller,
                            color: iconColor,
                          ),
                        )
                      : FadeTransition(
                          key: const ValueKey('recording-mic'),
                          opacity: _micOpacity,
                          child: Icon(
                            Icons.mic_rounded,
                            size: _iconSize,
                            color: iconColor,
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 检测到人声时小幅起伏的声波条
class _VoiceBarsPainter extends CustomPainter {
  final Animation<double> animation;
  final Color color;

  _VoiceBarsPainter({required this.animation, required this.color})
    : super(repaint: animation);

  static const _barWidth = 3.0;
  static const _barGap = 2.5;

  /// 每根声波条的最大高度比例，中间高两侧低
  static const _peaks = [0.35, 0.55, 0.75, 0.55, 0.35];

  /// 每根声波条在一轮动画中的起伏次数；取整数才能首尾相接
  static const _cycles = [2, 3, 2, 3, 2];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final totalWidth =
        _peaks.length * _barWidth + (_peaks.length - 1) * _barGap;
    var left = (size.width - totalWidth) / 2;
    for (var i = 0; i < _peaks.length; i++) {
      final wave = math.sin(
        2 * math.pi * _cycles[i] * animation.value + i * 1.3,
      );
      final height = size.height * _peaks[i] * (0.8 + 0.2 * wave);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, (size.height - height) / 2, _barWidth, height),
          const Radius.circular(_barWidth / 2),
        ),
        paint,
      );
      left += _barWidth + _barGap;
    }
  }

  @override
  bool shouldRepaint(covariant _VoiceBarsPainter old) => old.color != color;
}
