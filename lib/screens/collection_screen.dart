// 合集列表页面及可复用组件
//
// 原 CollectionScreen 保留用于 import，
// 内部组件（排序按钮、列表/网格视图、空状态、对话框）
// 导出供 LibraryScreen 复用。
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/collection_cover/collection_cover_image.dart';
import '../features/collection_cover/local_collection_dialog.dart';
import '../features/community_collections/models/community_asset_url.dart';
import '../features/community_collections/providers/community_content_failure_provider.dart';
import '../features/community_collections/providers/community_enrollment_provider.dart';
import '../features/community_collections/widgets/community_badge.dart';
import '../widgets/import_audio_sheet.dart';
import '../features/remote_config/remote_config.dart';
import '../features/remote_config/remote_config_providers.dart';
import '../features/auth/sign_in_required_dialog.dart';
import '../features/podcast/podcast_info_sheet.dart';
import '../features/user_region/user_region_providers.dart';
import '../features/user_sync/providers/user_sync_providers.dart';
import '../models/collection.dart';
import '../models/collection_resource_time.dart';
import '../models/collection_content_status.dart';
import '../providers/audio_library_provider.dart';
import '../providers/collection_provider.dart';
import '../l10n/app_localizations.dart';
import '../router/app_router.dart';
import '../services/app_logger.dart';
import '../services/app_network_image_cache.dart';
import '../theme/app_theme.dart';
import '../theme/list_item_text_styles.dart';
import '../utils/time_format.dart';
import '../widgets/app_toast.dart';
import '../widgets/common/app_popup_menu.dart';
import '../widgets/common/reorderable_group_list.dart';
import '../widgets/common/svg_action_icon.dart';
import '../widgets/dialogs/confirm_dialog.dart';
import '../widgets/dialogs/text_input_dialog.dart';
import '../widgets/guide_flow.dart';
import '../widgets/search_highlight_text.dart';

/// 合集排序按钮（公开供 LibraryScreen 使用）
class CollectionSortButton extends ConsumerWidget {
  const CollectionSortButton({super.key, this.onManualSortSelected});

  /// 选择「手动排序」后回调，由页面进入拖拽模式。已是手动排序时再次选择同样触发。
  final VoidCallback? onManualSortSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    return PopupMenuButton<CollectionSortType>(
      icon: const SvgActionIcon(assetName: 'assets/icon/sort.svg'),
      onSelected: (type) {
        ref.read(collectionListProvider.notifier).setSortType(type);
        if (type == CollectionSortType.manual) onManualSortSelected?.call();
      },
      itemBuilder: (context) {
        final current = ref.read(collectionListProvider).sortType;
        return [
          _sortMenuItem(
            context,
            l10n.sortByNameAsc,
            CollectionSortType.nameAsc,
            current,
          ),
          _sortMenuItem(
            context,
            l10n.sortByNameDesc,
            CollectionSortType.nameDesc,
            current,
          ),
          _sortMenuItem(
            context,
            l10n.sortByDateAsc,
            CollectionSortType.dateAsc,
            current,
          ),
          _sortMenuItem(
            context,
            l10n.sortByDateDesc,
            CollectionSortType.dateDesc,
            current,
          ),
          _sortMenuItem(
            context,
            l10n.sortManual,
            CollectionSortType.manual,
            current,
          ),
        ];
      },
    );
  }

  PopupMenuItem<CollectionSortType> _sortMenuItem(
    BuildContext context,
    String label,
    CollectionSortType type,
    CollectionSortType current,
  ) {
    return appPopupMenuItem(
      context,
      value: type,
      label: label,
      selected: type == current,
    );
  }
}

/// 合集空状态视图
class CollectionEmptyState extends StatelessWidget {
  const CollectionEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.collections_bookmark_outlined,
            size: 64,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(height: AppSpacing.m),
          Text(
            l10n.noCollectionsYet,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: AppSpacing.s),
          Text(
            l10n.tapToCreateCollection,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.l),
          FilledButton.icon(
            onPressed: () => showCreateCollectionDialog(context),
            icon: const SvgActionIcon(assetName: 'assets/icon/plus.svg'),
            label: Text(l10n.createCollection),
          ),
        ],
      ),
    );
  }
}

