import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/time_provider.dart';
import '../../../services/app_logger.dart';
import '../../../services/backend_dio.dart';
import '../../../services/runtime_endpoint_router.dart';
import '../../auth/providers/auth_providers.dart';
import '../../onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import '../data/english_level_api.dart';
import '../data/english_level_store.dart';
import '../domain/english_level.dart';

const _logTag = 'EnglishLevel';

final englishLevelApiProvider = Provider<EnglishLevelRemoteDataSource>((ref) {
  final dio = createAuthenticatedBackendDio(
    tokenCoordinator: ref.read(supabaseTokenCoordinatorProvider),
    endpointRouter: runtimeEndpointRouter,
    apiLogTag: 'ENGLISH_LEVEL',
  );
  ref.onDispose(() => dio.close(force: true));
  return EnglishLevelApi(dio);
});

/// 用户当前的英语水平；尚未设置时为 null。
final englishLevelProvider =
    NotifierProvider<EnglishLevelController, UserEnglishLevel?>(
      EnglishLevelController.new,
    );

/// 水平的唯一修改入口：先写本机立即生效，再与服务端同步。
///
/// 未登录时只保存在本机，登录后自动上传。各设备以较晚的设置为准，
/// 合并由服务端完成，本机始终采用服务端返回的结果。
class EnglishLevelController extends Notifier<UserEnglishLevel?> {
  /// 当前可以使用本机数据的登录账号；账号待切换时视为未登录。
  String? _userId;
  final _accountResolved = Completer<void>();

  bool _isPending = false;
  bool _hasRemoteLevel = false;
  bool _syncAgain = false;
  Future<void>? _syncing;

  EnglishLevelStore get _store =>
      EnglishLevelStore(ref.read(sharedPreferencesProvider));

  @override
  UserEnglishLevel? build() {
    final stored = _store.read();
    _isPending = stored?.isPending ?? false;
    return stored?.level;
  }

  /// 登录态变化时调用。[userId] 为 null 表示未登录或账号待切换。
  Future<void> onAccountChanged(String? userId) async {
    final isChanged = !_accountResolved.isCompleted || _userId != userId;
    if (!isChanged) return;
    _userId = userId;
    _hasRemoteLevel = false;
    if (!_accountResolved.isCompleted) _accountResolved.complete();
    await synchronize();
  }

  /// 本机数据被清空后调用；新账号随后通过 [onAccountChanged] 取回自己的水平。
  void clear() {
    _userId = null;
    _isPending = false;
    _hasRemoteLevel = false;
    state = null;
  }

  /// 等待登录态确定并取回服务端的水平；返回 false 表示暂时无法确认。
  ///
  /// 用于在提醒测评前避免误判：新设备登录后，账号可能早已有水平。
  Future<bool> ensureLoaded() async {
    await _accountResolved.future;
    if (_userId == null) return true;
    if (!_hasRemoteLevel) await synchronize();
    return ref.mounted && (_userId == null || _hasRemoteLevel);
  }

  void setManually(EnglishLevel level) => _save(
    low: level,
    high: level,
    source: EnglishLevelSource.manual,
    assessedAt: state?.assessedAt,
  );

  void saveAssessment({required EnglishLevel low, required EnglishLevel high}) {
    _save(
      low: low,
      high: high,
      source: EnglishLevelSource.assessment,
      assessedAt: ref.read(nowProvider)(),
    );
  }

  void saveSelfAssessment(EnglishLevel level) => _save(
    low: level,
    high: level,
    source: EnglishLevelSource.selfAssessment,
    assessedAt: state?.assessedAt,
  );

  /// 撤销修改，恢复为 [previous]。
  void restore(UserEnglishLevel previous) => _save(
    low: previous.low,
    high: previous.high,
    source: previous.source,
    assessedAt: previous.assessedAt,
  );

  void _save({
    required EnglishLevel low,
    required EnglishLevel high,
    required EnglishLevelSource source,
    required DateTime? assessedAt,
  }) {
    // 服务端以较晚的设置为准；本机时钟被调慢时也要保证新设置晚于旧设置。
    var setAt = ref.read(nowProvider)();
    final previous = state?.setAt;
    if (previous != null && !setAt.isAfter(previous)) {
      setAt = previous.add(const Duration(milliseconds: 1));
    }
    _apply(
      UserEnglishLevel(
        low: low,
        high: high,
        source: source,
        setAt: setAt,
        assessedAt: assessedAt,
      ),
      isPending: true,
    );
    AppLogger.log(_logTag, '水平已更新 source=${source.apiValue}');
    unawaited(synchronize());
  }

  void _apply(UserEnglishLevel level, {required bool isPending}) {
    state = level;
    _isPending = isPending;
    unawaited(_store.write((level: level, isPending: isPending)));
  }

  /// 有未上传的修改时上传，否则取回最新结果。失败只记日志，回到前台时重试。
  Future<void> synchronize() {
    final running = _syncing;
    if (running != null) {
      _syncAgain = true;
      return running;
    }
    return _syncing = _runSync().whenComplete(() {
      _syncing = null;
      // 上一次同步刚结束时收到的请求不能丢失。
      return _syncAgain && ref.mounted ? synchronize() : null;
    });
  }

  Future<void> _runSync() async {
    do {
      _syncAgain = false;
      final userId = _userId;
      if (userId == null) return;
      final local = state;
      try {
        final api = ref.read(englishLevelApiProvider);
        var remote = local != null && _isPending
            ? await api.save(local)
            : await api.fetch();
        if (remote == null && local != null && _isCurrent(userId)) {
          remote = await api.save(local);
        }
        if (!ref.mounted) return;
        // 请求期间切换了账号或又有新修改时，丢弃过期结果并重新同步。
        if (_userId != userId || state != local) {
          _syncAgain = true;
          continue;
        }
        _hasRemoteLevel = true;
        if (remote != null) _apply(remote, isPending: false);
      } on Object catch (error, stackTrace) {
        // 后台同步的边界：本机结果已保存，任何失败都留待下次重试。
        AppLogger.log(_logTag, '水平同步失败，稍后重试: $error\n$stackTrace');
        if (!ref.mounted) return;
        if (_userId != userId) _syncAgain = true;
      }
    } while (_syncAgain);
  }

  bool _isCurrent(String userId) => ref.mounted && _userId == userId;
}
