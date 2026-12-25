/// 桌面端“另存为”对话框。
///
/// 只负责让用户选择目标路径，写文件由调用方完成。
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

/// 弹出系统“另存为”对话框，返回目标路径；用户取消时返回 null。
///
/// 文件类型取自 [fileName] 的扩展名。
Future<String?> pickSavePath({
  required String fileName,
  String? dialogTitle,
  String? initialDirectory,
}) async {
  final extension = p.extension(fileName);
  final path = await FilePicker.platform.saveFile(
    dialogTitle: dialogTitle,
    fileName: fileName,
    initialDirectory: initialDirectory,
    type: FileType.custom,
    allowedExtensions: [extension.substring(1)],
  );
  if (path == null || !Platform.isWindows) return path;
  return ensureSavePathExtension(path, extension);
}

/// 补全 Windows 保存对话框漏掉的扩展名。
///
/// 用户改名时通常不输入扩展名，而对话框会原样返回，存出的文件无法双击打开。
/// 对话框只对用户输入的名字做过覆盖确认，补全后若已有同名文件则追加序号，避免静默覆盖。
String ensureSavePathExtension(String path, String extension) {
  if (path.toLowerCase().endsWith(extension.toLowerCase())) return path;
  var candidate = '$path$extension';
  for (var index = 1; File(candidate).existsSync(); index++) {
    candidate = '$path ($index)$extension';
  }
  return candidate;
}