/// 合集列表视图
class CollectionListView extends ConsumerStatefulWidget {
  final List<Collection> collections;
  final GuideStep? firstItemStep;
  final GuideStep? firstMenuStep;

  /// 搜索原始输入，用于合集名称高亮；为空时不高亮。
  final String searchQuery;

  /// 嵌入到其它可滚动组件中（如资源库搜索结果头部）时设为 true，列表按内容高度收缩。
  final bool shrinkWrap;

  /// 与 [shrinkWrap] 配合使用，嵌入时传入 [NeverScrollableScrollPhysics] 交由外层滚动。
  final ScrollPhysics? physics;

  /// 普通列表与排序列表共用的滚动位置存储键，切换模式时保持位置。
  final PageStorageKey<String>? scrollStorageKey;

  /// 手动排序回调，参数为完整的新顺序；非 null 时进入拖拽排序模式。
  final ValueChanged<List<Collection>>? onReordered;

  const CollectionListView({
    super.key,
    required this.collections,
    this.firstItemStep,
    this.firstMenuStep,
    this.searchQuery = '',
    this.shrinkWrap = false,
    this.physics,
    this.scrollStorageKey,
    this.onReordered,
  });

  @override
  ConsumerState<CollectionListView> createState() => _CollectionListViewState();
}

class _CollectionListViewState extends ConsumerState<CollectionListView> {
  static const _resourceTimeLogTag = '合集资源时间';
  static const _listPadding = EdgeInsets.symmetric(vertical: 8);

  final Map<String, String> _lastLoggedDiagnostics = {};
  late final ProviderSubscription<CollectionState> _collectionSubscription;
  late final ProviderSubscription<AudioLibraryState> _audioSubscription;
  bool _diagnosticLogScheduled = false;

  @override
  void initState() {
    super.initState();
    _collectionSubscription = ref.listenManual(
      collectionListProvider,
      (_, _) => _scheduleDiagnosticLog(),
    );
    _audioSubscription = ref.listenManual(
      audioLibraryProvider,
      (_, _) => _scheduleDiagnosticLog(),
    );
    _scheduleDiagnosticLog();
  }

  @override
  void didUpdateWidget(covariant CollectionListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scheduleDiagnosticLog();
  }

  @override
  void dispose() {
    _collectionSubscription.close();
    _audioSubscription.close();
    super.dispose();
  }

