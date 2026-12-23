/// 下载进度环
///
/// 弧长表示下载进度，同时整体持续旋转；进度长时间不变（大文件、慢网络）时，
/// 用户仍能看出下载正在进行。
library;

import 'package:flutter/material.dart';

class DownloadProgressRing extends StatefulWidget {
  const DownloadProgressRing({
    super.key,
    required this.progress,
    this.color,
    this.size = 14,
    this.strokeWidth = 2,
  });

  /// 下载进度（0~1）；null 或负数表示进度未知，显示不定态动画。
  final double? progress;

  /// 进度环颜色；默认使用主题主色。
  final Color? color;
  final double size;
  final double strokeWidth;

  @override
  State<DownloadProgressRing> createState() => _DownloadProgressRingState();
}

class _DownloadProgressRingState extends State<DownloadProgressRing>
    with SingleTickerProviderStateMixin {
  // 弧长过短或闭合成整圆时看不出旋转，故限制可见弧长的范围。
  static const double _minVisibleArc = 0.08;
  static const double _maxVisibleArc = 0.92;

  late final AnimationController _rotation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  bool get _hasKnownProgress {
    final progress = widget.progress;
    return progress != null && progress >= 0;
  }

  @override
  void initState() {
    super.initState();
    _syncRotation();
  }

  @override
  void didUpdateWidget(DownloadProgressRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncRotation();
  }

  /// 不定态由 Material 指示器自带动画，仅进度已知时才需要旋转。
  void _syncRotation() {
    if (_hasKnownProgress) {
      if (!_rotation.isAnimating) _rotation.repeat();
    } else {
      _rotation.stop();
    }
  }

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _hasKnownProgress
        ? widget.progress!.clamp(0.0, 1.0)
        : null;
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    return SizedBox.square(
      dimension: widget.size,
      child: RotationTransition(
        turns: _rotation,
        child: CircularProgressIndicator(
          value: progress?.clamp(_minVisibleArc, _maxVisibleArc),
          strokeWidth: widget.strokeWidth,
          color: color,
          backgroundColor: color.withValues(alpha: 0.2),
          // 读出真实进度，而非限制后的可见弧长。
          semanticsValue: progress == null
              ? null
              : '${(progress * 100).round()}%',
        ),
      ),
    );
  }
}
