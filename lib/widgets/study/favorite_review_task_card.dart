/// 学习页「待复习」分组中的收藏复习入口卡片。
library;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../theme/list_item_text_styles.dart';

/// 收藏句子或收藏词汇的复习入口，尺寸与同组的音视频任务卡一致。
class FavoriteReviewTaskCard extends StatefulWidget {
  const FavoriteReviewTaskCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onOpen,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  /// 打开复习页，返回的 Future 在离开复习页后完成。
  final Future<void> Function() onOpen;

  @override
  State<FavoriteReviewTaskCard> createState() => _FavoriteReviewTaskCardState();
}

class _FavoriteReviewTaskCardState extends State<FavoriteReviewTaskCard> {
  static const double _iconBoxSize = 56;

  bool _isOpening = false;

  /// 建立会话是异步的，期间忽略重复点击，避免打开两个复习页。
  Future<void> _open() async {
    if (_isOpening) return;
    _isOpening = true;
    try {
      await widget.onOpen();
    } finally {
      _isOpening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accentColor = AppTheme.savedTextMarkColor(theme.brightness);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _open,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Container(
                width: _iconBoxSize,
                height: _iconBoxSize,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(widget.icon, size: 30, color: accentColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: audioTitleStyle(theme),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
