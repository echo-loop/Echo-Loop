import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../utils/app_data_dir.dart';
import 'app_logger.dart';

/// 选择器返回的显示名可能与本地缓存文件名不同。
typedef FeedbackAttachment = ({String name, String path});

typedef UploadedFeedback = ({String id, int size});

// 单独创建闭包，避免与上传进度回调共享上下文，把页面状态传入 isolate。
Future<void> packFeedback(
  String path,
  String description,
  List<FeedbackAttachment> attachments,
  String logs,
  String fallback,
) => Isolate.run(() async {
  final zip = ZipFileEncoder()..create(path);
  try {
    zip.addArchiveFile(ArchiveFile.string('report.txt', description));
    var added = false;
    final dir = Directory(logs);
    if (dir.existsSync()) {
      for (final entry in dir.listSync(followLinks: false)) {
        final name = p.basename(entry.path);
        if (entry is File &&
            (name == 'app.log' ||
                name.startsWith('app-') && name.endsWith('.log'))) {
          await zip.addFile(entry, 'logs/$name');
          added = true;
        }
      }
    }
    if (!added) {
      zip.addArchiveFile(ArchiveFile.string('logs/app.log', fallback));
    }
    for (final (index, file) in attachments.indexed) {
      final name = file.name.replaceAll(RegExp(r'[\\/:]'), '_');
      await zip.addFile(File(file.path), 'attachments/${index + 1}-$name', 1);
    }
  } finally {
    await zip.close();
  }
});

const _endpoint = '/api/v2/feedback';

Future<UploadedFeedback> uploadFeedback(
  Dio api,
  String description,
  List<FeedbackAttachment> files,
  void Function(double) progress, {
  HttpClientAdapter? storageAdapter,
}) async {
  final logs = await appLogDirectoryPath();
  final fallback = AppLogger.instance.entries.join('\n');
  final dir = await (await getTemporaryDirectory()).createTemp('report-');
  final file = File(p.join(dir.path, 'report.zip'));
  final storage = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      sendTimeout: const Duration(minutes: 15),
      receiveTimeout: const Duration(seconds: 60),
    ),
  );
  if (storageAdapter != null) storage.httpClientAdapter = storageAdapter;
  try {
    await packFeedback(file.path, description, files, logs, fallback);
    final size = await file.length();
    final response = await api.post<Map<String, dynamic>>(
      _endpoint,
      data: {'size': size},
    );
    final body = response.data;
    if (body case {'id': final String id, 'uploadUrl': final String url}
        when Uri.parse(url).scheme == 'https') {
      progress(0);
      await storage.put<void>(
        url,
        data: file.openRead(),
        options: Options(
          followRedirects: false,
          contentType: 'application/zip',
          headers: {'Content-Length': size, 'If-None-Match': '*'},
        ),
        onSendProgress: (int sent, int total) => progress(sent / size),
      );
      return (id: id, size: size);
    }
    throw const FormatException('上报凭证无效');
  } finally {
    storage.close();
    try {
      await dir.delete(recursive: true);
    } on FileSystemException {
      AppLogger.log('Feedback', '清理临时文件失败');
    }
  }
}

Future<void> confirmFeedback(Dio api, UploadedFeedback report) async {
  final response = await api.post<Map<String, dynamic>>(
    _endpoint,
    data: {'id': report.id, 'size': report.size},
  );
  if (response.data?['ok'] != true) throw const FormatException('上报未确认');
}
