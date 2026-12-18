import 'package:echo_loop/features/scheduled_flashcard/application/flashcard_auto_advance.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<FlashcardAutoAdvanceAction> elapsed;
  late List<FlashcardAutoAdvanceState> changes;

  FlashcardAutoAdvance create() {
    elapsed = [];
    changes = [];
    return FlashcardAutoAdvance(
      onChanged: changes.add,
      onElapsed: elapsed.add,
      log: (_) {},
    );
  }

  test('倒计时到点只回调一次对应操作，并回到空闲', () {
    fakeAsync((async) {
      final autoAdvance = create();
      autoAdvance.start(
        FlashcardAutoAdvanceAction.revealAnswer,
        const Duration(seconds: 3),
      );
      expect(autoAdvance.isCountingDown, isTrue);
      async.elapse(const Duration(milliseconds: 2999));
      expect(elapsed, isEmpty);
      async.elapse(const Duration(milliseconds: 1));
      expect(elapsed, [FlashcardAutoAdvanceAction.revealAnswer]);
      expect(autoAdvance.state.countdown, isNull);
      async.elapse(const Duration(seconds: 10));
      expect(elapsed, hasLength(1));
    });
  });

  test('重新开始会替换旧倒计时，旧倒计时不会触发', () {
    fakeAsync((async) {
      final autoAdvance = create();
      autoAdvance.start(
        FlashcardAutoAdvanceAction.rateGood,
        const Duration(seconds: 3),
      );
      final first = autoAdvance.state.countdown!;
      async.elapse(const Duration(seconds: 2));
      autoAdvance.start(
        FlashcardAutoAdvanceAction.rateGood,
        const Duration(seconds: 3),
      );
      expect(autoAdvance.state.countdown!.id, greaterThan(first.id));
      async.elapse(const Duration(seconds: 2));
      expect(elapsed, isEmpty);
      async.elapse(const Duration(seconds: 1));
      expect(elapsed, [FlashcardAutoAdvanceAction.rateGood]);
    });
  });

  test('取消后不触发，可以再次开始', () {
    fakeAsync((async) {
      final autoAdvance = create();
      autoAdvance.start(
        FlashcardAutoAdvanceAction.revealAnswer,
        const Duration(seconds: 1),
      );
      autoAdvance.cancel('test');
      async.elapse(const Duration(seconds: 2));
      expect(elapsed, isEmpty);
      expect(autoAdvance.state.countdown, isNull);

      autoAdvance.start(
        FlashcardAutoAdvanceAction.revealAnswer,
        const Duration(seconds: 1),
      );
      async.elapse(const Duration(seconds: 1));
      expect(elapsed, hasLength(1));
    });
  });

  test('用户接管停止倒计时且拒绝新倒计时，reset 后恢复', () {
    fakeAsync((async) {
      final autoAdvance = create();
      autoAdvance.start(
        FlashcardAutoAdvanceAction.rateGood,
        const Duration(seconds: 1),
      );
      autoAdvance.takeOver('dictionary');
      expect(autoAdvance.isUserTakeover, isTrue);
      expect(autoAdvance.state.countdown, isNull);
      autoAdvance.start(
        FlashcardAutoAdvanceAction.rateGood,
        const Duration(seconds: 1),
      );
      async.elapse(const Duration(seconds: 2));
      expect(elapsed, isEmpty);
      expect(autoAdvance.state.countdown, isNull);

      autoAdvance.reset();
      expect(autoAdvance.isUserTakeover, isFalse);
      autoAdvance.start(
        FlashcardAutoAdvanceAction.revealAnswer,
        const Duration(seconds: 1),
      );
      async.elapse(const Duration(seconds: 1));
      expect(elapsed, [FlashcardAutoAdvanceAction.revealAnswer]);
    });
  });

  test('空闲时取消和重置不产生状态通知', () {
    final autoAdvance = create();
    autoAdvance.cancel('noop');
    autoAdvance.reset();
    expect(changes, isEmpty);
  });
}
