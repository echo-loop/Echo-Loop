import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../../../l10n/app_localizations.dart';
import '../domain/english_level.dart';

/// 跨两级时显示范围，否则只显示一级。
String englishLevelRangeLabel(
  AppLocalizations l10n,
  EnglishLevel low,
  EnglishLevel high,
) => low == high ? low.label : l10n.englishLevelRange(low.label, high.label);

/// 每一级对应的听力表现，自评、手动设置和结果共用同一说法。
String englishLevelDescription(AppLocalizations l10n, EnglishLevel level) =>
    switch (level) {
      EnglishLevel.preA1 => l10n.englishLevelPreA1Description,
      EnglishLevel.a1 => l10n.englishLevelA1Description,
      EnglishLevel.a2 => l10n.englishLevelA2Description,
      EnglishLevel.b1 => l10n.englishLevelB1Description,
      EnglishLevel.b2 => l10n.englishLevelB2Description,
      EnglishLevel.c1Plus => l10n.englishLevelC1PlusDescription,
    };

/// 当前水平的来源；来自测评时显示测评日期。
String englishLevelSourceText(BuildContext context, UserEnglishLevel level) {
  final l10n = AppLocalizations.of(context)!;
  final assessedAt = level.assessedAt;
  return switch (level.source) {
    EnglishLevelSource.assessment when assessedAt != null =>
      l10n.englishLevelLastAssessed(
        DateFormat.yMMMd(Localizations.localeOf(context).toLanguageTag())
            .format(assessedAt.toLocal()),
      ),
    EnglishLevelSource.assessment => l10n.englishLevelSourceAssessment,
    EnglishLevelSource.manual => l10n.englishLevelSourceManual,
    EnglishLevelSource.selfAssessment => l10n.englishLevelSourceSelfAssessment,
  };
}
