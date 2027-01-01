import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../models/repeat_count_options.dart';
import '../../../providers/media_playback/media_playback_provider.dart';
import 'mini_player_panel_parts.dart';

/// 小窗旁的循环设置浮窗。
///
/// 与主页面的循环浮层读写同一份播放设置，界面按小窗风格单独实现。
class MiniPlayerLoopPanel extends ConsumerWidget {
  const MiniPlayerLoopPanel({super.key});

  static const _maximumIntervalSeconds = 10;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final (settings, hasSentences) = ref.watch(
      mediaPlaybackProvider.select(
        (state) => (state.settings, state.hasSentences),
      ),
    );
    final update = ref.read(mediaPlaybackProvider.notifier).updateSettings;

    /// 一组循环：开关，开启后显示次数与间隔。
    List<Widget> section({
      required String name,
      required String title,
      required bool isEnabled,
      required int count,
      required Duration interval,
      required ValueChanged<bool> onEnabledChanged,
      required ValueChanged<int> onCountChanged,
      required ValueChanged<Duration> onIntervalChanged,
    }) => [
      MiniPanelToggle(
        key: ValueKey('mini-player-toggle-loop-$name'),
        label: title,
        isSelected: isEnabled,
        onChanged: onEnabledChanged,
      ),
      if (isEnabled) ...[
        // 滑块按选项下标取值；0 表示无限，位于选项末尾。
        MiniPanelSliderRow(
          sliderKey: ValueKey('mini-player-loop-$name-count'),
          label: l10n.repeatCount,
          min: 0,
          max: kRepeatCountOptions.length - 1,
          divisions: kRepeatCountOptions.length - 1,
          value: kRepeatCountOptions
              .indexOf(count)
              .clamp(0, kRepeatCountOptions.length - 1)
              .toDouble(),
          valueLabel: (value) {
            final option = kRepeatCountOptions[value.round()];
            return option == 0 ? '∞' : l10n.loopCountValue(option);
          },
          onChanged: (value) =>
              onCountChanged(kRepeatCountOptions[value.round()]),
        ),
        MiniPanelSliderRow(
          sliderKey: ValueKey('mini-player-loop-$name-interval'),
          label: l10n.intervalTime,
          min: 0,
          max: _maximumIntervalSeconds.toDouble(),
          divisions: _maximumIntervalSeconds,
          value: interval.inSeconds
              .clamp(0, _maximumIntervalSeconds)
              .toDouble(),
          valueLabel: (value) => l10n.loopIntervalValue(value.round()),
          onChanged: (value) =>
              onIntervalChanged(Duration(seconds: value.round())),
        ),
      ],
    ];

    return MiniPanelCard(
      key: const ValueKey('mini-player-loop-panel'),
      children: [
        ...section(
          name: 'whole',
          title: l10n.wholeTextLoop,
          isEnabled: settings.loopWhole,
          count: settings.wholeLoopCount,
          interval: settings.wholeInterval,
          onEnabledChanged: (value) =>
              update(settings.copyWith(loopWhole: value)),
          onCountChanged: (value) =>
              update(settings.copyWith(wholeLoopCount: value)),
          onIntervalChanged: (value) =>
              update(settings.copyWith(wholeInterval: value)),
        ),
        // 没有字幕时不提供单句循环。
        if (hasSentences)
          ...section(
            name: 'sentence',
            title: l10n.singleSentenceLoop,
            isEnabled: settings.loopSentence,
            count: settings.sentenceLoopCount,
            interval: settings.sentenceInterval,
            onEnabledChanged: (value) =>
                update(settings.copyWith(loopSentence: value)),
            onCountChanged: (value) =>
                update(settings.copyWith(sentenceLoopCount: value)),
            onIntervalChanged: (value) =>
                update(settings.copyWith(sentenceInterval: value)),
          ),
      ],
    );
  }
}
