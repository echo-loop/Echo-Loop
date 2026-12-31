import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/audio_meta_line.dart' show formatAudioDuration;
import '../../english_level/widgets/choice_tile.dart';
import '../domain/assessment_question.dart';
import '../domain/assessment_state.dart';
import 'assessment_page.dart';
import 'option_letter.dart';

/// 答题界面，包括加载中与加载失败。不显示对错、等级和进度。
class QuestionView extends StatelessWidget {
  const QuestionView({
    super.key,
    required this.state,
    required this.positions,
    required this.onPlay,
    required this.onSelect,
    required this.onSubmit,
    required this.onRetry,
  });

  final AnsweringState state;

  /// 当前音频的播放位置。
  final Stream<Duration> positions;
  final VoidCallback onPlay;
  final ValueChanged<int> onSelect;
  final VoidCallback onSubmit;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final question = state.question;
    final Widget content;
    if (state.hasLoadError) {
      content = _LoadError(onRetry: onRetry);
    } else if (question == null) {
      content = Center(
        child: CircularProgressIndicator(
          semanticsLabel: l10n.levelAssessmentLoading,
        ),
      );
    } else {
      content = KeyedSubtree(
        // 听完第一遍后，由专注听音频的画面切换到答题画面。
        key: ValueKey((question.id, state.canAnswer)),
        child: state.canAnswer
            ? _buildQuestion(context, l10n, question)
            : _ListeningStage(
                state: state,
                duration: question.duration,
                positions: positions,
                onPlay: onPlay,
              ),
      );
    }
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      // 默认的过渡组件以内容的 key 为 key。重试后很快加载成功时，失败提示和
      // 加载中都在淡出，且都没有 key，会因重复而报错。这里由 AnimatedSwitcher
      // 自行编号。
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      child: content,
    );
  }

  Widget _buildQuestion(
    BuildContext context,
    AppLocalizations l10n,
    AssessmentQuestion question,
  ) {
    final theme = Theme.of(context);
    final unsureColor = AppTheme.assessmentUnsureColor(theme.brightness);
    return AssessmentPage(
      actions: [
        FilledButton(
          onPressed: state.selectedOption == null ? null : onSubmit,
          child: Text(l10n.levelAssessmentNext),
        ),
      ],
      children: [
        _CompactPlayer(
          state: state,
          duration: question.duration,
          positions: positions,
          onPlay: onPlay,
        ),
        const SizedBox(height: AppSpacing.l),
        Semantics(
          header: true,
          child: Text(
            question.text,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.m),
        for (final (index, option) in question.options.indexed)
          ChoiceTile(
            leading: OptionLetter(
              index: index,
              isSelected: state.selectedOption == index,
            ),
            label: option,
            isSelected: state.selectedOption == index,
            onTap: () => onSelect(index),
          ),
        ChoiceTile(
          leading: Icon(Icons.help_outline_rounded, color: unsureColor),
          accentColor: unsureColor,
          label: l10n.levelAssessmentUnsure,
          isSelected: state.selectedOption == AnsweringState.unsureOption,
          onTap: () => onSelect(AnsweringState.unsureOption),
        ),
      ],
    );
  }
}

/// 听第一遍时的画面：只有播放控制，不透露题目内容。
class _ListeningStage extends StatelessWidget {
  const _ListeningStage({
    required this.state,
    required this.duration,
    required this.positions,
    required this.onPlay,
  });

  final AnsweringState state;
  final Duration duration;
  final Stream<Duration> positions;
  final VoidCallback onPlay;

  static const _maxProgressWidth = 260.0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.l),
          child: Column(
            children: [
              _PulsingHalo(
                isActive: state.isPlaying,
                child: _PlayButton(state: state, size: 104, onPlay: onPlay),
              ),
              const SizedBox(height: AppSpacing.l),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.textScalerOf(context)
                      .scale(_maxProgressWidth),
                ),
                child: _PlaybackProgress(
                  state: state,
                  duration: duration,
                  positions: positions,
                ),
              ),
              const SizedBox(height: AppSpacing.l),
              _PlaybackStatus(
                state: state,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                l10n.levelAssessmentListenFirst,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 显示题目后，收到顶部的播放控制。
class _CompactPlayer extends StatelessWidget {
  const _CompactPlayer({
    required this.state,
    required this.duration,
    required this.positions,
    required this.onPlay,
  });

  final AnsweringState state;
  final Duration duration;
  final Stream<Duration> positions;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.m),
      child: Row(
        children: [
          _PlayButton(state: state, size: 52, onPlay: onPlay),
          const SizedBox(width: AppSpacing.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _PlaybackStatus(
                  state: state,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.s),
                _PlaybackProgress(
                  state: state,
                  duration: duration,
                  positions: positions,
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.state,
    required this.size,
    required this.onPlay,
  });

  final AnsweringState state;
  final double size;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: size,
      child: IconButton.filled(
        onPressed: state.canPlay ? onPlay : null,
        tooltip: AppLocalizations.of(context)!.levelAssessmentPlay,
        iconSize: size / 2,
        // 播放中仍用主色，与次数用完后的停用状态区分。
        style: IconButton.styleFrom(
          padding: EdgeInsets.zero,
          backgroundColor: colors.primary,
          foregroundColor: colors.onPrimary,
          disabledBackgroundColor: state.isPlaying ? colors.primary : null,
          disabledForegroundColor: state.isPlaying ? colors.onPrimary : null,
        ),
        icon: Icon(
          state.isPlaying
              ? Icons.graphic_eq_rounded
              : state.remainingPlays == AnsweringState.maxPlays
              ? Icons.play_arrow_rounded
              : Icons.replay_rounded,
        ),
      ),
    );
  }
}

