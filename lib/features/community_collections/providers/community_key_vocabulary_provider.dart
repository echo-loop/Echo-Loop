import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/app_logger.dart';
import '../data/community_collection_api.dart';
import '../data/community_collection_repository.dart';
import '../models/key_vocabulary.dart';

/// 社区素材的关键词汇，按本地素材 ID 读取。
///
/// 先给出本地缓存，再从服务端更新；有缓存时更新失败不影响显示。
/// 没有缓存且请求失败时进入错误状态，由界面提供重试，因此关闭自动重试。
final communityKeyVocabularyProvider = StreamProvider.autoDispose
    .family<List<KeyVocabulary>, String>(retry: (_, _) => null, (
      ref,
      audioItemId,
    ) async* {
      final repository = ref.watch(communityCollectionRepositoryProvider);
      final cancelToken = CancelToken();
      ref.onDispose(cancelToken.cancel);

      final cached = await repository.getCachedKeyVocabulary(audioItemId);
      if (cached != null) yield cached;
      if (cancelToken.isCancelled) return;
      try {
        yield await repository.refreshKeyVocabulary(
          audioItemId,
          cancelToken: cancelToken,
        );
      } on CommunityFileNotFound {
        // 文件已下架，服务端不再提供关键词汇。
        if (cached == null) yield const [];
      } catch (error) {
        if (cancelToken.isCancelled) return;
        AppLogger.log(
          'CommunityKeyVocabulary',
          '关键词汇更新失败 event=refresh_failed hasCache=${cached != null} '
              'error=$error',
        );
        if (cached == null) rethrow;
      }
    });
