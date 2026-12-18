/// 自动推进倒计时的小圆环，叠在即将被自动点击的按钮上。
library;

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/countdown_ring.dart';
import '../application/flashcard_auto_advance.dart';

/// 圆环随时间推进，中间显示剩余秒数；颜色跟随所在按钮的文字色。
///
/// 以倒计时 id 作为 key：重播后重新开始的倒计时总时长不变，也要从头绘制。
class FlashcardAutoAdvanceCountdownRing extends StatelessWidget {
  const FlashcardAutoAdvanceCountdownRing({
    super.key,
    required this.countdown,
    required this.color,
    this.diameter = 22,
  });

  final FlashcardAutoAdvanceCountdown countdown;
  final Color color;
  final double diameter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: AppLocalizations.of(context)!.favoriteReviewAutoAdvanceCountdown,
      child: IgnorePointer(
        child: CountdownRing(
          key: ValueKey('auto-advance-countdown-${countdown.id}'),
          total: countdown.duration,
          isPaused: false,
          diameter: diameter,
          strokeWidth: 2,
          color: color,
          overlayBuilder: (context, seconds) => Text(
            '$seconds',
            key: const Key('flashcard-auto-advance-countdown-seconds'),
            textScaler: TextScaler.noScaling,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}
