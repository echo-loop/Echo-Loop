// 合集详情页面
//
// 展示合集中的音频列表，复用 AudioListView 和 AudioSortButton。
// 支持上传音频到合集。
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../widgets/common/collection_content_empty_state.dart';
import '../widgets/common/reorder_app_bar.dart';
import '../widgets/common/search_app_bar.dart';
import '../widgets/common/svg_action_icon.dart';
import '../models/audio_item.dart';
import '../models/collection.dart';
import '../models/collection_content_status.dart';
import '../providers/collection_provider.dart';
import '../providers/audio_library_provider.dart';
import '../providers/new_user_guide_provider.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';
import '../theme/list_item_text_styles.dart';
import '../providers/audio_list_settings_provider.dart';
import '../widgets/app_toast.dart';
import '../widgets/audio_list_view.dart';
import '../widgets/guide_flow.dart';
import '../widgets/import_audio_sheet.dart';
import '../widgets/cloud_access_gate.dart';
import '../widgets/cloud_account_button.dart';
import '../widgets/dialogs/confirm_dialog.dart';
import '../features/baidu_netdisk/providers/baidu_connection.dart';
import '../features/cloud_drive/cloud_subscriptions.dart';
import '../features/cloud_drive/cloud_failure.dart';
import '../features/podcast/podcast_repository.dart';
import '../features/podcast/podcast_models.dart';
import '../features/podcast/podcast_info_sheet.dart';
import '../features/podcast/widgets/podcast_feed_summary_header.dart';
import '../features/community_collections/data/community_sync_service.dart';
import '../features/community_collections/data/trigger_community_sync.dart';
import '../features/community_collections/providers/community_content_failure_provider.dart';
import '../features/community_collections/providers/community_tag_filter_provider.dart';
import '../features/community_collections/widgets/community_collection_header.dart';
import '../features/community_collections/widgets/community_tag_filter_bar.dart';
import '../services/app_logger.dart';
import '../utils/audio_search.dart';

const _searchIconAsset = 'assets/icon/search.svg';
const _addIconAsset = 'assets/icon/plus.svg';

/// 合集详情页面 - 展示合集中的音频，支持上传音频与合集内搜索
class CollectionDetailScreen extends ConsumerStatefulWidget {
  final String collectionId;

  const CollectionDetailScreen({super.key, required this.collectionId});

  @override
  ConsumerState<CollectionDetailScreen> createState() =>
      _CollectionDetailScreenState();
}

