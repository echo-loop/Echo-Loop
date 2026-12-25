// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'discover_community_collections_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// 获取公开社区合集的分页状态；页面只在滚动接近底部时加载下一页。
///
/// 每个类别各自保持分页状态，切换类别时互不覆盖；[categoryId] 为空表示全部合集。

@ProviderFor(DiscoverCommunityCollections)
final discoverCommunityCollectionsProvider =
    DiscoverCommunityCollectionsFamily._();

/// 获取公开社区合集的分页状态；页面只在滚动接近底部时加载下一页。
///
/// 每个类别各自保持分页状态，切换类别时互不覆盖；[categoryId] 为空表示全部合集。
final class DiscoverCommunityCollectionsProvider
    extends
        $AsyncNotifierProvider<
          DiscoverCommunityCollections,
          CommunityCollectionPagedState<PublicCollectionCatalogEntry>
        > {
  /// 获取公开社区合集的分页状态；页面只在滚动接近底部时加载下一页。
  ///
  /// 每个类别各自保持分页状态，切换类别时互不覆盖；[categoryId] 为空表示全部合集。
  DiscoverCommunityCollectionsProvider._({
    required DiscoverCommunityCollectionsFamily super.from,
    required String? super.argument,
  }) : super(
         retry: null,
         name: r'discoverCommunityCollectionsProvider',
         isAutoDispose: false,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$discoverCommunityCollectionsHash();

  @override
  String toString() {
    return r'discoverCommunityCollectionsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  DiscoverCommunityCollections create() => DiscoverCommunityCollections();

  @override
  bool operator ==(Object other) {
    return other is DiscoverCommunityCollectionsProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$discoverCommunityCollectionsHash() =>
    r'a237cbb33b0fe1dc4239e5331b3fa469e6a532c3';

/// 获取公开社区合集的分页状态；页面只在滚动接近底部时加载下一页。
///
/// 每个类别各自保持分页状态，切换类别时互不覆盖；[categoryId] 为空表示全部合集。

final class DiscoverCommunityCollectionsFamily extends $Family
    with
        $ClassFamilyOverride<
          DiscoverCommunityCollections,
          AsyncValue<
            CommunityCollectionPagedState<PublicCollectionCatalogEntry>
          >,
          CommunityCollectionPagedState<PublicCollectionCatalogEntry>,
          FutureOr<CommunityCollectionPagedState<PublicCollectionCatalogEntry>>,
          String?
        > {
  DiscoverCommunityCollectionsFamily._()
    : super(
        retry: null,
        name: r'discoverCommunityCollectionsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: false,
      );

  /// 获取公开社区合集的分页状态；页面只在滚动接近底部时加载下一页。
  ///
  /// 每个类别各自保持分页状态，切换类别时互不覆盖；[categoryId] 为空表示全部合集。

  DiscoverCommunityCollectionsProvider call([String? categoryId]) =>
      DiscoverCommunityCollectionsProvider._(argument: categoryId, from: this);

  @override
  String toString() => r'discoverCommunityCollectionsProvider';
}

/// 获取公开社区合集的分页状态；页面只在滚动接近底部时加载下一页。
///
/// 每个类别各自保持分页状态，切换类别时互不覆盖；[categoryId] 为空表示全部合集。

abstract class _$DiscoverCommunityCollections
    extends
        $AsyncNotifier<
          CommunityCollectionPagedState<PublicCollectionCatalogEntry>
        > {
  late final _$args = ref.$arg as String?;
  String? get categoryId => _$args;

  FutureOr<CommunityCollectionPagedState<PublicCollectionCatalogEntry>> build([
    String? categoryId,
  ]);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<
              AsyncValue<
                CommunityCollectionPagedState<PublicCollectionCatalogEntry>
              >,
              CommunityCollectionPagedState<PublicCollectionCatalogEntry>
            >;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<
                  CommunityCollectionPagedState<PublicCollectionCatalogEntry>
                >,
                CommunityCollectionPagedState<PublicCollectionCatalogEntry>
              >,
              AsyncValue<
                CommunityCollectionPagedState<PublicCollectionCatalogEntry>
              >,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
