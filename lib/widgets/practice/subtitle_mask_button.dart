/// 跟读页控制栏的字幕显示/遮蔽按钮。
library;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../common/playback_controls.dart';

/// 图标表示当前状态，提示文案表示点击后的动作。
class SubtitleMaskButton extends StatelessWidget {
  const SubtitleMaskButton({
    super.key,
    required this.isMasked,
    required this.onChanged,
  });

  final bool isMasked;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Tooltip(
      message: isMasked ? l10n.showTranscript : l10n.hideTranscript,
      child: PlaybackNavButton(
        icon: isMasked
            ? Icons.visibility_off_outlined
            : Icons.visibility_outlined,
        iconSize: 24,
        enabled: true,
        onTap: () => onChanged(!isMasked),
      ),
    );
  }
}