class _CollectionDetailScreenState
    extends ConsumerState<CollectionDetailScreen> {
  final _cloudRefreshKey = GlobalKey<RefreshIndicatorState>();
  final _keyUpload = GlobalKey();
  final _keyAudioMenu = GlobalKey();
  _PodcastRefreshViewState? _podcastRefreshState;

  /// 多选模式开关（仅用户自建合集启用）。
  bool _selectionMode = false;

  /// 多选模式下已选中的音频 id 集合。
  final Set<String> _selectedIds = {};

  /// 手动排序模式开关（仅用户自建合集启用）。
  bool _isReordering = false;

  /// 社区合集的排序状态，页面内独立持有（不走全局 audioListSettingsProvider，
  /// 避免污染资源库 / 用户自建合集的排序偏好）。首次打开默认「社区编排顺序」。
  AudioSortType _communitySort = AudioSortType.custom;

  /// 社区合集排序菜单的可选项
  static const _communityAllowedSorts = [
    AudioSortType.custom,
    AudioSortType.nameAsc,
    AudioSortType.nameDesc,
    AudioSortType.originalDateAsc,
    AudioSortType.originalDateDesc,
  ];

  /// 自建合集排序菜单的可选项；社区合集保留发布者编排，播客与网盘随来源更新，
  /// 都不开放手动排序。
  static const _localAllowedSorts = [
    AudioSortType.nameAsc,
    AudioSortType.nameDesc,
    AudioSortType.dateAsc,
    AudioSortType.dateDesc,
    AudioSortType.custom,
  ];

  /// 搜索入口按钮的 Key，供测试定位（图标为 SVG，不能用 byIcon 查找）。
  static const _keySearchButton = Key('collection_search_button');

  /// 合集内搜索模式开关。只过滤当前合集已加载的节目，不访问后端。
  bool _isSearching = false;

  /// 搜索输入框的原始内容；过滤与高亮时再去除首尾空格。
  String _searchQuery = '';

  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();

  /// 列表滚动控制器。隐藏合集介绍会改变列表高度，退出搜索时需要据此恢复位置。
  ScrollController _listScrollController = ScrollController();

  /// 进入搜索前的滚动偏移，退出搜索时恢复；未进入过搜索时为 null。
  double? _scrollOffsetBeforeSearch;

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    _listScrollController.dispose();
    super.dispose();
  }

  /// 搜索模式下有有效关键词时为 true，此时无匹配应显示搜索空状态。
  bool get _hasSearchKeyword => _isSearching && _searchQuery.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final collectionState = ref.watch(collectionListProvider);
    ref.watch(audioLibraryProvider); // watch to rebuild when library changes

    final collection = collectionState.rawCollections
        .where((c) => c.id == widget.collectionId)
        .firstOrNull;
    if (collection == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Collection not found')),
      );
    }

    // 资料加载状态只决定空态文案，与音频列表本身的数据来源无关。
    final contentStatus = collectionContentStatus(
      collection,
      failedCommunityIds: ref.watch(communityContentFailuresProvider),
    );

    // 获取合集中的音频项（从 junction 表缓存中读取）
    final audioIds = collectionState.getAudioIds(widget.collectionId);
    final audioItems = audioIds
        .map((id) => ref.read(audioLibraryProvider.notifier).getItemById(id))
        .whereType<AudioItem>()
        .toList();

    final hasAudioItems = audioItems.isNotEmpty;
    final communityTags = collection.isCommunity
        ? countCommunityTags(audioItems)
        : const <CommunityTagCount>[];
    final selectedTagIds = communityTags.isEmpty
        ? const <String>{}
        : activeCommunityTagIds(
            ref.watch(communityTagFilterProvider(widget.collectionId)),
            communityTags,
          );
    // 搜索与标签筛选只改变展示的列表，引导与合集是否为空仍以完整合集为准。
    // 搜索时筛选栏随合集介绍一起隐藏，因此搜索范围是整个合集，不受标签限制。
    final visibleItems = _isSearching
        ? filterAudioItemsByKeyword(audioItems, _searchQuery)
        : filterItemsByCommunityTags(audioItems, selectedTagIds);

    // 仅用户自建合集允许多选删除；社区 / 播客合集音频由后端 / RSS 管理，禁止增删。
    final canMultiSelect =
        !collection.isCommunity && !collection.isSubscription;
    // 当前可见列表的 id 集合，用于全选判断与剔除已失效选中项；搜索时「全选」即全选搜索结果。
    final currentIds = visibleItems.map((a) => a.id).toSet();

    final stepUpload = GuideStep(
      key: _keyUpload,
      description: l10n.guideCollectionUploadDescription,
    );
    final stepAudioMenu = GuideStep(
      key: _keyAudioMenu,
      description: l10n.guideCollectionAudioMenuDescription,
    );

    return GuideFlowSequenceHost(
      flows: [
        GuideFlow(
          flowId: GuideFlowIds.collectionDetailUpload,
          shouldRun:
              !collection.isCommunity &&
              !collection.isSubscription &&
              !_isReordering,
          steps: [stepUpload],
        ),
        GuideFlow(
          flowId: GuideFlowIds.collectionDetailAudioList,
          shouldRun: hasAudioItems && !_isReordering,
          steps: [stepAudioMenu],
        ),
      ],
      child: PopScope(
        // 多选态、排序态、搜索态下系统返回优先退出当前模式，而非退出页面。
        canPop: !_selectionMode && !_isSearching && !_isReordering,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_selectionMode) {
            _exitSelection();
          } else if (_isReordering) {
            _exitReorder();
          } else if (_isSearching) {
            _exitSearch();
          }
        },
        child: Scaffold(
          appBar: _selectionMode
              ? _buildSelectionAppBar(context, l10n, currentIds)
              : _isReordering
              ? ReorderAppBar(onDone: _exitReorder)
              : _isSearching
              ? SearchAppBar(
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  hintText: l10n.collectionSearchHint,
                  query: _searchQuery,
                  onChanged: (value) => setState(() => _searchQuery = value),
                  onClear: _clearSearchQuery,
                  onCancel: _exitSearch,
                )
              : AppBar(
                  title: _collectionTitle(collection, l10n),
                  actions: [
                    IconButton(
                      key: _keySearchButton,
                      icon: const SvgActionIcon(assetName: _searchIconAsset),
                      tooltip: l10n.collectionSearchTooltip,
                      onPressed: _enterSearch,
                    ),
                    // 社区合集：独立 sort state + 5 项菜单（默认 / 名称×2 / 原始发布×2）
                    // 用户合集：4 项全局排序 + 仅对本合集生效的手动排序
                    // 播客 / 网盘合集：4 项默认菜单 + 全局 provider
                    if (collection.isCommunity)
                      AudioSortButton(
                        allowedTypes: _communityAllowedSorts,
                        current: _communitySort,
                        onChanged: (t) => setState(() => _communitySort = t),
                      )
                    else if (collection.isLocal)
                      AudioSortButton(
                        allowedTypes: _localAllowedSorts,
                        current: _localSortType(
                          collection,
                          ref.watch(audioListSettingsProvider).sortType,
                        ),
                        customLabel: l10n.sortManual,
                        onChanged: (type) => _changeLocalSort(type, audioItems),
                      )
                    else
                      const AudioSortButton(),
                    if (collection.isCloudDrive &&
                        collection.cloudFolder != null)
                      CloudAccountButton(
                        folder: collection.cloudFolder!,
                        onConnected: () => _refreshCloud(allowReconnect: false),
                      ),
                    // 社区合集 / podcast 合集禁止手动添加/删除音频，按钮隐藏
                    if (!collection.isCommunity && !collection.isSubscription)
                      GuideTarget(
                        step: stepUpload,
                        child: IconButton(
                          icon: const SvgActionIcon(assetName: _addIconAsset),
                          onPressed: () => showImportAudioSheet(
                            context,
                            collectionId: collection.id,
                          ),
                        ),
                      ),
                    const SizedBox(width: 8),
                  ],
                ),
          body: collection.isSubscription
              ? _PodcastCollectionBody(
                  refreshKey: collection.isCloudDrive ? _cloudRefreshKey : null,
                  collection: collection,
                  audioItems: visibleItems,
                  guideFirstAudioMenu: hasAudioItems,
                  menuGuideStep: stepAudioMenu,
                  refreshState: _podcastRefreshState,
                  onRefresh: () => collection.isCloudDrive
                      ? _refreshCloud()
                      : _refreshPodcastFeed(force: true),
                  isSearching: _isSearching,
                  searchQuery: _searchQuery,
                  scrollController: _listScrollController,
                  searchEmptyState: _hasSearchKeyword
                      ? _buildSearchEmptyState(l10n)
                      : null,
                  contentStatus: contentStatus,
                )
              : _buildCollectionAudioBody(
                  context: context,
                  collection: collection,
                  audioItems: visibleItems,
                  hasAudioItems: hasAudioItems,
                  canMultiSelect: canMultiSelect,
                  menuGuideStep: stepAudioMenu,
                  l10n: l10n,
                  contentStatus: contentStatus,
                  // 搜索时隐藏合集介绍，把空间让给结果列表。
                  header: _isSearching || !collection.isCommunity
                      ? null
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            CommunityCollectionHeader(
                              description: collection.description,
                              authorNickname: collection.authorNickname,
                              updatedAt: collection.updatedAt,
                              vocabularyCount: collection.vocabularyCount,
                              difficultyRange: collection.difficultyRange,
                              collapsedDescriptionLines: 1,
                              fileCount: collectionState.getAudioCount(
                                collection.id,
                              ),
                            ),
                            if (communityTags.isNotEmpty)
                              CommunityTagFilterBar(
                                collectionId: widget.collectionId,
                                totalCount: audioItems.length,
                                tags: communityTags,
                              ),
                          ],
                        ),
                ),
        ),
      ),
    );
  }

  Widget _buildCollectionAudioBody({
    required BuildContext context,
    required Collection collection,
    required List<AudioItem> audioItems,
    required bool hasAudioItems,
    required bool canMultiSelect,
    required GuideStep menuGuideStep,
    required AppLocalizations l10n,
    required CollectionContentStatus contentStatus,
    Widget? header,
  }) {
    final audioList = _buildAudioList(
      context,
      collection,
      audioItems,
      hasAudioItems,
      canMultiSelect,
      menuGuideStep,
      l10n,
      contentStatus: contentStatus,
      header: header,
      // 列表挂载了外部 scrollController，不再是 primary，Flutter 不会再默认
      // 使用 AlwaysScrollable 物理属性；这里显式保持原有行为（短列表也可下拉、回弹）。
      scrollPhysics: const AlwaysScrollableScrollPhysics(),
    );
    if (!collection.isCommunity) return audioList;
    return RefreshIndicator(
      onRefresh: _refreshCommunityCollection,
      child: audioList,
    );
  }

  /// 构建合集文件列表；社区合集和普通合集共用列表交互与空状态处理。
  Widget _buildAudioList(
    BuildContext context,
    Collection collection,
    List<AudioItem> audioItems,
    bool hasAudioItems,
    bool canMultiSelect,
    GuideStep menuGuideStep,
    AppLocalizations l10n, {
    required CollectionContentStatus contentStatus,
    Widget? header,
    ScrollPhysics? scrollPhysics,
  }) {
    return AudioListView(
      items: audioItems,
      collectionId: widget.collectionId,
      guideFirstAudioMenu: hasAudioItems,
      menuGuideStep: menuGuideStep,
      header: header,
      overrideSortType: collection.isCommunity
          ? _communitySort
          : collection.itemOrderMode == CollectionItemOrderMode.manual
          ? AudioSortType.custom
          : null,
      onReordered: _isReordering ? _saveManualOrder : null,
      scrollPhysics: scrollPhysics,
      scrollController: _listScrollController,
      searchQuery: _searchQuery,
      // 仅用户自建合集启用多选删除。
      selectionMode: canMultiSelect && _selectionMode,
      selectedIds: _selectedIds,
      onEnterSelection: canMultiSelect ? (id) => _enterSelection(id) : null,
      onToggleSelection: canMultiSelect ? (id) => _toggleSelect(id) : null,
      emptyState: _hasSearchKeyword
          ? _buildSearchEmptyState(l10n)
          : collection.isCommunity
          ? _buildCommunityEmptyState(l10n, collection, contentStatus)
          : _CollectionEmptyState(
              l10n: l10n,
              onAdd: () =>
                  showImportAudioSheet(context, collectionId: collection.id),
            ),
    );
  }

  /// 社区合集无音频时的空状态。已下架优先说明下架原因（它不再补全资料）；
  /// 否则按资料加载状态区分「加载中 / 加载失败 / 暂无文件」。
  Widget _buildCommunityEmptyState(
    AppLocalizations l10n,
    Collection collection,
    CollectionContentStatus contentStatus,
  ) {
    if (collection.isDeprecated) {
      // 已下架的合集不再补全资料，按已完成处理，只说明下架原因。
      return CollectionContentEmptyState(
        status: CollectionContentStatus.ready,
        emptyText: l10n.communityCollectionDeprecated,
      );
    }
    return CollectionContentEmptyState(
      status: contentStatus,
      emptyText: l10n.communityCollectionEmpty,
    );
  }

  /// 搜索有关键词但无匹配时的空状态。
  Widget _buildSearchEmptyState(AppLocalizations l10n) {
    return Center(
      child: Text(l10n.collectionSearchEmpty, textAlign: TextAlign.center),
    );
  }

  /// 自建合集当前生效的排序方式：手动排序只属于本合集，其余跟随全局设置。
  AudioSortType _localSortType(Collection collection, AudioSortType global) =>
      collection.itemOrderMode == CollectionItemOrderMode.manual
      ? AudioSortType.custom
      : global;

  /// 切换自建合集的排序方式。选择手动排序时进入拖拽模式，已是手动排序时可再次进入。
  Future<void> _changeLocalSort(
    AudioSortType type,
    List<AudioItem> audioItems,
  ) async {
    final collections = ref.read(collectionListProvider.notifier);
    if (type != AudioSortType.custom) {
      unawaited(ref.read(audioListSettingsProvider.notifier).setSortType(type));
      await _runOrderChange(
        () => collections.deactivateManualItemOrder(widget.collectionId),
      );
      return;
    }
    final displayed = sortAudioItems(
      audioItems,
      ref.read(audioListSettingsProvider).sortType,
    );
    // 不足两个文件时没有可调整的顺序，只切换排序方式。
    if (displayed.length > 1) {
      _replaceListScrollController();
      setState(() => _isReordering = true);
    }
    await _runOrderChange(
      () => collections.activateManualItemOrder(
        widget.collectionId,
        displayed.map((item) => item.id).toList(),
      ),
    );
  }

  void _exitReorder() {
    _replaceListScrollController();
    setState(() => _isReordering = false);
  }

  Future<void> _saveManualOrder(List<AudioItem> reordered) => _runOrderChange(
    () => ref
        .read(collectionListProvider.notifier)
        .reorderItems(
          widget.collectionId,
          reordered.map((item) => item.id).toList(),
        ),
  );

  /// 执行顺序写入；失败时列表已恢复为数据库中的顺序，这里只提示用户。
  Future<void> _runOrderChange(Future<void> Function() change) async {
    try {
      await change();
    } catch (_) {
      if (!mounted) return;
      showAppToast(
        overlayState: Overlay.of(context, rootOverlay: true),
        message: AppLocalizations.of(context)!.manualOrderSaveFailed,
      );
    }
  }

  /// 普通列表与排序列表是两个滚动视图；换用以当前偏移为起点的控制器，切换时画面不跳动。
  void _replaceListScrollController() {
    final previous = _listScrollController;
    _listScrollController = ScrollController(
      initialScrollOffset: previous.hasClients ? previous.offset : 0,
    );
    // 旧列表要到本帧结束才卸载，之后再释放控制器。
    WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
  }

  /// 进入搜索模式。搜索前先记录滚动位置，并回到列表顶部。
  void _enterSearch() {
    if (_listScrollController.hasClients) {
      _scrollOffsetBeforeSearch = _listScrollController.offset;
      _listScrollController.jumpTo(0);
    }
    setState(() => _isSearching = true);
  }

  /// 退出搜索模式：清空关键词，恢复合集介绍与进入搜索前的滚动位置。
  void _exitSearch() {
    final offset = _scrollOffsetBeforeSearch;
    _scrollOffsetBeforeSearch = null;
    _searchController.clear();
    _searchFocusNode.unfocus();
    setState(() {
      _isSearching = false;
      _searchQuery = '';
    });
    if (offset != null) _restoreListOffset(offset);
  }

  /// 清空关键词但保持搜索模式，并把焦点交回输入框。
  void _clearSearchQuery() {
    _searchController.clear();
    _searchFocusNode.requestFocus();
    setState(() => _searchQuery = '');
  }

  /// 在本帧布局完成后恢复滚动偏移。头部重新出现会改变内容高度，因此需要 clamp 到有效范围。
  void _restoreListOffset(double offset) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_listScrollController.hasClients) return;
      final position = _listScrollController.position;
      _listScrollController.jumpTo(
        offset
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble(),
      );
    });
  }

  /// 强制同步当前订阅的社区合集，并在同步部分或全部失败时提示用户。
  Future<void> _refreshCommunityCollection() async {
    try {
      final outcome = await triggerCommunitySync(
        ref,
        localCollectionId: widget.collectionId,
      );
      if (!mounted || !_communitySyncHasFailures(outcome)) return;
      _showCommunityCollectionRefreshFailed();
    } catch (error, stackTrace) {
      AppLogger.log('CommunitySync', 'detail refresh failed: $error');
      AppLogger.log('CommunitySync', stackTrace.toString());
      if (!mounted) return;
      _showCommunityCollectionRefreshFailed();
    }
  }

  void _showCommunityCollectionRefreshFailed() {
    final l10n = AppLocalizations.of(context);
    if (l10n == null) return;
    showMessageToast(context, l10n.communityCollectionRefreshFailed);
  }

  /// 判断单合集同步结果是否包含合集级或文件级失败。
  bool _communitySyncHasFailures(CommunitySyncOutcome outcome) {
    return switch (outcome) {
      CommunitySyncFailed() => true,
      CommunitySyncCompleted(:final failedCollections, :final failedFiles) =>
        failedCollections > 0 || failedFiles > 0,
      _ => false,
    };
  }

  /// 多选工具栏 AppBar：关闭按钮 + 已选数量 + 全选/取消全选 + 删除。
  AppBar _buildSelectionAppBar(
    BuildContext context,
    AppLocalizations l10n,
    Set<String> currentIds,
  ) {
    final selectedCount = _selectedIds.length;
    final allSelected =
        currentIds.isNotEmpty && _selectedIds.containsAll(currentIds);
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.close),
        onPressed: _exitSelection,
      ),
      title: Text(l10n.selectedCount(selectedCount)),
      actions: [
        TextButton(
          onPressed: currentIds.isEmpty
              ? null
              : () => allSelected ? _deselectAll() : _selectAll(currentIds),
          child: Text(allSelected ? l10n.deselectAll : l10n.selectAll),
        ),
        IconButton(
          icon: const SvgActionIcon(assetName: 'assets/icon/trash-bin.svg'),
          tooltip: l10n.delete,
          onPressed: selectedCount == 0
              ? null
              : () => _confirmBatchDelete(context, currentIds),
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  /// 进入多选并选中首个长按项。
  void _enterSelection(String id) {
    setState(() {
      _selectionMode = true;
      _selectedIds
        ..clear()
        ..add(id);
    });
  }

  /// 退出多选并清空选中。
  void _exitSelection() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
  }

  /// 切换单项选中态。
  void _toggleSelect(String id) {
    setState(() {
      if (!_selectedIds.remove(id)) _selectedIds.add(id);
    });
  }

  /// 全选当前列表。
  void _selectAll(Set<String> currentIds) {
    setState(() {
      _selectedIds
        ..clear()
        ..addAll(currentIds);
    });
  }

  /// 取消全选。
  void _deselectAll() {
    setState(_selectedIds.clear);
  }

  /// 批量从当前合集移除，并清理不再被其它合集引用的音频。
  Future<void> _confirmBatchDelete(
    BuildContext context,
    Set<String> currentIds,
  ) async {
    // 与当前列表求交，剔除删除前可能已失效的选中项。
    final ids = _selectedIds.intersection(currentIds);
    if (ids.isEmpty) {
      _exitSelection();
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showConfirmDialog(
      context: context,
      title: l10n.removeFromCollectionBatchConfirm(ids.length),
      message: l10n.deleteLearningDataHint,
      icon: Icons.warning_amber_rounded,
      isDestructive: true,
      confirmLabel: l10n.delete,
      cancelLabel: l10n.cancel,
    );
    if (confirmed != true) return;
    await ref
        .read(collectionListProvider.notifier)
        .removeAudiosFromCollectionAndCleanupOrphans(widget.collectionId, ids);
    if (mounted) _exitSelection();
  }

  Widget _collectionTitle(Collection collection, AppLocalizations l10n) {
    final title = Text(
      collection.name,
      style: collectionTitleStyle(Theme.of(context)),
    );
    if (!collection.isCloudDrive) return title;
    void refresh() {
      _cloudRefreshKey.currentState?.show(atTop: true);
    }

    return Tooltip(
      message: l10n.cloudRefreshHint,
      child: Semantics(
        onTap: refresh,
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onDoubleTap: refresh,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Align(widthFactor: 1, child: title),
          ),
        ),
      ),
    );
  }

  Future<void> _refreshCloud({bool allowReconnect = true}) async {
    try {
      await ref.read(cloudSubscriptionsProvider).refresh(widget.collectionId);
      if (mounted) ref.invalidate(baiduConnectionProvider);
    } catch (error) {
      if (!mounted) return;
      ref.invalidate(baiduConnectionProvider);
      final failure = CloudFailure.from(error);
      if (failure.requiresReconnect && allowReconnect) {
        // 先结束下拉刷新动画，避免等待用户授权期间一直转圈。
        unawaited(_reconnectAndRefresh(failure));
        return;
      }
      showCloudFailure(context, failure);
    }
  }

  Future<void> _reconnectAndRefresh(CloudFailure reason) async {
    final accountId = ref
        .read(collectionListProvider)
        .rawCollections
        .where((c) => c.id == widget.collectionId)
        .firstOrNull
        ?.cloudFolder
        ?.accountId;
    final connected = await reconnectCloudAccount(
      context,
      accountId: accountId,
      reason: reason,
    );
    if (mounted && connected) {
      await _refreshCloud(allowReconnect: false);
    }
  }

  /// 刷新 podcast feed。
  ///
  /// 进入页面时走普通刷新，交给 repository 的通用刷新策略节流；
  /// 下拉时传 force=true 强制拉取 RSS。
  Future<void> _refreshPodcastFeed({required bool force}) async {
    if (force && mounted) {
      setState(() {
        _podcastRefreshState = _PodcastRefreshViewState.refreshing(
          DateTime.now(),
        );
      });
    }
    try {
      await ref
          .read(podcastRepositoryProvider)
          .refresh(widget.collectionId, force: force);
      if (!mounted || !force) return;
      setState(() {
        _podcastRefreshState = null;
      });
    } catch (e) {
      if (!mounted || !force) return;
      setState(() {
        _podcastRefreshState = null;
      });
      final l10n = AppLocalizations.of(context)!;
      showMessageToast(context, _formatPodcastRefreshError(l10n, e));
    }
  }

  String _formatPodcastRefreshError(AppLocalizations l10n, Object error) {
    if (error is PodcastFeedBlockedException) {
      return l10n.podcastRefreshFailed(l10n.podcastFeedBlocked);
    }
    final raw = error.toString();
    final message = raw
        .replaceFirst('PodcastParseException: ', '')
        .replaceFirst(RegExp(r'DioException \[[^\]]+\]:\s*'), '')
        .trim();
    return l10n.podcastRefreshFailed(message.isEmpty ? raw : message);
  }
}

