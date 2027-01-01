import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart' show ResizeEdge;

import '../../../services/app_logger.dart';
import '../../onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import '../data/mini_window_bounds_store.dart';
import '../domain/mini_window_geometry.dart';
import '../services/mini_window_service.dart';
import 'mini_player_settings_provider.dart';

/// 迷你小窗的切换阶段。
enum MiniPlayerPhase {
  closed,
  opening,
  open,
  closing;

  /// 是否由小窗接管窗口。切换途中也算，主页面期间按原窗口尺寸布局。
  bool get showsMiniPlayer => this != closed;
}

/// 当前平台是否支持迷你小窗。
bool get isMiniPlayerSupported =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.windows);

final miniWindowServiceProvider = Provider<MiniWindowService>(
  (ref) => WindowManagerMiniWindowService(),
);

final miniWindowBoundsStoreProvider = Provider<MiniWindowBoundsStore>(
  (ref) => MiniWindowBoundsStore(ref.watch(sharedPreferencesProvider)),
);

/// 小窗状态；[frame] 仅在小窗打开后有值。
typedef MiniPlayerState = ({MiniPlayerPhase phase, MiniWindowFrame? frame});

final miniPlayerProvider = NotifierProvider<MiniPlayer, MiniPlayerState>(
  MiniPlayer.new,
);

/// 迷你小窗的开关流程，以及由设置、浮窗和悬停决定的窗口形态。
///
/// 只控制窗口与显示阶段，不接触播放器：主页面始终保持挂载，播放因此不受影响。
class MiniPlayer extends Notifier<MiniPlayerState> {
  static const _logTag = 'MiniPlayer';

  bool _closeAfterOpening = false;
  bool _hasVideo = false;
  bool _isActive = false;
  MiniPanel? _panel;
  bool _isSyncing = false;

  @override
  MiniPlayerState build() {
    ref.listen(
      miniPlayerSettingsProvider.select(
        (settings) => (settings.showsSubtitle, settings.showsVideo),
      ),
      (_, _) => unawaited(_syncWindow()),
    );
    return (phase: MiniPlayerPhase.closed, frame: null);
  }

  /// 切换为小窗；返回是否成功。平台不支持或正在切换时返回 false。
  ///
  /// [hasVideo] 表示当前材料是否有画面，决定能否使用视频布局。
  Future<bool> open({required bool hasVideo}) async {
    if (!isMiniPlayerSupported || state.phase != MiniPlayerPhase.closed) {
      return false;
    }
    _closeAfterOpening = false;
    _hasVideo = hasVideo;
    _isActive = false;
    _panel = null;
    state = (phase: MiniPlayerPhase.opening, frame: null);
    try {
      final store = ref.read(miniWindowBoundsStoreProvider);
      final layout = _targetLayout;
      await ref
          .read(miniWindowServiceProvider)
          .enter(
            layout: layout,
            size: store.readSize(layout),
            savedBounds: store.readBounds(),
            onFrameChanged: (frame) =>
                state = (phase: state.phase, frame: frame),
            onBoundsChanged: (layout, bounds, size) =>
                unawaited(_saveBounds(store, layout, bounds, size)),
          );
    } catch (error, stackTrace) {
      AppLogger.log(_logTag, '打开小窗失败 error=$error\n$stackTrace');
      state = (phase: MiniPlayerPhase.closed, frame: null);
      return false;
    }
    state = (phase: MiniPlayerPhase.open, frame: state.frame);
    if (_closeAfterOpening) {
      await close();
    } else {
      // 打开途中设置或悬停状态可能已变化。
      await _syncWindow();
    }
    return true;
  }

  /// 还原主窗口。打开途中调用时，等打开完成后立即还原。
  Future<void> close() async {
    // 播放页销毁时会延后调用，此时应用可能已整体退出。
    if (!ref.mounted) return;
    if (state.phase == MiniPlayerPhase.opening) {
      _closeAfterOpening = true;
      return;
    }
    if (state.phase != MiniPlayerPhase.open) return;
    state = (phase: MiniPlayerPhase.closing, frame: state.frame);
    try {
      await ref.read(miniWindowServiceProvider).exit();
      state = (phase: MiniPlayerPhase.closed, frame: null);
    } catch (error, stackTrace) {
      // 窗口可能仍是小窗尺寸，保留小窗界面，用户可再次点击还原。
      AppLogger.log(_logTag, '还原主窗口失败 error=$error\n$stackTrace');
      state = (phase: MiniPlayerPhase.open, frame: state.frame);
    }
  }

  Future<void> startDragging() =>
      ref.read(miniWindowServiceProvider).startDragging();

  Future<void> startResizing(ResizeEdge edge) =>
      ref.read(miniWindowServiceProvider).startResizing(edge);

  /// 用户是否正在操作小窗；极简圆球据此展开为控制条。
  void setActive(bool isActive) {
    _isActive = isActive;
    unawaited(_syncWindow());
  }

  void setPanel(MiniPanel? panel) {
    _panel = panel;
    unawaited(_syncWindow());
  }

  MiniWindowLayout get _targetLayout {
    final settings = ref.read(miniPlayerSettingsProvider);
    if (_hasVideo && settings.showsVideo) return MiniWindowLayout.video;
    if (settings.showsSubtitle) return MiniWindowLayout.compact;
    return _isActive || _panel != null
        ? MiniWindowLayout.controls
        : MiniWindowLayout.orb;
  }

  /// 把窗口调整到目标形态；调整途中目标又变化时，完成后直接调整到最新目标。
  Future<void> _syncWindow() async {
    if (_isSyncing) return;
    _isSyncing = true;
    try {
      while (ref.mounted && state.phase == MiniPlayerPhase.open) {
        final layout = _targetLayout;
        final panel = _panel;
        final isActive = _isActive;
        final chrome = miniChromeInsets(
          layout,
          isExpanded: isActive || panel != null,
        );
        final frame = state.frame;
        if (frame != null &&
            frame.layout == layout &&
            frame.panel == panel &&
            frame.chrome == chrome) {
          return;
        }
        await ref
            .read(miniWindowServiceProvider)
            .update(
              layout: layout,
              size: ref.read(miniWindowBoundsStoreProvider).readSize(layout),
              panel: panel,
              isActive: isActive,
            );
      }
    } catch (error, stackTrace) {
      AppLogger.log(_logTag, '调整小窗失败 error=$error\n$stackTrace');
    } finally {
      _isSyncing = false;
    }
  }

  Future<void> _saveBounds(
    MiniWindowBoundsStore store,
    MiniWindowLayout layout,
    Rect bounds,
    Size size,
  ) async {
    if (!await store.write(layout, bounds, size)) {
      AppLogger.log(_logTag, '保存小窗位置失败 bounds=$bounds');
    }
  }
}
