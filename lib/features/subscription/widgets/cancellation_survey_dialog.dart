/// 取消续费原因问卷弹窗。
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../l10n/app_localizations.dart';
import '../models/cancellation_survey.dart';

/// 选择原因后才能提交；跳过或返回时弹窗结果为 null。
class CancellationSurveyDialog extends StatefulWidget {
  const CancellationSurveyDialog({super.key, required this.expiresAt});

  /// 会员到期时间，用于说明取消后仍可继续使用。
  final DateTime expiresAt;

  @override
  State<CancellationSurveyDialog> createState() =>
      _CancellationSurveyDialogState();
}

class _CancellationSurveyDialogState extends State<CancellationSurveyDialog> {
  static const _maxCommentLength = 500;

  final TextEditingController _commentController = TextEditingController();
  CancellationReason? _reason;

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  String _reasonLabel(
    AppLocalizations l10n,
    CancellationReason reason,
  ) => switch (reason) {
    CancellationReason.avoidAutoRenew => l10n.cancellationSurveyAvoidAutoRenew,
    CancellationReason.tooExpensive => l10n.cancellationSurveyTooExpensive,
    CancellationReason.lowUsage => l10n.cancellationSurveyLowUsage,
    CancellationReason.missingFeature => l10n.cancellationSurveyMissingFeature,
    CancellationReason.badExperience => l10n.cancellationSurveyBadExperience,
    CancellationReason.other => l10n.cancellationSurveyOther,
  };

  void _submit(CancellationReason reason) {
    final CancellationSurveyAnswer answer = (
      reason: reason,
      comment: _commentController.text.trim(),
    );
    Navigator.pop(context, answer);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final reason = _reason;
    final expiryDate = DateFormat.yMMMd(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(widget.expiresAt.toLocal());
    return AlertDialog(
      constraints: const BoxConstraints(maxWidth: 420),
      scrollable: true,
      title: Text(l10n.cancellationSurveyTitle),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l10n.cancellationSurveyBody(expiryDate)),
          const SizedBox(height: 8),
          RadioGroup<CancellationReason>(
            groupValue: reason,
            onChanged: (value) => setState(() => _reason = value),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final option in CancellationReason.values)
                  RadioListTile<CancellationReason>(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: option,
                    title: Text(_reasonLabel(l10n, option)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _commentController,
            maxLength: _maxCommentLength,
            minLines: 1,
            maxLines: 4,
            decoration: InputDecoration(
              hintText: l10n.cancellationSurveyCommentHint,
              counterText: '',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancellationSurveySkip),
        ),
        FilledButton(
          onPressed: reason == null ? null : () => _submit(reason),
          child: Text(l10n.cancellationSurveySubmit),
        ),
      ],
    );
  }
}