class _PodcastRefreshViewState {
  final DateTime time;

  const _PodcastRefreshViewState._(this.time);

  factory _PodcastRefreshViewState.refreshing(DateTime time) =>
      _PodcastRefreshViewState._(time);
}

String? _podcastRefreshStatusText(
  AppLocalizations l10n,
  Collection collection,
  _PodcastRefreshViewState? state,
) {
  return podcastRefreshStatusText(l10n, collection, refreshingAt: state?.time);
}

/// Podcast 合集详情内容：顶部展示 Feed 元信息，下面复用音频列表。
class _PodcastCollectionBody extends StatelessWidget {
  final Collection collection;
  final List<AudioItem> audioItems;
  final bool guideFirstAudioMenu;
  final GuideStep menuGuideStep;
  final _PodcastRefreshViewState? refreshState;
  final Future<void> Function() onRefresh;

  /// 搜索模式下隐藏 Feed 摘要头部，把空间让给结果列表。
  final bool isSearching;
  final String searchQuery;
  final ScrollController scrollController;

  /// 搜索有关键词但无匹配时的空状态；为 null 时沿用原有空状态。
  final Widget? searchEmptyState;

  final GlobalKey<RefreshIndicatorState>? refreshKey;

  /// Feed 元信息与单集的加载状态，决定无单集时的空态文案。
  final CollectionContentStatus contentStatus;

