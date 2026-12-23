/// 学习页「待复习」分组中的收藏复习入口卡片。
library;

import 'package:flutter/material.dart';

import '../../theme/list_item_text_styles.dart';

/// 收藏句子或收藏词汇的复习入口，单行显示图标、名称与到期数量。
class FavoriteReviewTaskCard extends StatefulWidget {
  const FavoriteReviewTaskCard({
    super.key,
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.dueCount,
    required this.dueCountSemanticsLabel,
    required this.onOpen,
  });

  final IconData icon;
  final Color accentColor;
  final String title;
  final int dueCount;

  /// 画面只显示数字，读屏时用完整文案说明数字含义。
  final String dueCountSemanticsLabel;

  /// 打开复习页，返回的 Future 在离开复习页后完成。
  final Future<void> Function() onOpen;

  @override
  State<FavoriteReviewTaskCard> createState() => _FavoriteReviewTaskCardState();
}

class _FavoriteReviewTaskCardState extends State<FavoriteReviewTaskCard> {
  static const double _iconBoxSize = 36;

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
                  color: widget.accentColor.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(widget.icon, size: 20, color: widget.accentColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.title,
                  style: audioTitleStyle(theme),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '${widget.dueCount}',
                semanticsLabel: widget.dueCountSemanticsLabel,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
