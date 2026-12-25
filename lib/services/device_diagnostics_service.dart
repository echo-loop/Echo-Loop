/// 设备诊断信息服务。
///
/// 用于开发者日志页进入时写入一次设备与运行环境快照，便于用户分享日志后
/// 直接看到机型、系统版本、App 版本等排障关键信息。
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../config/client_distribution.dart';

/// 读取并格式化设备诊断信息。
class DeviceDiagnosticsService {
  const DeviceDiagnosticsService({MethodChannel methodChannel = channel})
    : _channel = methodChannel;

  /// 原生设备信息通道。
  @visibleForTesting
  static const MethodChannel channel = MethodChannel(
    'top.echo-loop/device_info',
  );

  final MethodChannel _channel;

  /// 原生通道无响应时保留基本版本信息，避免阻塞问题上报。
  Future<String> buildReportHeader(
    BuildContext context, {
    required String title,
  }) async {
    final fields = await _collect(context).timeout(
      const Duration(seconds: 3),
      onTimeout: () => {'nativeError': 'timeout'},
    );
    return [
      title,
      for (final entry in fields.entries)
        if (entry.key != 'app' && entry.key != 'platform')
          '${entry.key}=${entry.value}',
    ].join('\n');
  }

  /// 构建单行诊断日志。
  Future<String> buildLogLine(BuildContext context) async {
    final fields = await _collect(context);
    return fields.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  /// 原生通道失败时仍返回可用的 Dart 侧环境信息和失败原因。
  Future<Map<String, String>> _collect(BuildContext context) async {
    final dartInfo = await _dartInfo(context);
    final nativeInfo = <String, String>{};
    String? nativeError;

    // Windows 没有实现原生通道，系统版本直接取自 Dart 运行时。
    if (Platform.isWindows) {
      return {
        ...dartInfo,
        'systemVersion': Platform.operatingSystemVersion,
        'activeProcessorCount': '${Platform.numberOfProcessors}',
      };
    }

    try {
      final result = await _channel.invokeMapMethod<String, Object?>(
        'getDeviceInfo',
      );
      if (result != null) {
        for (final entry in result.entries) {
          final value = entry.value;
          if (value == null) continue;
          nativeInfo[entry.key] = _stringify(value);
        }
      }
    } catch (e) {
      nativeError = e.toString();
    }

    return <String, String>{
      ...dartInfo,
      ...nativeInfo,
      if (nativeError != null) 'nativeError': nativeError,
    };
  }

  Future<Map<String, String>> _dartInfo(BuildContext context) async {
    final mediaQuery = MediaQuery.maybeOf(context);
    final locale =
        Localizations.maybeLocaleOf(context) ??
        ui.PlatformDispatcher.instance.locale;
    final distribution = clientDistribution;
    final packageInfo = await _safePackageInfo();
    final screen = mediaQuery == null
        ? null
        : '${mediaQuery.size.width.toStringAsFixed(0)}x'
              '${mediaQuery.size.height.toStringAsFixed(0)}@'
              '${mediaQuery.devicePixelRatio.toStringAsFixed(2)}';

    return {
      if (packageInfo != null)
        'app': '${packageInfo.version}+${packageInfo.buildNumber}',
      'platform': clientPlatformName().isEmpty
          ? 'unknown'
          : clientPlatformName(),
      if (distribution != null) 'distribution': distribution.headerValue,
      'locale': locale.toLanguageTag(),
      'timezone': DateTime.now().timeZoneName,
      if (screen != null) 'screen': screen,
    };
  }

  Future<PackageInfo?> _safePackageInfo() async {
    try {
      return await PackageInfo.fromPlatform();
    } catch (_) {
      return null;
    }
  }

  String _stringify(Object value) {
    if (value is Iterable<Object?>) {
      return value.whereType<Object>().map(_stringify).join(',');
    }
    return value.toString();
  }
}
