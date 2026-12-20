import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/api_config.dart';
import '../features/auth/providers/auth_providers.dart';
import '../services/app_logger.dart';
import '../services/backend_dio.dart';
import '../services/feedback.dart';
import '../services/runtime_endpoint_router.dart';

enum FeedbackPhase { idle, packing, uploading, confirming, failed }

typedef FeedbackState = ({FeedbackPhase phase, double progress});
final feedbackProvider = NotifierProvider<FeedbackNotifier, FeedbackState>(
  FeedbackNotifier.new,
);

class FeedbackNotifier extends Notifier<FeedbackState> {
  UploadedFeedback? _pending;
  String _description = '';
  List<FeedbackAttachment> _files = const [];
  String get description => _description;
  List<FeedbackAttachment> get files => _files;

  @override
  FeedbackState build() {
    ref.watch(
      supabaseSessionProvider.select((session) => session.value?.user.id),
    );
    _pending = null;
    _description = '';
    _files = const [];
    return (phase: FeedbackPhase.idle, progress: 0.0);
  }

  Future<bool> submit(
    String text,
    List<FeedbackAttachment> attachments,
    Future<String> feedbackHeader,
  ) async {
    if (state.phase != FeedbackPhase.idle &&
        state.phase != FeedbackPhase.failed) {
      return false;
    }
    if (text != _description || !listEquals(attachments, _files)) {
      _pending = null;
    }
    _description = text;
    _files = List.unmodifiable(attachments);
    state = (phase: FeedbackPhase.packing, progress: 0.0);
    final owner = ref;
    final api = createAuthenticatedBackendDio(
      baseUrl: apiBaseUrl,
      endpointRouter: runtimeEndpointRouter,
      tokenCoordinator: ref.read(supabaseTokenCoordinatorProvider),
      logBodies: false,
    );
    try {
      final header = await feedbackHeader;
      if (!owner.mounted) return false;
      final report =
          _pending ??
          await uploadFeedback(api, '$header\n\n$text', _files, (double value) {
            if (owner.mounted) {
              state = (phase: FeedbackPhase.uploading, progress: value);
            }
          });
      if (!owner.mounted) return false;
      _pending = report;
      state = (phase: FeedbackPhase.confirming, progress: 1.0);
      await confirmFeedback(api, report);
      if (!owner.mounted) return false;
      _pending = null;
      _description = '';
      _files = const [];
      state = (phase: FeedbackPhase.idle, progress: 0.0);
      return true;
    } catch (error) {
      if (owner.mounted) {
        AppLogger.log(
          'Feedback',
          '上报失败 阶段=${state.phase.name} 错误=${error.runtimeType} 状态码=${error is DioException ? error.response?.statusCode : null}',
        );
        state = (phase: FeedbackPhase.failed, progress: 0.0);
      }
      return false;
    } finally {
      api.close();
    }
  }
}
