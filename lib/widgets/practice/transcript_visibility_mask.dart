import 'dart:ui';

import 'package:flutter/material.dart';

/// 隐藏字幕时用毛玻璃遮住内容，保留原有布局。
class TranscriptVisibilityMask extends StatelessWidget {
  const TranscriptVisibilityMask({
    super.key,
    required this.showTranscript,
    required this.child,
    this.blurSigma = 5,
  });

  final bool showTranscript;
  final Widget child;

  /// 模糊强度；盲听时需要更强，避免从轮廓猜出单词。
  final double blurSigma;

  @override
  Widget build(BuildContext context) {
    if (showTranscript) return child;
    return Stack(
      children: [
        child,
        Positioned.fill(
          child: IgnorePointer(
            child: ClipRRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
                child: Container(
                  color: Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: 0.05),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
