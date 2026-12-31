/// 播放控制栏右侧的练习模式按钮。
library;

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/capsule_selector.dart';
import '../../../widgets/common/playback_controls.dart';
import '../domain/sentence_practice_mode.dart';
import 'sentence_practice_mode_hint.dart';
import 'sentence_practice_mode_labels.dart';

/// 按钮显示当前模式的图标，点击后弹出模式菜单，交互与播放速度按钮一致。
class SentencePracticeModeButton extends StatelessWidget {
  const SentencePracticeModeButton({
    super.key,
    required this.mode,
    required this.onChanged,
  });

  /// 菜单要容纳图标与英文名称，比速度菜单宽。
  static const double _panelWidth = 200;

  final SentencePracticeMode mode;
  final ValueChanged<SentencePracticeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Semantics(
      identifier: 'practice-mode-button',
      child: CapsuleSelector<SentencePracticeMode>(
        value: mode,
        options: SentencePracticeMode.values,
        labelOf: (mode) => mode.label(l10n),
        iconOf: (mode) => mode.icon,
        onChanged: (selected) {
          showPracticeModeSwitchHint(
            context,
            previous: mode,
            selected: selected,
          );
          onChanged(selected);
        },
        size: PlaybackControls.controlButtonSize,
        panelWidth: _panelWidth,
        title: l10n.practiceModeTitle,
        dragHint: l10n.practiceModeDragHint,
      ),
    );
  }
}
