import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../../l10n/app_localizations.dart';
import '../../../router/app_router.dart' show AppRoutes;
import '../../../theme/app_theme.dart';
import '../../remote_config/remote_config.dart';
import '../../remote_config/remote_config_providers.dart';
import '../providers/english_level_provider.dart';
import 'english_level_text.dart';

/// “我的”页面中的英语水平入口：当前水平；从未测评过时提示去测评。
class EnglishLevelTile extends ConsumerWidget {
  const EnglishLevelTile({super.key});

  // 与设置页其他入口的图标尺寸一致。
  static const _leadingExtent = 32.0;
  static const _iconExtent = 26.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    final level = ref.watch(englishLevelProvider);
    final canAssess = ref.watch(
      remoteFeatureEnabledProvider(RemoteFeature.levelAssessment),
    );
    final shouldSuggestTest = canAssess && level?.assessedAt == null;
    return ListTile(
      leading: SizedBox.square(
        dimension: _leadingExtent,
        child: Center(
          child: SvgPicture.asset(
            'assets/icon/bar-chart.svg',
            width: _iconExtent,
            height: _iconExtent,
            colorFilter: ColorFilter.mode(
              colors.onSurfaceVariant,
              BlendMode.srcIn,
            ),
          ),
        ),
      ),
      title: Text(l10n.englishLevelTitle),
      subtitle: shouldSuggestTest ? Text(l10n.englishLevelTakeTest) : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            level == null
                ? l10n.englishLevelNotSet
                : englishLevelRangeLabel(l10n, level.low, level.high),
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
          const SizedBox(width: AppSpacing.xs),
          const Icon(Icons.chevron_right),
        ],
      ),
      onTap: () => context.push(AppRoutes.englishLevel),
    );
  }
}