  const _PodcastCollectionBody({
    this.refreshKey,
    required this.contentStatus,
    required this.collection,
    required this.audioItems,
    required this.guideFirstAudioMenu,
    required this.menuGuideStep,
    required this.refreshState,
    required this.onRefresh,
    required this.isSearching,
    required this.searchQuery,
    required this.scrollController,
    required this.searchEmptyState,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return RefreshIndicator(
      key: refreshKey,
      onRefresh: onRefresh,
      child: AudioListView(
        items: audioItems,
        collectionId: collection.id,
        guideFirstAudioMenu: guideFirstAudioMenu,
        menuGuideStep: menuGuideStep,
        header: isSearching || collection.isCloudDrive
            ? null
            : _PodcastFeedHeader(
                collection: collection,
                refreshState: refreshState,
              ),
        searchQuery: searchQuery,
        scrollPhysics: const AlwaysScrollableScrollPhysics(),
        scrollController: scrollController,
        emptyState:
            searchEmptyState ??
            ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                SizedBox(
                  height: MediaQuery.of(context).size.height * 0.5,
                  child: CollectionContentEmptyState(
                    status: contentStatus,
                    emptyText: collection.isCloudDrive
                        ? l10n.cloudEmpty
                        : l10n.communityCollectionEmpty,
                  ),
                ),
              ],
            ),
      ),
    );
  }
}

