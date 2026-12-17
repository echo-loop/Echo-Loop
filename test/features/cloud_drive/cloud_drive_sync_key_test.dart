import 'package:echo_loop/features/cloud_drive/cloud_drive_sync_key.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('服务商、账号与目录路径组成同步键，可原样解析', () {
    const folder = (provider: 'baidu', accountId: '123456', path: '/英语/BBC 6');
    final key = CloudDriveSyncKey.of(folder);
    expect(key, 'baidu:123456:/英语/BBC 6');
    expect(CloudDriveSyncKey.parse(key!), folder);
    expect(CloudDriveSyncKey.parse('baidu:1:/a:b'), (
      provider: 'baidu',
      accountId: '1',
      path: '/a:b',
    ));
  });

  test('非法字段或超长路径不可同步', () {
    for (final folder in [
      (provider: 'Baidu', accountId: '1', path: '/a'),
      (provider: 'baidu', accountId: 'a b', path: '/a'),
      (provider: 'baidu', accountId: '1', path: 'a'),
      (provider: 'baidu', accountId: '1', path: '/a\nb'),
      (provider: 'baidu', accountId: '1', path: '/${'é' * 1100}'),
    ]) {
      expect(CloudDriveSyncKey.of(folder), isNull, reason: '$folder');
    }
    expect(CloudDriveSyncKey.parse('baidu:1'), isNull);
  });

  test('默认名称取目录名，根目录使用网盘名称', () {
    expect(
      CloudDriveSyncKey.defaultName((
        provider: 'baidu',
        accountId: '1',
        path: '/英语/BBC/',
      )),
      'BBC',
    );
    expect(
      CloudDriveSyncKey.defaultName((
        provider: 'baidu',
        accountId: '1',
        path: '/',
      )),
      '百度网盘',
    );
  });
}