  void _scheduleDiagnosticLog() {
    if (_diagnosticLogScheduled) return;
    _diagnosticLogScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _diagnosticLogScheduled = false;
      if (mounted) _logResourceTimes();
    });
  }

  void _logResourceTimes() {
    final collectionState = ref.read(collectionListProvider);
    final audioItemsById = {
      for (final item in ref.read(audioLibraryProvider).audioItems)
        item.id: item,
    };
    final l10n = AppLocalizations.of(context)!;
    final visibleCollectionIds = <String>{};

    for (final collection in widget.collections) {
      visibleCollectionIds.add(collection.id);
      final resourceIds = collectionState.getAudioIds(collection.id);
      final resourceTime = latestCollectionResourceTime(
        resourceIds: resourceIds,
        audioItemsById: audioItemsById,
      );
      final displayText = resourceTime == null
          ? '隐藏更新时间'
          : l10n.updatedOn(formatTimeAgo(context, resourceTime.date));
      final dateBasis = switch (resourceTime?.usesOriginalDate) {
        true => '发布日期',
        false when resourceTime != null => '添加时间',
        _ => '无可用资源时间',
      };
      final message =
          '卡片时间已计算 collectionId=${collection.id} '
          'source=${collection.source.storageValue} '
          'resourceCount=${resourceTime?.resourceCount ?? resourceIds.length} '
          'matchedCount=${resourceTime?.matchedResourceCount ?? 0} '
          'missingCount=${resourceIds.length - (resourceTime?.matchedResourceCount ?? 0)} '
          'originalDateCount=${resourceTime?.originalDateCount ?? 0} '
          'addedDateFallbackCount=${resourceTime?.addedDateFallbackCount ?? 0} '
          'dateBasis=$dateBasis '
          'latestResourceAt=${resourceTime?.date.toIso8601String() ?? "(null)"} '
          'collectionUpdatedAt=${collection.updatedAt.toIso8601String()} '
          'displayText="$displayText"';
      if (_lastLoggedDiagnostics[collection.id] == message) continue;
      _lastLoggedDiagnostics[collection.id] = message;
      AppLogger.log(_resourceTimeLogTag, message);
    }

    _lastLoggedDiagnostics.removeWhere(
      (collectionId, _) => !visibleCollectionIds.contains(collectionId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final collectionState = ref.watch(collectionListProvider);
    final audioItemsById = {
      for (final item in ref.watch(audioLibraryProvider).audioItems)
        item.id: item,
    };
    Widget buildTile(
      Collection collection, {
      GuideStep? itemStep,
      GuideStep? menuStep,
      Widget? dragHandle,
    }) {
      return _CollectionListTile(
        key: ValueKey(collection.id),
        collection: collection,
        audioCount: collectionState.getAudioCount(collection.id),
        resourceTime: latestCollectionResourceTime(
          resourceIds: collectionState.getAudioIds(collection.id),
          audioItemsById: audioItemsById,
        ),
        itemStep: itemStep,
        menuStep: menuStep,
        searchQuery: widget.searchQuery,
        dragHandle: dragHandle,
      );
    }

    if (widget.onReordered case final onReordered?) {
      return ReorderableGroupList<Collection>(
        key: widget.scrollStorageKey,
        padding: _listPadding,
        itemMargin: _CollectionListTile.cardMargin,
        groups: [
          widget.collections.where((c) => c.isPinned).toList(),
          widget.collections.where((c) => !c.isPinned).toList(),
        ],
        idOf: (collection) => collection.id,
        itemBuilder: (context, collection, dragHandle) =>
            buildTile(collection, dragHandle: dragHandle),
        onReordered: onReordered,
      );
    }
    return ListView.builder(
      key: widget.scrollStorageKey,
      // 横向 padding 为 0：卡片自己有 horizontal 12 的 margin，避免 8+12=20
      // 的双重内缩导致和顶部 DiscoverEntryBanner（horizontal 12）错位
      padding: _listPadding,
      shrinkWrap: widget.shrinkWrap,
      physics: widget.physics,
      itemCount: widget.collections.length,
      itemBuilder: (context, index) {
        final isFirst = index == 0;
        final collection = widget.collections[index];
        return buildTile(
          collection,
          itemStep: isFirst ? widget.firstItemStep : null,
          menuStep: isFirst ? widget.firstMenuStep : null,
        );
      },
    );
  }
}

/// 显示创建合集入口（公开供 LibraryScreen 使用）
///
/// 底部 sheet 只负责选择类型：新建本地合集关闭 sheet 后弹出名称 + 封面对话框，
/// 发现资源进入发现页（Podcast 订阅入口位于发现页内）。
void showCreateCollectionDialog(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _CreateCollectionTypeSheet(),
  );
}

class _CreateCollectionTypeSheet extends StatefulWidget {
  const _CreateCollectionTypeSheet();
  @override
  State<_CreateCollectionTypeSheet> createState() =>
      _CreateCollectionTypeSheetState();
}

