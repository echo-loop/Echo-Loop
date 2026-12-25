// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'community_collection_categories_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// 发现页的类别筛选项；先展示缓存，再用服务端数据更新。
///
/// 加载失败只影响筛选栏是否显示，不影响合集列表。

@ProviderFor(CommunityCollectionCategories)
final communityCollectionCategoriesProvider =
    CommunityCollectionCategoriesProvider._();

/// 发现页的类别筛选项；先展示缓存，再用服务端数据更新。
///
/// 加载失败只影响筛选栏是否显示，不影响合集列表。
final class CommunityCollectionCategoriesProvider
    extends
        $AsyncNotifierProvider<
          CommunityCollectionCategories,
          CommunityCollectionCategoryList
        > {
  /// 发现页的类别筛选项；先展示缓存，再用服务端数据更新。
  ///
  /// 加载失败只影响筛选栏是否显示，不影响合集列表。
  CommunityCollectionCategoriesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'communityCollectionCategoriesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$communityCollectionCategoriesHash();

  @$internal
  @override
  CommunityCollectionCategories create() => CommunityCollectionCategories();
}

String _$communityCollectionCategoriesHash() =>
    r'd8d81bdda2b8d1e20a5d3008c5814384f412607f';

/// 发现页的类别筛选项；先展示缓存，再用服务端数据更新。
///
/// 加载失败只影响筛选栏是否显示，不影响合集列表。

abstract class _$CommunityCollectionCategories
    extends $AsyncNotifier<CommunityCollectionCategoryList> {
  FutureOr<CommunityCollectionCategoryList> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<
              AsyncValue<CommunityCollectionCategoryList>,
              CommunityCollectionCategoryList
            >;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<CommunityCollectionCategoryList>,
                CommunityCollectionCategoryList
              >,
              AsyncValue<CommunityCollectionCategoryList>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
