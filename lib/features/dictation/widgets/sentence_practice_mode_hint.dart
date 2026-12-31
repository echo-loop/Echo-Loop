/// 切换练习模式时的提醒。
library;

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../widgets/app_toast.dart';
import '../domain/sentence_practice_mode.dart';

/// 从 [previous] 切换到 [selected] 时给出提醒。
///
/// 选词听写只需从候选词里点选，容易把“能选出来”当成“听懂了”，所以切到它时提醒用户
/// 优先用填空或整句听写。重复选中当前模式不提醒，避免每次点击都弹出。
void showPracticeModeSwitchHint(
  BuildContext context, {
  required SentencePracticeMode previous,
  required SentencePracticeMode selected,
}) {
  if (selected != SentencePracticeMode.wordBankCloze || selected == previous) {
    return;
  }
  showAppToast(
    overlayState: Overlay.of(context, rootOverlay: true),
    message: AppLocalizations.of(context)!.practiceModeWordBankClozeCaution,
    duration: const Duration(seconds: 4),
  );
}
