/// 听写作答的页面级状态。
///
/// 按素材 id 隔离，页面存续期间保留每句的作答，切句或临时切换
/// 模式后回来不丢失；页面关闭后自动释放，不写入本地存储。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/app_logger.dart';
import '../domain/dictation_attempt.dart';
import '../domain/sentence_practice_mode.dart';

const _logTag = 'Dictation';

/// 唯一确定一道听写题。
///
/// [blankRatioPercent] 参与区分：调整比例后得到新题，调回来时恢复原先的作答。
typedef DictationExerciseKey = ({
  int sentenceIndex,
  String text,
  SentencePracticeMode mode,
  int blankRatioPercent,
});

/// 会话内的全部作答。
class DictationSession {
  const DictationSession([this._attempts = const {}]);

  final Map<DictationExerciseKey, DictationAttempt> _attempts;

  /// 读取作答；尚未作答时返回空白题目。
  DictationAttempt attemptFor(DictationExerciseKey key) =>
      _attempts[key] ??
      DictationAttempt.start(
        mode: key.mode,
        text: key.text,
        blankRatioPercent: key.blankRatioPercent,
      );

  DictationSession _withAttempt(
    DictationExerciseKey key,
    DictationAttempt attempt,
  ) => DictationSession({..._attempts, key: attempt});
}

class DictationSessionNotifier extends Notifier<DictationSession> {
  DictationSessionNotifier(this.itemId);

  final String itemId;

  @override
  DictationSession build() => const DictationSession();

  /// 更新整句听写的输入。
  void updateInput(DictationExerciseKey key, String input) {
    final attempt = state.attemptFor(key);
    if (attempt is! FullDictationAttempt || attempt.isChecked) return;
    if (attempt.input == input) return;
    _save(key, attempt.withInput(input));
  }

  /// 更新填空听写中一个空的输入。
  void updateBlankInput(
    DictationExerciseKey key,
    int blankIndex,
    String input,
  ) {
    final attempt = state.attemptFor(key);
    if (attempt is! TypedClozeAttempt || attempt.isChecked) return;
    if (attempt.inputs[blankIndex] == input) return;
    _save(key, attempt.withInputAt(blankIndex, input));
  }

  /// 选词听写：把候选词填入当前空位。
  void placeOption(DictationExerciseKey key, int optionIndex) {
    final attempt = state.attemptFor(key);
    if (attempt is! WordBankClozeAttempt || attempt.isChecked) return;
    _save(key, attempt.withOptionPlaced(optionIndex));
  }

  /// 选词听写：选中一个空作为填写目标，已填的词退回候选。
  void selectBlank(DictationExerciseKey key, int blankIndex) {
    final attempt = state.attemptFor(key);
    if (attempt is! WordBankClozeAttempt || attempt.isChecked) return;
    _save(key, attempt.withBlankSelected(blankIndex));
  }

  /// 检查作答并显示答案。
  void check(DictationExerciseKey key) {
    final attempt = state.attemptFor(key);
    if (attempt.isChecked) return;
    final checked = attempt.checked();
    _save(key, checked);
    // 只记录数量，不记录句子和用户输入。
    AppLogger.log(
      _logTag,
      'event=check itemId=$itemId sentenceIndex=${key.sentenceIndex} '
      'mode=${key.mode.name} blankRatio=${key.blankRatioPercent} '
      'correct=${checked.correctCount} total=${checked.totalCount} '
      'unanswered=${checked.isUnanswered}',
    );
  }

  /// 清空作答，重做同一道题。
  void restart(DictationExerciseKey key) {
    _save(key, state.attemptFor(key).restarted());
    AppLogger.log(
      _logTag,
      'event=restart itemId=$itemId sentenceIndex=${key.sentenceIndex} '
      'mode=${key.mode.name}',
    );
  }

  void _save(DictationExerciseKey key, DictationAttempt attempt) =>
      state = state._withAttempt(key, attempt);
}

/// 听写作答 Provider，参数为素材 id。
final dictationSessionProvider = NotifierProvider.autoDispose
    .family<DictationSessionNotifier, DictationSession, String>(
      DictationSessionNotifier.new,
    );
