import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../../english_level/domain/english_level.dart';
import '../../english_level/widgets/choice_tile.dart';
import '../../english_level/widgets/english_level_text.dart';
import 'assessment_page.dart';

/// 测评前的自评，用于决定从哪一级开始出题。
class SelfRatingView extends StatefulWidget {
  const SelfRatingView({
    super.key,
    required this.onStart,
    required this.onAccept,
  });

  /// 参数为 null 表示不确定。
  final ValueChanged<EnglishLevel?> onStart;

  /// 不测试，直接采用自评。
  final ValueChanged<EnglishLevel> onAccept;

  @override
  State<SelfRatingView> createState() => _SelfRatingViewState();
}

class _SelfRatingViewState extends State<SelfRatingView> {
  EnglishLevel? _rating;
  bool _isUnsure = false;

  void _select(EnglishLevel? rating) => setState(() {
    _rating = rating;
    _isUnsure = rating == null;
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return AssessmentPage(
      actions: switch (_rating) {
        // 几乎听不懂时不必答题，但保留测试的选择。
        EnglishLevel.preA1 => [
          FilledButton(
            onPressed: () => widget.onAccept(EnglishLevel.preA1),
            child: Text(l10n.levelAssessmentUsePreA1),
          ),
          TextButton(
            onPressed: () => widget.onStart(EnglishLevel.preA1),
            child: Text(l10n.levelAssessmentTestAnyway),
          ),
        ],
        final rating => [
          FilledButton(
            onPressed: rating == null && !_isUnsure
                ? null
                : () => widget.onStart(rating),
            child: Text(l10n.levelAssessmentStart),
          ),
        ],
      },
      children: [
        Semantics(
          header: true,
          child: Text(
            l10n.levelAssessmentSelfRatingTitle,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.s),
        Text(
          l10n.levelAssessmentSelfRatingHint,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.m),
        for (final level in EnglishLevel.values)
          ChoiceTile(
            label: englishLevelDescription(l10n, level),
            isSelected: _rating == level,
            onTap: () => _select(level),
          ),
        ChoiceTile(
          label: l10n.levelAssessmentRatingUnsure,
          isSelected: _isUnsure,
          onTap: () => _select(null),
        ),
      ],
    );
  }
}
