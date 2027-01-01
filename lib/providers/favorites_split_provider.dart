import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import '../services/app_logger.dart';

/// 收藏页双列布局中句子列的宽度占比；仅保存在本机，不参与同步。
class FavoritesSplitNotifier extends Notifier<double> {
  static const storageKey = 'favorites_split_sentences_fraction';

  /// 默认两列等宽
  static const defaultFraction = 0.5;

  @override
  double build() {
    final value = ref.read(sharedPreferencesProvider).getDouble(storageKey);
    return value != null && _isValid(value) ? value : defaultFraction;
  }

  /// 记住句子列占比。
  Future<void> setFraction(double fraction) {
    if (!_isValid(fraction)) {
      throw ArgumentError.value(fraction, 'fraction', '必须在 (0, 1) 区间内');
    }
    state = fraction;
    return _persist(
      'save fraction=${fraction.toStringAsFixed(3)}',
      (preferences) => preferences.setDouble(storageKey, fraction),
    );
  }

  /// 恢复默认的等宽分栏。
  Future<void> reset() {
    state = defaultFraction;
    return _persist('reset', (preferences) => preferences.remove(storageKey));
  }

  /// 偏好写入失败只影响下次启动的比例，记录日志即可，不打断当前操作。
  Future<void> _persist(
    String action,
    Future<bool> Function(SharedPreferences preferences) write,
  ) async {
    try {
      final succeeded = await write(ref.read(sharedPreferencesProvider));
      AppLogger.log(
        'FavoritesLayout',
        '分栏比例写入${succeeded ? '成功' : '失败'}: $action',
      );
    } catch (error, stackTrace) {
      AppLogger.log(
        'FavoritesLayout',
        '分栏比例写入失败: $action, errorType=${error.runtimeType}\n$stackTrace',
      );
    }
  }

  static bool _isValid(double value) => value > 0 && value < 1;
}

final favoritesSplitProvider = NotifierProvider<FavoritesSplitNotifier, double>(
  FavoritesSplitNotifier.new,
);
