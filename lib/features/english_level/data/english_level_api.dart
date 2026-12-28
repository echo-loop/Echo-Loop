import 'package:dio/dio.dart';

import '../../../services/backend_dio.dart';
import '../domain/english_level.dart';

abstract interface class EnglishLevelRemoteDataSource {
  /// 尚未设置时返回 null。
  Future<UserEnglishLevel?> fetch();

  /// 上传后返回服务端合并的结果，可能是其他设备更晚的设置。
  Future<UserEnglishLevel> save(UserEnglishLevel level);

  /// 删除服务端保存的水平，恢复到尚未设置的状态；没有水平时同样成功。
  Future<void> delete();
}

class EnglishLevelApi implements EnglishLevelRemoteDataSource {
  const EnglishLevelApi(this._dio);

  final Dio _dio;

  static const _path = '/api/v1/me/language-levels/en';

  @override
  Future<UserEnglishLevel?> fetch() async {
    final response = await _dio.get<Object?>(
      _path,
      options: authRetryOnceOptions(),
    );
    final level = _readLevel(response.data);
    return level == null ? null : UserEnglishLevel.fromJson(level);
  }

  /// 以设置时间决定先后，重复提交结果相同，因此允许 401 后重放一次。
  @override
  Future<UserEnglishLevel> save(UserEnglishLevel level) async {
    final response = await _dio.put<Object?>(
      _path,
      data: level.toJson(),
      options: authRetryOnceOptions(),
    );
    return UserEnglishLevel.fromJson(_readLevel(response.data));
  }

  @override
  Future<void> delete() =>
      _dio.delete<void>(_path, options: authRetryOnceOptions());

  static Object? _readLevel(Object? data) {
    if (data is! Map || !data.containsKey('level')) {
      throw const FormatException('水平响应缺少 level');
    }
    return data['level'];
  }
}
