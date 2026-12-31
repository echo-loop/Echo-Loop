/// 练习模式在界面上的名称、说明与图标。
library;

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../domain/sentence_practice_mode.dart';

extension SentencePracticeModeLabels on SentencePracticeMode {
  String label(AppLocalizations l10n) => switch (this) {
    SentencePracticeMode.blindListening => l10n.practiceModeBlindListening,
    SentencePracticeMode.fullDictation => l10n.practiceModeFullDictation,
    SentencePracticeMode.typedCloze => l10n.practiceModeTypedCloze,
    SentencePracticeMode.wordBankCloze => l10n.practiceModeWordBankCloze,
  };

  String description(AppLocalizations l10n) => switch (this) {
    SentencePracticeMode.blindListening => l10n.practiceModeBlindListeningDesc,
    SentencePracticeMode.fullDictation => l10n.practiceModeFullDictationDesc,
    SentencePracticeMode.typedCloze => l10n.practiceModeTypedClozeDesc,
    SentencePracticeMode.wordBankCloze => l10n.practiceModeWordBankClozeDesc,
  };

  IconData get icon => switch (this) {
    SentencePracticeMode.blindListening => Icons.hearing_rounded,
    SentencePracticeMode.fullDictation => Icons.keyboard_alt_outlined,
    SentencePracticeMode.typedCloze => Icons.edit_note_rounded,
    SentencePracticeMode.wordBankCloze => Icons.widgets_outlined,
  };
}
