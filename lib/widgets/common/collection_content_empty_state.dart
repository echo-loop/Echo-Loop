import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/collection_content_status.dart';

/// 合集列表为空时的说明：资料仍在补全或加载失败时说明原因，否则显示 [emptyText]。
///
/// 避免把「资料还没到」误显示成「该合集暂无文件」。
class CollectionContentEmptyState extends StatelessWidget {
  final CollectionContentStatus status;
  final String emptyText;

  const CollectionContentEmptyState({
    super.key,
    required this.status,
    required this.emptyText,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return switch (status) {
      CollectionContentStatus.ready => Center(
        child: Text(emptyText, textAlign: TextAlign.center),
      ),
      CollectionContentStatus.loading => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(strokeWidth: 2),
            const SizedBox(height: 12),
            Text(
              l10n.collectionContentLoading,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      CollectionContentStatus.failed => Center(
        child: Text(
          l10n.collectionContentLoadFailed,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      ),
    };
  }
}