/// 播放按钮外的两层光晕，播放时缓慢起伏；系统要求减少动画时保持静止。
class _PulsingHalo extends StatefulWidget {
  const _PulsingHalo({required this.isActive, required this.child});

  final bool isActive;
  final Widget child;

  @override
  State<_PulsingHalo> createState() => _PulsingHaloState();
}

class _PulsingHaloState extends State<_PulsingHalo>
    with SingleTickerProviderStateMixin {
  static const _size = 184.0;

  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeInOut,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(_PulsingHalo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive) _update();
  }

  void _update() {
    if (widget.isActive && !MediaQuery.disableAnimationsOf(context)) {
      _controller.repeat(reverse: true);
    } else {
      _controller.reset();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    Widget ring(double begin, double end, double alpha) => ScaleTransition(
      scale: Tween(begin: begin, end: end).animate(_curve),
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color.withValues(alpha: alpha),
        ),
        child: const SizedBox.square(dimension: _size),
      ),
    );
    return SizedBox.square(
      dimension: _size,
      child: Stack(
        alignment: Alignment.center,
        children: [ring(0.86, 1, 0.08), ring(0.71, 0.8, 0.12), widget.child],
      ),
    );
  }
}

/// 剩余次数、正在播放或播放失败。
class _PlaybackStatus extends StatelessWidget {
  const _PlaybackStatus({required this.state, this.style, this.textAlign});

  final AnsweringState state;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Semantics(
      liveRegion: true,
      child: Text(
        state.hasPlaybackError
            ? l10n.levelAssessmentPlaybackFailed
            : state.isPlaying
            ? l10n.levelAssessmentPlaying
            : state.remainingPlays == 0
            ? l10n.levelAssessmentPlaysUsed
            : l10n.levelAssessmentPlaysLeft(state.remainingPlays),
        textAlign: textAlign,
        style: state.hasPlaybackError
            ? style?.copyWith(color: Theme.of(context).colorScheme.error)
            : style,
      ),
    );
  }
}

/// 播放进度与音频时长，不可拖动。
class _PlaybackProgress extends StatelessWidget {
  const _PlaybackProgress({
    required this.state,
    required this.duration,
    required this.positions,
  });

  final AnsweringState state;
  final Duration duration;
  final Stream<Duration> positions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return StreamBuilder<Duration>(
      // 每次开始或结束播放都重新计时，不残留上一遍的位置。
      key: ValueKey(state.isPlaying),
      stream: state.isPlaying ? positions : null,
      initialData: Duration.zero,
      builder: (context, snapshot) {
        final position = snapshot.data ?? Duration.zero;
        final elapsed = position > duration ? duration : position;
        return Column(
          children: [
            ExcludeSemantics(
              child: LinearProgressIndicator(
                value: elapsed.inMilliseconds / duration.inMilliseconds,
                minHeight: 4,
                borderRadius: BorderRadius.circular(2),
                color: colors.primary,
                backgroundColor: AppTheme.progressTrackColor(theme.brightness),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              // 超大字号放不下时换行。
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [
                  // 播放中持续变化，不朗读，以免干扰听音频。
                  ExcludeSemantics(child: Text(_format(elapsed), style: style)),
                  Text(_format(duration), style: style),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  static String _format(Duration value) =>
      formatAudioDuration((value.inMilliseconds / 1000).round());
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_rounded,
              size: 48,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: AppSpacing.m),
            Text(
              l10n.levelAssessmentLoadFailed,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: AppSpacing.m),
            FilledButton(onPressed: onRetry, child: Text(l10n.retry)),
          ],
        ),
      ),
    );
  }
}
