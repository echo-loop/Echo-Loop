import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/api_config.dart';
import '../features/auth/providers/auth_providers.dart';
import '../services/app_logger.dart';
import '../services/backend_dio.dart';
import '../services/bug_report.dart';
import '../services/runtime_endpoint_router.dart';

enum ReportPhase { idle, packing, uploading, confirming, failed }

typedef ReportState = ({ReportPhase phase, double progress});
final bugReportProvider = NotifierProvider<BugReportNotifier, ReportState>(
  BugReportNotifier.new,
);

class BugReportNotifier extends Notifier<ReportState> {
  UploadedReport? _pending;
  String _description = '';
  List<ReportAttachment> _files = const [];
  String get description => _description;
  List<ReportAttachment> get files => _files;

  @override
  ReportState build() {
    ref.watch(
      supabaseSessionProvider.select((session) => session.value?.user.id),
    );
    _pending = null;
    _description = '';
    _files = const [];
    return (phase: ReportPhase.idle, progress: 0.0);
  }

  Future<bool> submit(
    String text,
    List<ReportAttachment> attachments,
    Future<String> reportHeader,
  ) async {
    if (state.phase != ReportPhase.idle && state.phase != ReportPhase.failed) {
      return false;
    }
    if (text != _description || !listEquals(attachments, _files)) {
      _pending = null;
    }
    _description = text;
    _files = List.unmodifiable(attachments);
    state = (phase: ReportPhase.packing, progress: 0.0);
    final owner = ref;
    final api = createAuthenticatedBackendDio(
      baseUrl: apiBaseUrl,
      endpointRouter: runtimeEndpointRouter,
      tokenCoordinator: ref.read(supabaseTokenCoordinatorProvider),
      logBodies: false,
    );
    try {
      final header = await reportHeader;
      if (!owner.mounted) return false;
      final report =
          _pending ??
          await uploadBugReport(api, '$header\n\n$text', _files, (
            double value,
          ) {
            if (owner.mounted) {
              state = (phase: ReportPhase.uploading, progress: value);
            }
          });
      if (!owner.mounted) return false;
      _pending = report;
      state = (phase: ReportPhase.confirming, progress: 1.0);
      await confirmBugReport(api, report);
      if (!owner.mounted) return false;
      _pending = null;
      _description = '';
      _files = const [];
      state = (phase: ReportPhase.idle, progress: 0.0);
      return true;
    } catch (error) {
      if (owner.mounted) {
        AppLogger.log(
          'BugReport',
          '上报失败 阶段=${state.phase.name} 错误=${error.runtimeType} 状态码=${error is DioException ? error.response?.statusCode : null}',
        );
        state = (phase: ReportPhase.failed, progress: 0.0);
      }
      return false;
    } finally {
      api.close();
    }
  }
}