class _CreateCollectionTypeSheetState
    extends State<_CreateCollectionTypeSheet> {
  bool choosingDrive = false;

  Future<void> _chooseBaiduFolder() async {
    final id = await chooseCloudFolder(context);
    if (!mounted || id == null) return;
    final router = GoRouter.of(context);
    Navigator.pop(context);
    router.push(AppRoutes.collectionDetail(id));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CollectionSheetHeader(
              title: choosingDrive ? l10n.cloudCreate : l10n.createCollection,
              onBack: choosingDrive
                  ? () => setState(() => choosingDrive = false)
                  : null,
              onClose: () => Navigator.pop(context),
            ),
            const SizedBox(height: AppSpacing.s),
            if (choosingDrive)
              CloudDriveSourcePanel(onBaiduNetdisk: _chooseBaiduFolder)
            else
              _CollectionTypePanel(
                onCloud: () => setState(() => choosingDrive = true),
                key: const ValueKey('choose-collection-type'),
                onLocal: () => _openLocalCollectionDialog(context),
                onDiscover: () => _openDiscoverResources(context),
              ),
          ],
        ),
      ),
    );
  }

  /// 「新建合集」：关闭本 sheet，在其所在 Navigator 上弹出名称 + 封面对话框。
  void _openLocalCollectionDialog(BuildContext context) {
    final navigator = Navigator.of(context);
    navigator.pop();
    showLocalCollectionDialog(navigator.context);
  }

  /// 「发现资源」：关闭本 sheet 并进入发现页，与资源库顶部入口保持一致。
  void _openDiscoverResources(BuildContext context) {
    Navigator.pop(context);
    context.push(AppRoutes.discoverResources);
  }
}

class _CollectionSheetHeader extends StatelessWidget {
  const _CollectionSheetHeader({
    required this.title,
    required this.onClose,
    this.onBack,
  });

  final String title;
  final VoidCallback onClose;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          SizedBox(
            width: 40,
            height: 40,
            child: onBack != null
                ? BackButton(onPressed: onBack)
                : IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: onClose,
                    tooltip: MaterialLocalizations.of(context)
                        .closeButtonTooltip,
                  ),
          ),
          Expanded(
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 40, height: 40),
        ],
      ),
    );
  }
}

class _CollectionTypePanel extends StatelessWidget {
  const _CollectionTypePanel({
    super.key,
    required this.onLocal,
    required this.onDiscover,
    required this.onCloud,
  });

