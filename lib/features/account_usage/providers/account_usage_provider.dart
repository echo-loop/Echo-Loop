import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/backend_dio.dart';
import '../../../services/runtime_endpoint_router.dart';
import '../../auth/providers/auth_providers.dart';
import '../data/account_usage_api.dart';

final accountUsageApiProvider = Provider<AccountUsageRemoteDataSource>((ref) {
  final dio = createAuthenticatedBackendDio(
    tokenCoordinator: ref.read(supabaseTokenCoordinatorProvider),
    endpointRouter: runtimeEndpointRouter,
    apiLogTag: 'ACCOUNT_USAGE',
  );
  ref.onDispose(() => dio.close(force: true));
  return AccountUsageApi(dio);
});
