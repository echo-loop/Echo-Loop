import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/study_stage.dart';

/// 学习阶段在任务卡片和统计明细中的共用展示定义。
///
/// 名称、图标和颜色必须从同一处读取，避免学习计划与学习统计出现不同
/// 的任务语义或视觉标识。
class StudyStageVisual {
  /// 阶段图标。
  final IconData icon;

  /// 阶段图标颜色；未指定时由调用方提供中性色。
  final Color? iconColor;

  /// 阶段名称。
  final String name;

  const StudyStageVisual({
    required this.icon,
    required this.name,
    this.iconColor,
  });
}

/// 返回学习阶段的统一名称、图标和颜色。
StudyStageVisual studyStageVisual(StudyStage stage, AppLocalizations l10n) =>
    switch (stage) {
      StudyStage.blindListen => StudyStageVisual(
        icon: Icons.headphones_outlined,
        iconColor: Colors.blue.shade600,
        name: l10n.stepBlindListening,
      ),
      StudyStage.intensiveListen => StudyStageVisual(
        icon: Icons.hearing_outlined,
        iconColor: Colors.deepPurple.shade400,
        name: l10n.stepIntensiveListening,
      ),
      StudyStage.listenAndRepeat => StudyStageVisual(
        icon: Icons.mic_none,
        iconColor: Colors.orange.shade800,
        name: l10n.stepShadowing,
      ),
      StudyStage.retell => StudyStageVisual(
        icon: Icons.chat_bubble_outline,
        iconColor: Colors.teal.shade600,
        name: l10n.stepRetelling,
      ),
      StudyStage.reviewDifficultPractice => StudyStageVisual(
        icon: Icons.fitness_center,
        iconColor: Colors.orange.shade800,
        name: l10n.reviewDifficultPracticeTitle,
      ),
      StudyStage.savedSentencesReview => StudyStageVisual(
        icon: Icons.subject,
        name: l10n.stageBookmarkReview,
      ),
      StudyStage.savedVocabularyReview => StudyStageVisual(
        icon: Icons.menu_book_outlined,
        name: l10n.stageFlashcard,
      ),
      StudyStage.freePlayer => StudyStageVisual(
        icon: Icons.headphones_outlined,
        name: l10n.freePlay,
      ),
    };

/// 返回复习中的「全文复述」任务卡片和入口弹窗共用展示定义。
StudyStageVisual studyRetellSummaryVisual(AppLocalizations l10n) =>
    StudyStageVisual(
      icon: Icons.summarize,
      iconColor: Colors.cyan.shade700,
      name: l10n.stepFullTextRetelling,
    );