  final VoidCallback onLocal;
  final VoidCallback onDiscover;
  final VoidCallback onCloud;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CollectionOptionTile(
          key: const ValueKey('collection-option-discover'),
          icon: Icons.auto_awesome_rounded,
          title: l10n.discoverEntryTitleA,
          description: l10n.discoverEntrySubtitleA,
          onTap: onDiscover,
        ),
        const SizedBox(height: 12),
        _CollectionOptionTile(
          key: const ValueKey('collection-option-local'),
          icon: Icons.create_new_folder_outlined,
          title: l10n.newCollectionOptionTitle,
          onTap: onLocal,
        ),
        Consumer(
          builder: (context, ref, _) =>
              ref.watch(
                remoteFeatureEnabledProvider(RemoteFeature.cloudDriveImport),
              )
              ? Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: _CollectionOptionTile(
                    key: const ValueKey('collection-option-cloud'),
                    icon: Icons.cloud_outlined,
                    title: l10n.cloudCreate,
                    onTap: onCloud,
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _CollectionOptionTile extends StatelessWidget {
  const _CollectionOptionTile({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Material(
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.36),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              SizedBox(
                width: 40,
                height: 40,
                child: Icon(icon, color: colorScheme.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (description case final description?) ...[
                      const SizedBox(height: 3),
                      Text(
                        description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _buildCollectionPinIcon({required bool isPinned}) {
  return Transform.rotate(
    angle: 0.52,
    child: SvgActionIcon(
      assetName: 'assets/icon/pin.svg',
      size: 18,
      color: isPinned ? AppTheme.pinColor : null,
    ),
  );
}

/// 列表项
class _CollectionListTile extends ConsumerWidget {
  final Collection collection;
  final int audioCount;
  final CollectionResourceTime? resourceTime;
  final GuideStep? itemStep;
  final GuideStep? menuStep;
  final String searchQuery;

  /// 手动排序模式下的拖动手柄，替代右侧菜单；非 null 时点击不打开合集。
  final Widget? dragHandle;

  const _CollectionListTile({
    super.key,
    required this.collection,
    required this.audioCount,
    required this.resourceTime,
    this.itemStep,
    this.menuStep,
    this.searchQuery = '',
    this.dragHandle,
  });

  static const Key _kListMenuHitAreaKey = Key('collection_list_menu_hit_area');
  static const double _kTrailingMenuWidth = 60;
  static const cardMargin = EdgeInsets.symmetric(horizontal: 12, vertical: 3);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final isChinaUser = ref.watch(isChinaUserProvider);
    final contentStatus = collectionContentStatus(
      collection,
      failedCommunityIds: ref.watch(communityContentFailuresProvider),
    );
    final theme = Theme.of(context);
    final pinnedHighlightColor = theme.colorScheme.primary.withValues(
      alpha: 0.06,
    );
    final searchDescription = buildSearchDescriptionLine(
      description: collection.description,
      searchQuery: searchQuery,
      theme: theme,
    );
    final resourceDate = resourceTime?.date;
    final metadataLine = resourceDate == null
        ? l10n.audioCount(audioCount)
        : '${l10n.audioCount(audioCount)} · ${l10n.updatedOn(formatTimeAgo(context, resourceDate))}';
    final card = Card(
      // margin 与 Discover 卡片保持一致
      margin: cardMargin,
      color: collection.isPinned ? pinnedHighlightColor : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: dragHandle == null ? () => _openCollection(context) : null,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _buildLeadingIcon(theme, isChinaUser),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SearchHighlightText(
                              text: collection.name,
                              searchQuery: searchQuery,
                              style: collectionTitleStyle(theme),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (searchDescription != null) ...[
                              const SizedBox(height: 4),
                              searchDescription,
                            ],
                            const SizedBox(height: 4),
                            Text(
                              metadataLine,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                CollectionSourceCornerBadge(
                                  source: collection.source,
                                  isDeprecated: collection.isDeprecated,
                                ),
                                if (collection.isPodcast &&
                                    contentStatus ==
                                        CollectionContentStatus.loading)
                                  Text(
                                    l10n.collectionContentLoading,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                if (contentStatus ==
                                    CollectionContentStatus.failed)
                                  _RefreshFailedChip(
                                    label: collection.isPodcast
                                        ? l10n.podcastRefreshFailedBadge
                                        : l10n.collectionContentLoadFailedBadge,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (dragHandle != null)
                SizedBox(width: _kTrailingMenuWidth, child: dragHandle)
              else
                _wrapWithGuideTarget(
                  menuStep,
                  SizedBox(
                    width: _kTrailingMenuWidth,
                    child: PopupMenuButton<String>(
                      key: _kListMenuHitAreaKey,
                      padding: EdgeInsets.zero,
                      child: Center(
                        child: Icon(
                          Icons.more_horiz,
                          size: 18,
                          color: theme.colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.5,
                          ),
                        ),
                      ),
                      itemBuilder: (context) => collection.isSubscription
                          ? _buildPodcastMenuItems(
                              context,
                              collection,
                              l10n,
                              theme,
                            )
                          : collection.isCommunity
                          ? _buildCommunityMenuItems(
                              context,
                              collection,
                              l10n,
                              theme,
                            )
                          : _buildLocalMenuItems(
                              context,
                              collection,
                              l10n,
                              theme,
                            ),
                      onSelected: (value) {
                        if (value == 'togglePin') {
                          ref
                              .read(collectionListProvider.notifier)
                              .togglePin(collection.id);
                        } else if (value == 'rename') {
                          _showRenameCollectionDialog(context, ref, collection);
                        } else if (value == 'edit') {
                          showLocalCollectionDialog(
                            context,
                            collection: collection,
                          );
                        } else if (value == 'delete') {
                          _showDeleteConfirmDialog(context, ref, collection);
                        } else if (value == 'removeCommunity') {
                          _showRemoveCommunityConfirmDialog(
                            context,
                            ref,
                            collection,
                          );
                        } else if (value == 'podcastDetails') {
                          showPodcastFeedInfoSheet(
                            context,
                            collection,
                            refreshStatusText: podcastRefreshStatusText(
                              l10n,
                              collection,
                            ),
                          );
                        } else if (value == 'podcastUnsubscribe') {
                          _showPodcastUnsubscribeDialog(
                            context,
                            ref,
                            collection,
                          );
                        }
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return _wrapWithGuideTarget(itemStep, card);
  }

  void _openCollection(BuildContext context) {
    context.push(AppRoutes.collectionDetail(collection.id));
  }

  /// 左侧 leading（尺寸 / 样式与 Discover 卡片完全一致）：
  /// - 社区合集且有 coverUrl：网络封面图（BoxFit.contain）
  /// - Podcast 合集且有 coverUrl：网络封面图（BoxFit.cover）
  /// - 本地与网盘合集：用户设置的封面，未设置时渐变背景 + 合集名首字
  /// - 其它情况：渐变背景 + 合集名首字母或 Podcast 图标
  Widget _buildLeadingIcon(ThemeData theme, bool isChinaUser) {
    const size = 56.0;
    if (collection.canEditCover) {
      return LocalCollectionCover(collection: collection, size: size);
    }
    final coverUrl = collection.isCommunity
        ? communityAssetUrlForRegion(
            globalUrl: collection.coverUrl,
            chinaUrl: collection.coverUrlChina,
            isChinaUser: isChinaUser,
          )
        : collection.coverUrl;

    // podcast 合集：有封面显示封面图，否则用 podcast 图标。
    final Widget icon;
    if (collection.isPodcast) {
      if (coverUrl != null && coverUrl.isNotEmpty) {
        icon = ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: CachedNetworkImage(
            imageUrl: coverUrl,
            cacheManager: AppNetworkImageCache.instance,
            width: size,
            height: size,
            fit: BoxFit.cover,
            // 缓存命中时立即显示，去掉默认 500ms 淡入造成的延迟感
            fadeInDuration: Duration.zero,
            placeholderFadeInDuration: Duration.zero,
            placeholder: (_, __) => _podcastIconPlaceholder(theme, size),
            errorWidget: (_, __, ___) => _podcastIconPlaceholder(theme, size),
          ),
        );
      } else {
        icon = _podcastIconPlaceholder(theme, size);
      }
    } else {
      icon = (collection.isCommunity && coverUrl != null && coverUrl.isNotEmpty)
          ? ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: CachedNetworkImage(
                imageUrl: coverUrl,
                cacheManager: AppNetworkImageCache.instance,
                width: size,
                height: size,
                fit: BoxFit.contain,
                // 缓存命中时立即显示，去掉默认 500ms 淡入造成的延迟感
                fadeInDuration: Duration.zero,
                placeholderFadeInDuration: Duration.zero,
                placeholder: (_, __) => CollectionLetterPlaceholder(
                  name: collection.name,
                  size: size,
                ),
                errorWidget: (_, __, ___) => CollectionLetterPlaceholder(
                  name: collection.name,
                  size: size,
                ),
              ),
            )
          : CollectionLetterPlaceholder(name: collection.name, size: size);
    }

    return icon;
  }

  Widget _podcastIconPlaceholder(ThemeData theme, double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: theme.colorScheme.secondaryContainer,
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.podcasts_rounded,
        size: 28,
        color: theme.colorScheme.onSecondaryContainer,
      ),
    );
  }
}

/// 合集资料加载失败的短标记（播客刷新失败、社区资料加载失败共用）。
class _RefreshFailedChip extends StatelessWidget {
  final String label;

  const _RefreshFailedChip({required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.error;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.warning_amber_rounded, size: 13, color: color),
              const SizedBox(width: 4),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 可选包装成 GuideTarget：step 为 null 时直接返回 child。
Widget _wrapWithGuideTarget(GuideStep? step, Widget child) {
  if (step == null) return child;
  return GuideTarget(step: step, child: child);
}

// ===== 公共辅助方法 =====

/// 重命名合集对话框
void _showRenameCollectionDialog(
  BuildContext context,
  WidgetRef ref,
  Collection collection,
) async {
  final l10n = AppLocalizations.of(context)!;

  final name = await showTextInputDialog(
    context: context,
    title: l10n.renameCollection,
    labelText: l10n.collectionName,
    initialValue: collection.name,
    confirmLabel: l10n.ok,
    cancelLabel: l10n.cancel,
  );

  if (name != null) {
    ref
        .read(collectionListProvider.notifier)
        .renameCollection(collection.id, name);
  }
}

/// 删除本地合集，并彻底删除只属于该合集的音频；其他合集中也有的音频保留。
void _showDeleteConfirmDialog(
  BuildContext context,
  WidgetRef ref,
  Collection collection,
) async {
  final hasAudio = ref
      .read(collectionListProvider)
      .getAudioIds(collection.id)
      .isNotEmpty;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (_) =>
        _DeleteCollectionDialog(name: collection.name, hasAudio: hasAudio),
  );

  if (confirmed != true) return;
  await ref
      .read(collectionListProvider.notifier)
      .deleteCollectionWithAudios(collection.id);
}

/// 合集删除确认弹窗：合集非空时提醒材料及学习记录会一并删除，其他合集不受影响。
///
/// 返回值：`true` 表示确认删除，`null` 表示取消。
/// 风格与合集详情页批量删除弹窗（[_BatchDeleteDialog]）保持一致。
class _DeleteCollectionDialog extends StatelessWidget {
  const _DeleteCollectionDialog({required this.name, required this.hasAudio});

  final String name;

  /// 合集内是否有音频；空合集无需提示音频去留。
  final bool hasAudio;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AlertDialog(
      icon: Icon(Icons.warning_amber_rounded, color: colorScheme.error),
      title: Text(l10n.deleteCollection),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.deleteCollectionConfirm(name)),
          if (hasAudio) ...[
            const SizedBox(height: 10),
            Text(
              l10n.deleteCollectionDeleteAudioHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.error,
            foregroundColor: colorScheme.onError,
          ),
          child: Text(l10n.delete),
        ),
      ],
    );
  }
}

/// 从我的合集移除社区合集（彻底清空音频/字幕/学习记录）
void _showRemoveCommunityConfirmDialog(
  BuildContext context,
  WidgetRef ref,
  Collection collection,
) async {
  final l10n = AppLocalizations.of(context)!;

  final signedIn = await ensureSignedInForAction(
    context: context,
    ref: ref,
    title: l10n.communityCollectionSignInRequiredTitle,
    message: l10n.communityCollectionSignInRequiredMessage,
  );
  if (!signedIn || !context.mounted) return;
  final confirmed = await showConfirmDialog(
    context: context,
    title: l10n.removeCommunityConfirmTitle(collection.name),
    message: l10n.removeCommunityConfirmMessage,
    icon: Icons.warning_amber_rounded,
    isDestructive: true,
    confirmLabel: l10n.removeCommunityConfirmConfirm,
    cancelLabel: l10n.cancel,
  );

  if (confirmed != true || !context.mounted) return;
  try {
    await ref.read(communityEnrollmentProvider.notifier).remove(collection.id);
  } catch (_) {
    // 异常已由 CommunityEnrollment.remove 记录到诊断日志，这里只负责提示用户。
    if (context.mounted) {
      showAppToast(
        overlayState: Overlay.of(context, rootOverlay: true),
        message: l10n.userSyncFailed,
      );
    }
  }
}

/// 本地合集（source='local'）的菜单项：pin/unpin 切换 / 编辑（名称与封面）/ 删除。
List<PopupMenuEntry<String>> _buildLocalMenuItems(
  BuildContext context,
  Collection collection,
  AppLocalizations l10n,
  ThemeData theme,
) {
  return [
    appPopupMenuItem(
      context,
      value: 'togglePin',
      icon: _buildCollectionPinIcon(isPinned: collection.isPinned),
      label: collection.isPinned ? l10n.unpinCollection : l10n.pinCollection,
    ),
    appPopupMenuItem(
      context,
      value: 'edit',
      icon: const SvgActionIcon(assetName: 'assets/icon/edit.svg', size: 20),
      label: l10n.editCollection,
    ),
    const PopupMenuDivider(height: 10),
    appPopupMenuItem(
      context,
      value: 'delete',
      icon: SvgActionIcon(
        assetName: 'assets/icon/trash-bin.svg',
        size: 20,
        color: theme.colorScheme.error,
      ),
      label: l10n.delete,
      destructive: true,
    ),
  ];
}

/// 社区合集菜单项：pin（允许）/ 从我的合集移除（彻底清空）；
/// 不允许重命名、不允许删除合集内的音频。
List<PopupMenuEntry<String>> _buildCommunityMenuItems(
  BuildContext context,
  Collection collection,
  AppLocalizations l10n,
  ThemeData theme,
) {
  return [
    appPopupMenuItem(
      context,
      value: 'togglePin',
      icon: _buildCollectionPinIcon(isPinned: collection.isPinned),
      label: collection.isPinned ? l10n.unpinCollection : l10n.pinCollection,
    ),
    const PopupMenuDivider(height: 10),
    appPopupMenuItem(
      context,
      value: 'removeCommunity',
      icon: Icon(
        Icons.remove_circle_outline,
        size: 20,
        color: theme.colorScheme.error,
      ),
      label: l10n.removeFromMyCollections,
      destructive: true,
    ),
  ];
}

/// Podcast 合集菜单项：pin / 重命名 / 详情 / 退订（彻底清空）。
List<PopupMenuEntry<String>> _buildPodcastMenuItems(
  BuildContext context,
  Collection collection,
  AppLocalizations l10n,
  ThemeData theme,
) {
  return [
    appPopupMenuItem(
      context,
      value: 'togglePin',
      icon: _buildCollectionPinIcon(isPinned: collection.isPinned),
      label: collection.isPinned ? l10n.unpinCollection : l10n.pinCollection,
    ),
    appPopupMenuItem(
      context,
      value: collection.canEditCover ? 'edit' : 'rename',
      icon: const SvgActionIcon(assetName: 'assets/icon/edit.svg', size: 20),
      label: collection.canEditCover
          ? l10n.editCollection
          : l10n.renameCollection,
    ),
    if (collection.isPodcast)
      appPopupMenuItem(
        context,
        value: 'podcastDetails',
        icon: const Icon(Icons.info_outline, size: 20),
        label: l10n.podcastDetails,
      ),
    const PopupMenuDivider(height: 10),
    appPopupMenuItem(
      context,
      value: 'podcastUnsubscribe',
      icon: Icon(
        Icons.remove_circle_outline,
        size: 20,
        color: theme.colorScheme.error,
      ),
      label: l10n.podcastUnsubscribe,
      destructive: true,
    ),
  ];
}

/// 退订 podcast 合集（彻底清理单集记录、已下载文件与关联数据后删除合集）。
Future<void> _showPodcastUnsubscribeDialog(
  BuildContext context,
  WidgetRef ref,
  Collection collection,
) async {
  final l10n = AppLocalizations.of(context)!;
  final confirmed = await showConfirmDialog(
    context: context,
    title: l10n.podcastUnsubscribeConfirmTitle(collection.name),
    message: collection.isCloudDrive
        ? l10n.cloudRemove
        : l10n.podcastUnsubscribeConfirmMessage,
    icon: Icons.warning_amber_rounded,
    isDestructive: true,
    confirmLabel: l10n.podcastUnsubscribe,
    cancelLabel: l10n.cancel,
  );
  if (confirmed != true || !context.mounted) return;
  try {
    await ref
        .read(userSyncServiceProvider)
        .unsubscribeFeedCollection(collection.id);
  } catch (_) {
    if (!context.mounted) return;
    showAppToast(
      overlayState: Overlay.of(context, rootOverlay: true),
      message: l10n.userSyncFailed,
    );
  }
}
