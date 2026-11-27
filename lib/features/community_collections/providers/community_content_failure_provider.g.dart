// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'community_content_failure_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// 资料加载失败记录的 App 级存储，同步服务写入，资源库与详情页读取。

@ProviderFor(communityContentFailureStore)
final communityContentFailureStoreProvider =
    CommunityContentFailureStoreProvider._();

/// 资料加载失败记录的 App 级存储，同步服务写入，资源库与详情页读取。

final class CommunityContentFailureStoreProvider
    extends
        $FunctionalProvider<
          CommunityContentFailureStore,
          CommunityContentFailureStore,
          CommunityContentFailureStore
        >
    with $Provider<CommunityContentFailureStore> {
  /// 资料加载失败记录的 App 级存储，同步服务写入，资源库与详情页读取。
  CommunityContentFailureStoreProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'communityContentFailureStoreProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$communityContentFailureStoreHash();

  @$internal
  @override
  $ProviderElement<CommunityContentFailureStore> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  CommunityContentFailureStore create(Ref ref) {
    return communityContentFailureStore(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CommunityContentFailureStore value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CommunityContentFailureStore>(value),
    );
  }
}

String _$communityContentFailureStoreHash() =>
    r'117451962ccd60b5b69a821ff8f4c9ad11d24c99';

/// 资料加载失败的社区合集本地 ID（只读）。
///
/// 只依赖 [communityContentFailureStoreProvider]，不依赖同步服务，读取状态不会拉起数据库等依赖。
/// 记录仅在内存中保存，App 重启后由下一次同步重新判定。

@ProviderFor(CommunityContentFailures)
final communityContentFailuresProvider = CommunityContentFailuresProvider._();

/// 资料加载失败的社区合集本地 ID（只读）。
///
/// 只依赖 [communityContentFailureStoreProvider]，不依赖同步服务，读取状态不会拉起数据库等依赖。
/// 记录仅在内存中保存，App 重启后由下一次同步重新判定。
final class CommunityContentFailuresProvider
    extends $NotifierProvider<CommunityContentFailures, Set<String>> {
  /// 资料加载失败的社区合集本地 ID（只读）。
  ///
  /// 只依赖 [communityContentFailureStoreProvider]，不依赖同步服务，读取状态不会拉起数据库等依赖。
  /// 记录仅在内存中保存，App 重启后由下一次同步重新判定。
  CommunityContentFailuresProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'communityContentFailuresProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$communityContentFailuresHash();

  @$internal
  @override
  CommunityContentFailures create() => CommunityContentFailures();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Set<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Set<String>>(value),
    );
  }
}

String _$communityContentFailuresHash() =>
    r'c34d821a12401c06a0a24fea36497b1f9bdc4094';

/// 资料加载失败的社区合集本地 ID（只读）。
///
/// 只依赖 [communityContentFailureStoreProvider]，不依赖同步服务，读取状态不会拉起数据库等依赖。
/// 记录仅在内存中保存，App 重启后由下一次同步重新判定。

abstract class _$CommunityContentFailures extends $Notifier<Set<String>> {
  Set<String> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Set<String>, Set<String>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Set<String>, Set<String>>,
              Set<String>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
