import 'dart:io';

import 'package:dio/dio.dart';

import '../baidu_netdisk/data/baidu_credential_repository.dart';
import '../baidu_netdisk/models/baidu_netdisk_error.dart';
import '../baidu_netdisk/models/cloud_drive_models.dart';

enum CloudFailure implements Exception {
  authorization,
  accountChanged,
  network,
  missingFolder,
  rateLimited,
  unknown;

  /// 需要用户重新授权或切换账号才能恢复；其余失败可直接重试。
  bool get requiresReconnect => this == authorization || this == accountChanged;

  static CloudFailure fromKind(BaiduNetdiskFileErrorKind? kind) =>
      switch (kind) {
        BaiduNetdiskFileErrorKind.unauthorized => authorization,
        BaiduNetdiskFileErrorKind.notFound => missingFolder,
        BaiduNetdiskFileErrorKind.rateLimited => rateLimited,
        BaiduNetdiskFileErrorKind.network => network,
        _ => unknown,
      };

  static CloudFailure from(Object error) => switch (error) {
    CloudFailure failure => failure,
    BaiduReauthorizationRequiredException() ||
    BaiduNetdiskApiError(
      code: BaiduNetdiskOAuthErrorCode.reauthorizationRequired,
    ) => authorization,
    BaiduNetdiskFileException(:final kind) => fromKind(kind),
    BaiduNetdiskApiError(code: BaiduNetdiskOAuthErrorCode.rateLimited) =>
      rateLimited,
    SocketException() ||
    DioException(
      type: DioExceptionType.connectionError ||
          DioExceptionType.connectionTimeout ||
          DioExceptionType.receiveTimeout ||
          DioExceptionType.sendTimeout,
    ) => network,
    _ => unknown,
  };
}
