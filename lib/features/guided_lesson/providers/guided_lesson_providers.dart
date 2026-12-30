import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/backend_dio.dart';
import '../../../services/runtime_endpoint_router.dart';
import '../../onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import '../data/guided_lesson_api.dart';
import '../data/guided_lesson_store.dart';

final guidedLessonStoreProvider = Provider<GuidedLessonStore>(
  (ref) => GuidedLessonStore(ref.watch(sharedPreferencesProvider)),
);

final guidedLessonApiProvider = Provider<GuidedLessonRemoteDataSource>((ref) {
  final dio = createBackendDio(
    endpointRouter: runtimeEndpointRouter,
    apiLogTag: 'GUIDED_LESSON',
  );
  ref.onDispose(() => dio.close(force: true));
  return GuidedLessonApi(dio);
});
