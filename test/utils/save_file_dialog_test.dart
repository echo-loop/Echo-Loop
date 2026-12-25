import 'dart:io';

import 'package:echo_loop/utils/save_file_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;

  setUp(() => tempDir = Directory.systemTemp.createTempSync('save_dialog_'));
  tearDown(() => tempDir.deleteSync(recursive: true));

  test('已有扩展名时保持原路径，不区分大小写', () {
    final path = p.join(tempDir.path, 'logs.ZIP');

    expect(ensureSavePathExtension(path, '.zip'), path);
  });

  test('缺少扩展名时补全，名字里的点不当作扩展名', () {
    final path = p.join(tempDir.path, 'lesson 1.5');

    expect(ensureSavePathExtension(path, '.pdf'), '$path.pdf');
  });

  test('补全后与已有文件同名时追加序号，不覆盖原文件', () {
    final path = p.join(tempDir.path, 'logs');
    File('$path.zip').writeAsStringSync('old');
    File('$path (1).zip').writeAsStringSync('old');

    expect(ensureSavePathExtension(path, '.zip'), '$path (2).zip');
  });
}
