// 资源库页面
//
// 展示合集列表，支持手动排序；有搜索关键词时，IndexedStack 切换到全局搜索结果。
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/community_collections/widgets/discover_entry_banner.dart';
import '../features/user_sync/widgets/user_sync_entry.dart';
import '../models/collection.dart';
import '../providers/new_user_guide_provider.dart';
import '../providers/collection_provider.dart';
import '../l10n/app_localizations.dart';
import '../widgets/common/reorder_app_bar.dart';
import '../widgets/common/search_app_bar.dart';
import '../widgets/common/svg_action_icon.dart';
import '../widgets/guide_flow.dart';
import 'collection_screen.dart';
import 'library_search_results.dart';

/// 资源库页面 — 合集列表，支持全局搜索
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final _keyCreateCollection = GlobalKey();

  /// 搜索模式开关。搜索模式下 AppBar 换成搜索框，关键词为空时仍显示完整列表。
  bool _isSearching = false;

  /// 搜索输入的原始内容；过滤时再去除首尾空格。
  String _searchQuery = '';

  /// 手动排序模式开关：列表项右侧变为拖动手柄，AppBar 只保留「完成」。
  bool _isReordering = false;

  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  /// 有有效关键词时展示全局搜索结果，替代当前视图。
  bool get _showsSearchResults =>
      _isSearching && _searchQuery.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final collectionState = ref.watch(collectionListProvider);
    final stepCreateCollection = GuideStep(
      key: _keyCreateCollection,
      description: l10n.guideLibraryCreateCollectionDescription,
    );

    return GuideFlowSequenceHost(
      flows: [
        GuideFlow(
          flowId: GuideFlowIds.libraryCreateCollection,
          // 搜索态与排序态下创建按钮不在 AppBar 上，引导目标不可见，不启动。
          shouldRun:
              !collectionState.isLoadingWithoutContent &&
              !_isSearching &&
              !_isReordering,
          steps: [stepCreateCollection],
        ),
      ],
      child: PopScope(
        // 搜索态、排序态下系统返回先退出当前模式，而非离开资源库。
        canPop: !_isSearching && !_isReordering,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_isReordering) {
            _exitReorder();
          } else if (_isSearching) {
            _exitSearch();
          }
        },
        child: Scaffold(
          appBar: _isReordering
              ? ReorderAppBar(onDone: _exitReorder)
              : _isSearching
              ? SearchAppBar(
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  hintText: l10n.librarySearchHint,
                  query: _searchQuery,
                  onChanged: (value) => setState(() => _searchQuery = value),
                  onClear: _clearSearchQuery,
                  onCancel: _exitSearch,
                )
              : AppBar(
                  // 双击标题触发同步（快捷方式），同步进行中显示旋转图标。
                  title: UserSyncShortcutTitle(title: l10n.myLibrary),
                  actions: _buildActions(l10n, stepCreateCollection),
                ),
          // 搜索结果与合集列表共用 IndexedStack：仅在需要时挂载结果页，避免无关过滤计算。
          body: IndexedStack(
            index: _showsSearchResults ? 1 : 0,
            children: [
              _CollectionListBody(isReordering: _isReordering),
              if (_showsSearchResults)
                LibrarySearchResults(query: _searchQuery),
            ],
          ),
        ),
      ),
    );
  }

  /// 进入手动排序；不足两个合集时没有可调整的顺序，只切换排序方式。
  void _enterReorder() {
    if (ref.read(collectionListProvider).libraryCollections.length < 2) return;
    setState(() => _isReordering = true);
  }

  void _exitReorder() {
    setState(() => _isReordering = false);
  }

  /// 进入搜索模式。
  void _enterSearch() {
    setState(() => _isSearching = true);
  }

  /// 退出搜索模式：清空关键词，恢复当前视图。
  void _exitSearch() {
    _searchController.clear();
    _searchFocusNode.unfocus();
    setState(() {
      _isSearching = false;
      _searchQuery = '';
    });
  }

  /// 清空关键词但保持搜索模式，并把焦点交回输入框。
  void _clearSearchQuery() {
    _searchController.clear();
    _searchFocusNode.requestFocus();
    setState(() => _searchQuery = '');
  }

  /// 构建 AppBar actions
  List<Widget> _buildActions(AppLocalizations l10n, GuideStep createStep) {
    return [
      IconButton(
        key: const Key('library_search_button'),
        icon: const SvgActionIcon(assetName: 'assets/icon/search.svg'),
        tooltip: l10n.librarySearchTooltip,
        onPressed: _enterSearch,
      ),
      // 合集排序
      CollectionSortButton(onManualSortSelected: _enterReorder),
      // 「发现社区合集」入口已改为列表顶部的 DiscoverEntryBanner，更醒目；
      // AppBar 这里不再放 compass icon，避免重复。
      // 创建合集
      GuideTarget(
        step: createStep,
        child: IconButton(
          icon: const SvgActionIcon(assetName: 'assets/icon/plus.svg'),
          onPressed: () => showCreateCollectionDialog(context),
        ),
      ),
      const SizedBox(width: 8),
    ];
  }
}

/// 合集列表视图体（不含 Scaffold/AppBar）
class _CollectionListBody extends ConsumerWidget {
  const _CollectionListBody({required this.isReordering});

  static const _scrollStorageKey = PageStorageKey<String>(
    'library_collection_list',
  );

  final bool isReordering;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collectionState = ref.watch(collectionListProvider);
    // Banner 在 loading / empty / data 三态下都显示，让新用户一进来就看到入口。
    return Column(
      children: [
        const DiscoverEntryBanner(),
        Expanded(
          child: _buildInner(
            collectionState,
            onReordered: isReordering
                ? ref.read(collectionListProvider.notifier).reorderCollections
                : null,
          ),
        ),
      ],
    );
  }

  Widget _buildInner(
    CollectionState state, {
    required ValueChanged<List<Collection>>? onReordered,
  }) {
    if (state.isLoadingWithoutContent) {
      return const Center(child: CircularProgressIndicator());
    }
    final collections = state.libraryCollections;
    if (collections.isEmpty) return const CollectionEmptyState();
    return CollectionListView(
      collections: collections,
      scrollStorageKey: _scrollStorageKey,
      onReordered: onReordered,
    );
  }
}
