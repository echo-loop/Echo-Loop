import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/app_logger.dart';
import '../../cloud_drive/cloud_failure.dart';
import '../models/baidu_account_profile.dart';
import 'baidu_netdisk_providers.dart';

typedef BaiduConnection = ({
  BaiduAccountProfile? profile,
  CloudFailure? failure,
});

// 缓存只用于帮助用户辨认绑定账号，连接状态始终通过在线资料校验。
final baiduConnectionProvider = FutureProvider.autoDispose
    .family<BaiduConnection, String>((ref, id) async {
      final repo = ref.watch(baiduCredentialRepositoryProvider);
      final api = ref.watch(baiduNetdiskApiProvider);
      try {
        final token = await repo.getValidAccessToken();
        if (token == null) throw CloudFailure.authorization;
        final profile = await api.fetchAccountProfile(accessToken: token);
        if (profile.uk.toString() != id) throw CloudFailure.accountChanged;
        if (ref.mounted) await rememberBaiduProfile(profile);
        return (profile: profile, failure: null);
      } catch (error) {
        final failure = CloudFailure.from(error);
        AppLogger.log('CloudDrive', '检查网盘连接失败 类型=${failure.name}');
        return (profile: null, failure: failure);
      }
    });

Future<void> rememberBaiduProfile(BaiduAccountProfile profile) async {
  final name = profile.baiduName ?? profile.netdiskName;
  final avatar = Uri.tryParse(profile.avatarUrl ?? '');
  // 只缓存公开的 HTTPS 头像地址，避免保存带签名参数的链接。
  final url =
      avatar != null &&
          avatar.isScheme('https') &&
          avatar.host.isNotEmpty &&
          avatar.userInfo.isEmpty &&
          !avatar.hasQuery &&
          !avatar.hasFragment
      ? avatar.toString()
      : '';
  if (name == null && url.isEmpty) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    final key = 'baidu.account.${profile.uk}';
    final previous = prefs.getStringList(key);
    final values = [name ?? '', url];
    if (previous?.length == 2 &&
        previous![0] == values[0] &&
        previous[1] == url) {
      return;
    }
    if (!await prefs.setStringList(key, values)) {
      AppLogger.log('CloudDrive', '保存绑定账号资料失败');
    }
  } catch (error) {
    AppLogger.log('CloudDrive', '保存绑定账号资料失败 类型=${error.runtimeType}');
  }
}

final baiduBoundProfileProvider = FutureProvider.autoDispose
    .family<BaiduAccountProfile?, String>((ref, id) async {
      final prefs = await SharedPreferences.getInstance();
      final values = prefs.getStringList('baidu.account.$id');
      final uk = int.tryParse(id);
      if (values == null || values.length != 2 || uk == null) return null;
      return BaiduAccountProfile(
        uk: uk,
        baiduName: values.first.isEmpty ? null : values.first,
        avatarUrl: values.last.isEmpty ? null : values.last,
      );
    });
