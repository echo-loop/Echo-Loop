/// 单句听写练习视图：作答、检查、查看结果。
///
/// 与具体练习页面无关：作答保存在 [dictationSessionProvider]，播放、切句与讲解
/// 由使用方通过回调处理。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../providers/subtitle_text_prefs_provider.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/practice/practice_action_button.dart';
import '../../../widgets/practice/selectable_sentence_text.dart';
import '../domain/dictation_attempt.dart';
import '../providers/dictation_session_provider.dart';
import 'dictation_result_view.dart';
import 'english_keyboard.dart';
import 'typed_dictation_inputs.dart';
import 'word_bank_cloze_input.dart';

class DictationPracticeView extends ConsumerStatefulWidget {
  const DictationPracticeView({
    super.key,
    required this.sessionId,
    required this.exerciseKey,
    required this.isActive,
    required this.isLast,
    required this.lookupOrigin,
    required this.onAnswerChanged,
    required this.onChecked,
    required this.onNext,
    required this.onUnclear,
    this.onBeforeLookup,
  });

  /// 作答所属的练习会话，见 [dictationSessionProvider]。
  final String sessionId;

  final DictationExerciseKey exerciseKey;

  /// 是否为当前句；相邻句会被预先构建，但不应持有焦点。
  final bool isActive;

  /// 是否为最后一句，决定“下一句”还是“完成”。
  final bool isLast;

  /// 查看答案时点词查询的来源。
  final DictionaryLookupOrigin lookupOrigin;

  /// 作答内容变化。键盘输入不会产生触摸事件，使用方可据此记录用户仍在学习。
  final VoidCallback onAnswerChanged;

  final VoidCallback onChecked;
  final VoidCallback onNext;

  /// 听不懂，进入讲解。
  final VoidCallback onUnclear;

  final VoidCallback? onBeforeLookup;

  @override
  ConsumerState<DictationPracticeView> createState() =>
      _DictationPracticeViewState();
}

class _DictationPracticeViewState extends ConsumerState<DictationPracticeView> {
  static const double _contentMaxWidth = 840;

  /// 可用高度低于该值时使用紧凑间距。
  static const double _compactHeight = 320;

  /// 主按钮文字随作答状态变化，等宽可避免两个按钮左右跳动。
  static const double _actionMinWidth = 136;

  final FocusNode _nextButtonFocusNode = FocusNode(
    debugLabel: 'dictation-next',
  );

  DictationSessionNotifier get _session =>
      ref.read(dictationSessionProvider(widget.sessionId).notifier);

  @override
  void dispose() {
    _nextButtonFocusNode.dispose();
    super.dispose();
  }

