/// 收藏回收站弹窗
///
/// 混合展示已取消收藏的句子、单词和意群，可按句子 / 词汇筛选，
/// 支持恢复、永久删除和清空操作。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/app_database.dart';
import '../../database/daos/bookmark_dao.dart';
import '../../database/daos/saved_word_dao.dart';
import '../../database/providers.dart';
import '../../features/auth/sign_in_required_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/favorite_sentence_lifecycle_provider.dart';
import '../../providers/favorite_vocabulary_lifecycle_provider.dart';
import '../../services/app_logger.dart';
import '../../theme/app_theme.dart';
import '../../utils/time_format.dart';
import '../app_toast.dart';
import '../common/filter_chip_bar.dart';
import '../dialogs/confirm_dialog.dart';
import 'recycle_bin_sheet_base.dart';

/// 打开收藏回收站弹窗
Future<void> showFavoritesRecycleBinSheet({required BuildContext context}) {
  return showRecycleBinSheet(
    context: context,
    builder: (_) => const _FavoritesRecycleBinSheet(),
  );
}

/// 回收站内容分类；名称同时用作筛选项 id。
enum _RecycleBinCategory { sentences, vocabulary }

/// 回收站条目（句子、单词或意群）
sealed class _DeletedItem {
  const _DeletedItem();

  _RecycleBinCategory get category;

  /// 列表项唯一标识，不同类型的数据库 ID 可能相同，需带类型前缀。
  String get dismissId;

  /// 展示文本，也用于字母排序。
  String get displayText;

  /// 取消收藏时间
  DateTime get deletedAt;

  /// 数据库 ID，仅在同一类型内唯一。
  int get id;
}

class _DeletedSentence extends _DeletedItem {
  final BookmarkWithAudio source;
  const _DeletedSentence(this.source);

  @override
  int get id => source.bookmark.id;
  @override
  _RecycleBinCategory get category => _RecycleBinCategory.sentences;
  @override
  String get dismissId => 'bm_${source.bookmark.id}';
  @override
  String get displayText => source.bookmark.sentenceText;
  @override
  DateTime get deletedAt => source.bookmark.deletedAt!;
}

class _DeletedWord extends _DeletedItem {
  final SavedWord word;
  const _DeletedWord(this.word);

  @override
  int get id => word.id;
  @override
  _RecycleBinCategory get category => _RecycleBinCategory.vocabulary;
  @override
  String get dismissId => 'w_${word.id}';
  @override
  String get displayText => word.effectiveDisplayText;
  @override
  DateTime get deletedAt => word.deletedAt!;
}

class _DeletedSenseGroup extends _DeletedItem {
  final SavedSenseGroup senseGroup;
  const _DeletedSenseGroup(this.senseGroup);

  @override
  int get id => senseGroup.id;
  @override
  _RecycleBinCategory get category => _RecycleBinCategory.vocabulary;
  @override
  String get dismissId => 'sg_${senseGroup.id}';
  @override
  String get displayText => senseGroup.displayText;
  @override
  DateTime get deletedAt => senseGroup.deletedAt!;
}

class _FavoritesRecycleBinSheet extends ConsumerStatefulWidget {
  const _FavoritesRecycleBinSheet();

  @override
  ConsumerState<_FavoritesRecycleBinSheet> createState() =>
      _FavoritesRecycleBinSheetState();
}

