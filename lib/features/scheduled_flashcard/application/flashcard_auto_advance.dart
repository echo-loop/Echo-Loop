/// 闪卡复习的自动推进倒计时。
///
/// 自动模式下，每个卡面的播放结束后开始倒计时，结束时自动翻面或选择「听懂了」。
/// 用户在当前卡面上做了需要思考的操作（查词、AI 讲解、打开设置等）后进入「用户接管」，
/// 当前卡面不再自动推进。每张卡的正反面各自独立：翻面或进入下一张卡时恢复自动。本类只管理倒计时与接管状态，
/// 何时开始、到点做什么由调用方（复习 Notifier）编排。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

/// 倒计时结束后要自动执行的操作。
enum FlashcardAutoAdvanceAction {
  /// 正面：查看答案。
  revealAnswer,

  /// 背面：选择「听懂了」。
  rateGood,
}

/// 一次正在进行的倒计时。
@immutable
final class FlashcardAutoAdvanceCountdown {
  const FlashcardAutoAdvanceCountdown({
    required this.id,
    required this.action,
    required this.duration,
  });

  /// 每次开始倒计时递增；页面以此区分「重新开始」与「同一次倒计时」。
  final int id;
  final FlashcardAutoAdvanceAction action;
  final Duration duration;
}

/// 自动推进的对外状态。手动模式下始终保持 [FlashcardAutoAdvanceState.idle]。
@immutable
final class FlashcardAutoAdvanceState {
  const FlashcardAutoAdvanceState({
    this.countdown,
    this.isUserTakeover = false,
  });

  static const idle = FlashcardAutoAdvanceState();

  /// 正在进行的倒计时；为空表示没有倒计时。
  final FlashcardAutoAdvanceCountdown? countdown;

  /// 用户已接管当前卡面：本面不再自动推进，翻面或进入下一张卡时恢复。
  final bool isUserTakeover;
}

/// 自动推进倒计时与用户接管状态。
class FlashcardAutoAdvance {
  FlashcardAutoAdvance({
    required this.onChanged,
    required this.onElapsed,
    required this.log,
  });

  /// 状态变化时通知调用方，同步进页面状态。
  final ValueChanged<FlashcardAutoAdvanceState> onChanged;

  /// 倒计时自然结束时回调要执行的操作；取消或被替换的倒计时不会回调。
  final ValueChanged<FlashcardAutoAdvanceAction> onElapsed;
  final void Function(String message) log;

  FlashcardAutoAdvanceState _state = FlashcardAutoAdvanceState.idle;
  Timer? _timer;
  int _lastCountdownId = 0;

  FlashcardAutoAdvanceState get state => _state;

  bool get isCountingDown => _state.countdown != null;

  bool get isUserTakeover => _state.isUserTakeover;

  /// 开始新的倒计时，替换正在进行的倒计时；用户接管期间不启动。
  void start(FlashcardAutoAdvanceAction action, Duration delay) {
    if (_state.isUserTakeover) return;
    _timer?.cancel();
    final countdown = FlashcardAutoAdvanceCountdown(
      id: ++_lastCountdownId,
      action: action,
      duration: delay,
    );
    _timer = Timer(delay, () => _handleElapsed(countdown));
    log(
      'autoAdvance.start id=${countdown.id} action=${action.name} '
      'delayMs=${delay.inMilliseconds}',
    );
    _update(FlashcardAutoAdvanceState(countdown: countdown));
  }

  /// 停止正在进行的倒计时，不改变接管状态。
  void cancel(String reason) {
    final countdown = _state.countdown;
    if (countdown == null) return;
    _timer?.cancel();
    _timer = null;
    log('autoAdvance.cancel id=${countdown.id} reason=$reason');
    _update(FlashcardAutoAdvanceState(isUserTakeover: _state.isUserTakeover));
  }

  /// 用户接管当前卡面：停止倒计时，本面不再自动推进。
  void takeOver(String reason) {
    if (_state.isUserTakeover) return;
    _timer?.cancel();
    _timer = null;
    log(
      'autoAdvance.takeover reason=$reason '
      'cancelled=${_state.countdown?.id ?? 'none'}',
    );
    _update(const FlashcardAutoAdvanceState(isUserTakeover: true));
  }

  /// 翻面、进入新卡片、切回手动模式或结束会话：清除倒计时与接管状态。
  void reset() {
    _timer?.cancel();
    _timer = null;
    if (_state.countdown == null && !_state.isUserTakeover) return;
    _update(FlashcardAutoAdvanceState.idle);
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }

  void _handleElapsed(FlashcardAutoAdvanceCountdown countdown) {
    if (_state.countdown?.id != countdown.id) return;
    _timer = null;
    log(
      'autoAdvance.elapsed id=${countdown.id} action=${countdown.action.name}',
    );
    _update(FlashcardAutoAdvanceState.idle);
    onElapsed(countdown.action);
  }

  void _update(FlashcardAutoAdvanceState next) {
    _state = next;
    onChanged(next);
  }
}
