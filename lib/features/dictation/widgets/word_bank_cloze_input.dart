/// 选词填空的作答界面。
library;

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../domain/dictation_attempt.dart';
import 'cloze_sentence.dart';

/// 点候选词填入当前空位；点空位可改填该处，已填的词会退回候选。
class WordBankClozeInput extends StatelessWidget {
  const WordBankClozeInput({
    super.key,
    required this.attempt,
    required this.style,
    required this.onOptionSelected,
    required this.onBlankSelected,
  });

  final WordBankClozeAttempt attempt;
  final TextStyle style;
  final ValueChanged<int> onOptionSelected;
  final ValueChanged<int> onBlankSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClozeSentence(
          exercise: attempt.exercise,
          style: style,
          blankBuilder: (context, index) => _BlankSlot(
            index: index,
            answer: attempt.answerAt(index),
            isActive: index == attempt.activeBlank,
            style: style,
            onTap: () => onBlankSelected(index),
          ),
        ),
        const SizedBox(height: AppSpacing.l),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: AppSpacing.s,
          runSpacing: AppSpacing.s,
          children: [
            for (final (index, option) in attempt.options.indexed)
              // 已使用的候选词保留位置，避免其余候选词移位造成误点。
              OutlinedButton(
                key: ValueKey('dictation-option-$index'),
                onPressed: !attempt.isOptionUsed(index)
                    ? () => onOptionSelected(index)
                    : null,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  textStyle: style.copyWith(height: 1.2),
                ),
                child: Text(option),
              ),
          ],
        ),
      ],
    );
  }
}

class _BlankSlot extends StatelessWidget {
  const _BlankSlot({
    required this.index,
    required this.answer,
    required this.isActive,
    required this.style,
    required this.onTap,
  });

  final int index;
  final String answer;

  /// 是否为下一个候选词会填入的空位。
  final bool isActive;
  final TextStyle style;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final borderRadius = BorderRadius.circular(8);
    return Semantics(
      label: l10n.dictationBlankLabel(index + 1),
      button: true,
      selected: isActive,
      child: Material(
        color: colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: borderRadius,
          side: BorderSide(
            color: isActive ? colorScheme.primary : colorScheme.outlineVariant,
            width: isActive ? 2 : 1,
          ),
        ),
        child: InkWell(
          key: ValueKey('dictation-slot-$index'),
          borderRadius: borderRadius,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 64, minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  answer,
                  style: style.copyWith(
                    height: 1.2,
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w600,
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