class _FavoritesRecycleBinSheetState
    extends ConsumerState<_FavoritesRecycleBinSheet> {
  final List<_DeletedItem> _items = [];
  RecycleBinSortMode _sortMode = RecycleBinSortMode.timeDesc;

  /// 当前筛选分类；null 表示全部。
  _RecycleBinCategory? _category;
  bool _isLoading = true;

  List<_DeletedItem> get _visibleItems => [
    for (final item in _items)
      if (_category == null || item.category == _category) item,
  ];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final succeeded = await _runLogged('load', () async {
      // 三类数据合并后在内存中排序，查询顺序不影响展示。
      final (sentences, words, senseGroups) = await (
        ref.read(bookmarkDaoProvider).getDeletedBookmarks(sortMode: _sortMode),
        ref.read(savedWordDaoProvider).getDeletedWords(sortMode: _sortMode),
        ref
            .read(savedSenseGroupDaoProvider)
            .getDeletedSenseGroups(sortMode: _sortMode),
      ).wait;
      _log(
        'loaded sentences=${sentences.length} words=${words.length} '
        'senseGroups=${senseGroups.length}',
      );
      if (!mounted) return;

      setState(() {
        _items
          ..clear()
          ..addAll(sentences.map(_DeletedSentence.new))
          ..addAll(words.map(_DeletedWord.new))
          ..addAll(senseGroups.map(_DeletedSenseGroup.new));
        _sortItems();
        _isLoading = false;
      });
    });
    if (!succeeded && mounted) setState(() => _isLoading = false);
  }

  void _log(String message) => AppLogger.log('FavoritesRecycleBin', message);

  /// 执行回收站的数据操作；失败时记录日志并提示，返回是否成功。
  ///
  /// 只记录错误类型和堆栈，异常内容可能含用户收藏的文本。
  Future<bool> _runLogged(
    String action,
    Future<void> Function() operation,
  ) async {
    try {
      await operation();
      return true;
    } catch (error, stackTrace) {
      _log('$action failed errorType=${error.runtimeType}\n$stackTrace');
      if (mounted) {
        showAppToast(
          overlayState: Overlay.of(context, rootOverlay: true),
          message: AppLocalizations.of(context)!.sentenceMenuActionFailed,
          icon: Icons.error_outline,
        );
      }
      return false;
    }
  }

  void _sortItems() {
    int compareText(_DeletedItem a, _DeletedItem b) =>
        a.displayText.toLowerCase().compareTo(b.displayText.toLowerCase());
    _items.sort((a, b) {
      final order = switch (_sortMode) {
        RecycleBinSortMode.timeDesc => b.deletedAt.compareTo(a.deletedAt),
        RecycleBinSortMode.timeAsc => a.deletedAt.compareTo(b.deletedAt),
        RecycleBinSortMode.alphaAsc => compareText(a, b),
        RecycleBinSortMode.alphaDesc => compareText(b, a),
      };
      // 次要排序保证同一时间或同一文本的条目顺序稳定。
      return order != 0 ? order : b.id.compareTo(a.id);
    });
  }

  void _onSortChanged(RecycleBinSortMode sortMode) {
    if (_sortMode == sortMode) return;
    setState(() {
      _sortMode = sortMode;
      _sortItems();
    });
  }

  void _onFilterTap(String? id) {
    setState(() {
      _category = id == null ? null : _RecycleBinCategory.values.byName(id);
    });
  }

  Future<void> _onRestore(_DeletedItem item) async {
    if (!await ensureSignedInForFavorite(context: context, ref: ref)) return;
    if (!mounted) return;
    final action = 'restore item=${item.dismissId}';
    final succeeded = await _runLogged(action, () async {
      switch (item) {
        case _DeletedSentence(:final source):
          await ref.read(favoriteSentenceLifecycleProvider).restore(source);
        case _DeletedWord(:final word):
          await ref
              .read(favoriteVocabularyLifecycleProvider)
              .restoreWord(word.word);
        case _DeletedSenseGroup(:final senseGroup):
          await ref
              .read(favoriteVocabularyLifecycleProvider)
              .restoreSenseGroup(senseGroup.phraseText);
      }
    });
    if (!succeeded) return;
    _log('$action succeeded');
    if (mounted) setState(() => _items.remove(item));
  }

  Future<void> _onDelete(_DeletedItem item) async {
    // Dismissible 划走后必须立即从列表移除，不能等数据库写入完成。
    setState(() => _items.remove(item));
    final action = 'delete item=${item.dismissId}';
    final succeeded = await _runLogged(action, () async {
      switch (item) {
        case _DeletedSentence(:final source):
          await ref
              .read(bookmarkDaoProvider)
              .permanentlyDeleteById(source.bookmark.id);
        case _DeletedWord(:final word):
          await ref.read(savedWordDaoProvider).permanentlyDeleteWord(word.word);
        case _DeletedSenseGroup(:final senseGroup):
          await ref
              .read(savedSenseGroupDaoProvider)
              .permanentlyDeleteSenseGroup(senseGroup.phraseText);
      }
    });
    if (succeeded) {
      _log('$action succeeded');
    } else if (mounted) {
      // 删除失败时重新读取，让仍在库中的条目回到列表。须等划走的 Dismissible
      // 在本帧移出组件树后再放回，否则同一个 key 重新出现会触发断言。
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) await _loadData();
    }
  }

  /// 只清空当前筛选范围，避免删掉用户看不到的另一类内容。
  Future<void> _onClearAll() async {
    final l10n = AppLocalizations.of(context)!;
    final category = _category;
    final count = _visibleItems.length;
    final confirmed = await showConfirmDialog(
      context: context,
      title: l10n.recycleBinClearAll,
      message: l10n.recycleBinClearAllConfirm(count),
      isDestructive: true,
      confirmLabel: l10n.recycleBinClearAll,
      cancelLabel: l10n.cancel,
    );

    if (confirmed != true || !mounted) return;

    final action = 'clear category=${category?.name ?? 'all'} count=$count';
    final succeeded = await _runLogged(action, () async {
      await Future.wait([
        if (category != _RecycleBinCategory.vocabulary)
          ref.read(bookmarkDaoProvider).permanentlyDeleteAllDeleted(),
        if (category != _RecycleBinCategory.sentences) ...[
          ref.read(savedWordDaoProvider).permanentlyDeleteAllDeleted(),
          ref.read(savedSenseGroupDaoProvider).permanentlyDeleteAllDeleted(),
        ],
      ]);
    });
    if (succeeded) _log('$action succeeded');
    // 部分删除失败时以库内实际内容为准。
    if (mounted) await _loadData();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final visibleItems = _visibleItems;
    final category = _category;
    int countOf(_RecycleBinCategory value) =>
        _items.where((item) => item.category == value).length;

    return RecycleBinSheetScaffold(
      itemCount: visibleItems.length,
      isLoading: _isLoading,
      sortMode: _sortMode,
      onSortChanged: _onSortChanged,
      onClearAll: visibleItems.isNotEmpty ? _onClearAll : null,
      filterBar: FilterChipBar(
        chipKeyPrefix: 'recycle-bin-filter',
        padding: EdgeInsets.zero,
        totalCount: _items.length,
        options: [
          (
            id: _RecycleBinCategory.sentences.name,
            name: l10n.favoritesSentences,
            count: countOf(_RecycleBinCategory.sentences),
          ),
          (
            id: _RecycleBinCategory.vocabulary.name,
            name: l10n.favoritesVocabulary,
            count: countOf(_RecycleBinCategory.vocabulary),
          ),
        ],
        selectedIds: {if (category != null) category.name},
        onTap: _onFilterTap,
      ),
      child: ListView.builder(
        itemCount: visibleItems.length,
        itemBuilder: (context, index) {
          final item = visibleItems[index];
          return RecycleBinDismissible(
            dismissKey: ValueKey(item.dismissId),
            onDelete: () => _onDelete(item),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs,
                    vertical: AppSpacing.s,
                  ),
                  child: switch (item) {
                    _DeletedSentence(:final source) => _SentenceRow(
                      source: source,
                      onRestore: () => _onRestore(item),
                    ),
                    _DeletedWord() || _DeletedSenseGroup() => _VocabularyRow(
                      text: item.displayText,
                      deletedAt: item.deletedAt,
                      onRestore: () => _onRestore(item),
                    ),
                  },
                ),
                const Divider(height: 1),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 句子条目：原句、来源材料和取消收藏时间。
class _SentenceRow extends StatelessWidget {
  final BookmarkWithAudio source;
  final VoidCallback onRestore;

  const _SentenceRow({required this.source, required this.onRestore});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final metaStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                source.bookmark.sentenceText,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(child: Text(source.audioName, style: metaStyle)),
                  Text(
                    formatTimeAgo(context, source.bookmark.deletedAt!),
                    style: metaStyle,
                  ),
                ],
              ),
            ],
          ),
        ),
        RecycleBinRestoreButton(onRestore: onRestore),
      ],
    );
  }
}

/// 单词与意群条目。
class _VocabularyRow extends StatelessWidget {
  final String text;
  final DateTime deletedAt;
  final VoidCallback onRestore;

  const _VocabularyRow({
    required this.text,
    required this.deletedAt,
    required this.onRestore,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          formatTimeAgo(context, deletedAt),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        RecycleBinRestoreButton(onRestore: onRestore),
      ],
    );
  }
}
