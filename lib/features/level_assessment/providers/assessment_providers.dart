import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../services/backend_dio.dart';
import '../../../services/reliable_http_downloader.dart';
import '../../../services/runtime_endpoint_router.dart';
import '../../onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import '../../user_region/user_region_providers.dart';
import '../data/assessment_question_api.dart';
import '../data/assessment_question_repository.dart';
import '../data/recent_question_store.dart';
import '../data/reminder_store.dart';

final assessmentReminderStoreProvider = Provider<ReminderStore>(
  (ref) => ReminderStore(ref.watch(sharedPreferencesProvider)),
);

final assessmentQuestionApiProvider =
    Provider<AssessmentQuestionRemoteDataSource>((ref) {
      final dio = createBackendDio(
        endpointRouter: runtimeEndpointRouter,
        apiLogTag: 'LEVEL_ASSESSMENT',
      );
      ref.onDispose(() => dio.close(force: true));
      return AssessmentQuestionApi(dio);
    });

final assessmentAudioDownloaderProvider = Provider<ReliableHttpDownloader>((
  ref,
) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 10),
    ),
  );
  ref.onDispose(() => dio.close(force: true));
  return DioReliableHttpDownloader(dio: dio);
});

typedef AssessmentQuestionRepositoryFactory =
    AssessmentQuestionRepository Function(String locale);

/// 每次测评创建一个仓库，由测评流程负责释放。
final assessmentQuestionRepositoryFactoryProvider =
    Provider<AssessmentQuestionRepositoryFactory>(
      (ref) =>
          (locale) => AssessmentQuestionRepository(
            api: ref.read(assessmentQuestionApiProvider),
            recent: RecentQuestionStore(ref.read(sharedPreferencesProvider)),
            downloader: ref.read(assessmentAudioDownloaderProvider),
            resolveTempDirectory: getTemporaryDirectory,
            locale: locale,
            isChinaUser: ref.read(isChinaUserProvider),
          ),
    );