class _PodcastFeedHeader extends StatefulWidget {
  final Collection collection;
  final _PodcastRefreshViewState? refreshState;

  const _PodcastFeedHeader({
    required this.collection,
    required this.refreshState,
  });

  @override
  State<_PodcastFeedHeader> createState() => _PodcastFeedHeaderState();
}

class _PodcastFeedHeaderState extends State<_PodcastFeedHeader> {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final meta = _decodeMeta(widget.collection.podcastMetaJson);
    final description = meta?.description ?? widget.collection.description;

    return PodcastFeedSummaryHeader(
      imageUrl: null,
      description: description,
      moreLabel: l10n.podcastShowMore,
      showCover: false,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.m,
        vertical: AppSpacing.m,
      ),
      onTap: () => showPodcastFeedInfoSheet(
        context,
        widget.collection,
        refreshStatusText: _podcastRefreshStatusText(
          l10n,
          widget.collection,
          widget.refreshState,
        ),
      ),
    );
  }

  PodcastFeedMeta? _decodeMeta(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return PodcastFeedMeta.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }
}

/// 合集空状态视图
class _CollectionEmptyState extends StatelessWidget {
  final AppLocalizations l10n;
  final VoidCallback onAdd;

  const _CollectionEmptyState({required this.l10n, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.perm_media_outlined,
            size: 64,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(height: AppSpacing.m),
          Text(l10n.emptyCollection, style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.l),
          FilledButton.icon(
            onPressed: onAdd,
            icon: const SvgActionIcon(assetName: _addIconAsset),
            label: Text(l10n.addAudioToCollection),
          ),
        ],
      ),
    );
  }
}