  void _handleCheck() {
    _session.check(widget.exerciseKey);
    widget.onChecked();
    // 焦点移到“下一句”：收起键盘，回车可继续，页面快捷键也恢复可用。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nextButtonFocusNode.requestFocus();
    });
  }

  void _handleAnswerChanged(void Function() update) {
    update();
    widget.onAnswerChanged();
  }

  @override
  Widget build(BuildContext context) {
    final key = widget.exerciseKey;
    final attempt = ref.watch(
      dictationSessionProvider(widget.sessionId)
          .select((session) => session.attemptFor(key)),
    );
    final baseStyle =
        (Theme.of(context).textTheme.bodyLarge ?? const TextStyle(fontSize: 16))
            .copyWith(height: subtitleBodyLineHeight, letterSpacing: 0);
    final style = ref.watch(subtitleTextPrefsProvider).applyTo(baseStyle);

    return ExcludeFocus(
      excluding: !widget.isActive,
      child: LayoutBuilder(
        builder: (context, constraints) => Center(
          child: ConstrainedBox(
            // 宽屏下限制行宽，保持可读。
            constraints: const BoxConstraints(maxWidth: _contentMaxWidth),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 空间不足（键盘弹出、视频占高）时只滚动题目，按钮始终可见。
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.s),
                    child: attempt.isChecked
                        ? _buildResult(attempt, style, baseStyle)
                        : _buildInput(attempt, style),
                  ),
                ),
                // 高度紧张（键盘弹出、视频占高）时收紧间距，把空间留给题目。
                SizedBox(
                  height: constraints.maxHeight < _compactHeight
                      ? AppSpacing.s
                      : AppSpacing.l,
                ),
                _buildActions(attempt),
                const SizedBox(height: AppSpacing.s),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInput(DictationAttempt attempt, TextStyle style) {
    final key = widget.exerciseKey;
    return switch (attempt) {
      FullDictationAttempt() => EnglishInputScope(
        child: FullDictationInput(
          key: ValueKey(key),
          initialInput: attempt.input,
          style: style,
          isActive: widget.isActive,
          onChanged: (input) =>
              _handleAnswerChanged(() => _session.updateInput(key, input)),
          onSubmitted: _handleCheck,
        ),
      ),
      ClozeAttempt(exercise: final exercise) when exercise.blanks.isEmpty =>
        Text(
          AppLocalizations.of(context)!.dictationNoWords,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      TypedClozeAttempt() => EnglishInputScope(
        child: TypedClozeInput(
          key: ValueKey(key),
          initialAttempt: attempt,
          style: style,
          isActive: widget.isActive,
          onChanged: (index, answer) => _handleAnswerChanged(
            () => _session.updateBlank(key, index, answer),
          ),
          onSubmitted: _handleCheck,
        ),
      ),
      WordBankClozeAttempt() => WordBankClozeInput(
        attempt: attempt,
        style: style,
        onOptionSelected: (index) =>
            _handleAnswerChanged(() => _session.placeOption(key, index)),
        onBlankSelected: (index) =>
            _handleAnswerChanged(() => _session.selectBlank(key, index)),
      ),
    };
  }

  Widget _buildResult(
    DictationAttempt attempt,
    TextStyle style,
    TextStyle baseStyle,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ResultHeader(
          attempt: attempt,
          onRestart: () => _session.restart(widget.exerciseKey),
        ),
        const SizedBox(height: AppSpacing.s),
        DictationResultView(
          attempt: attempt,
          style: style,
          baseStyle: baseStyle,
          lookupOrigin: widget.lookupOrigin,
          onBeforeLookup: widget.onBeforeLookup,
        ),
      ],
    );
  }

  Widget _buildActions(DictationAttempt attempt) {
    final l10n = AppLocalizations.of(context)!;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: AppSpacing.m,
      runSpacing: AppSpacing.s,
      children: [
        PracticeActionButton(
          key: const ValueKey('dictation-unclear-button'),
          icon: Icons.question_mark,
          iconSize: 16,
          label: l10n.intensiveListenUnclear,
          minWidth: _actionMinWidth,
          onPressed: widget.onUnclear,
        ),
        if (attempt.isChecked)
          PracticeActionButton(
            key: const ValueKey('dictation-next-button'),
            icon: widget.isLast
                ? Icons.check_rounded
                : Icons.arrow_forward_rounded,
            label: widget.isLast ? l10n.done : l10n.nextSentence,
            isPrimary: true,
            minWidth: _actionMinWidth,
            focusNode: _nextButtonFocusNode,
            onPressed: widget.onNext,
          )
        else
          // 没有作答时检查等于直接看答案，按钮如实说明。
          PracticeActionButton(
            key: const ValueKey('dictation-check-button'),
            icon: attempt.isBlank
                ? Icons.visibility_outlined
                : Icons.spellcheck_rounded,
            label: attempt.isBlank
                ? l10n.dictationShowAnswer
                : l10n.dictationCheck,
            isPrimary: true,
            minWidth: _actionMinWidth,
            onPressed: _handleCheck,
          ),
      ],
    );
  }
}

/// 得分与重做入口。
class _ResultHeader extends StatelessWidget {
  const _ResultHeader({required this.attempt, required this.onRestart});

  final DictationAttempt attempt;
  final VoidCallback onRestart;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final hasWords = attempt.totalCount > 0;
    final isPerfect = hasWords && attempt.isPerfect;
    return Row(
      children: [
        Icon(
          isPerfect ? Icons.check_circle_rounded : Icons.fact_check_outlined,
          size: 20,
          color: isPerfect
              ? AppTheme.successColor
              : theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: AppSpacing.s),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(
              !hasWords
                  ? l10n.dictationNoWords
                  // 没有作答时是直接看答案，不显示得分。
                  : attempt.isBlank
                  ? l10n.dictationCorrectAnswer
                  : isPerfect
                  ? l10n.dictationAllCorrect
                  : l10n.dictationScore(
                      attempt.correctCount,
                      attempt.totalCount,
                    ),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        if (hasWords)
          TextButton.icon(
            key: const ValueKey('dictation-restart-button'),
            onPressed: onRestart,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: Text(l10n.dictationRestart),
          ),
      ],
    );
  }
}
