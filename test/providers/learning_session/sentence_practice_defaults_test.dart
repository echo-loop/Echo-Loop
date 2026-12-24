// 难句跟读与补练的停顿、遍数计算测试。
import 'package:flutter_test/flutter_test.dart';
import 'package:echo_loop/providers/learning_session/sentence_practice_defaults.dart';

void main() {
  // ============================================================
  // listenAndRepeatPauseCalculator
  // ============================================================
  group('listenAndRepeatPauseCalculator', () {
    test('零时长返回最小值 2000ms', () {
      final result = listenAndRepeatPauseCalculator(Duration.zero);
      expect(result, const Duration(milliseconds: 2000));
    });

    test('500ms × 2 = 1000ms 小于 2000ms，返回 2000ms', () {
      final result = listenAndRepeatPauseCalculator(
        const Duration(milliseconds: 500),
      );
      expect(result, const Duration(milliseconds: 2000));
    });

    test('999ms × 2 = 1998ms 小于 2000ms，返回 2000ms', () {
      final result = listenAndRepeatPauseCalculator(
        const Duration(milliseconds: 999),
      );
      expect(result, const Duration(milliseconds: 2000));
    });

    test('1000ms × 2 = 2000ms 等于最小值，返回 2000ms', () {
      final result = listenAndRepeatPauseCalculator(
        const Duration(milliseconds: 1000),
      );
      expect(result, const Duration(milliseconds: 2000));
    });

    test('1001ms → 1000 + 600 = 1600ms，clamp 到 2000ms', () {
      final result = listenAndRepeatPauseCalculator(
        const Duration(milliseconds: 1001),
      );
      expect(result, const Duration(milliseconds: 2000));
    });

    test('1500ms → 1000 + 900 = 1900ms，clamp 到 2000ms', () {
      final result = listenAndRepeatPauseCalculator(
        const Duration(milliseconds: 1500),
      );
      expect(result, const Duration(milliseconds: 2000));
    });

    test('5000ms → 1000 + 3000 = 4000ms', () {
      final result = listenAndRepeatPauseCalculator(
        const Duration(milliseconds: 5000),
      );
      expect(result, const Duration(milliseconds: 4000));
    });

    test('返回值始终为 Duration 类型', () {
      final result = listenAndRepeatPauseCalculator(const Duration(seconds: 3));
      expect(result, isA<Duration>());
      // 3s → 1000 + 1800 = 2800ms
      expect(result.inMilliseconds, 2800);
    });
  });

  // ============================================================
  // targetPlayCountForDifficulty
  // ============================================================
  group('targetPlayCountForDifficulty（当前各档统一 3 遍）', () {
    test('各难度档均返回 3', () {
      for (final v in [0, 1, 2, 3, 4]) {
        expect(targetPlayCountForDifficulty(v), 3, reason: 'difficulty=$v');
      }
    });

    test('越界 / 负数同样返回 3', () {
      expect(targetPlayCountForDifficulty(-1), 3);
      expect(targetPlayCountForDifficulty(-100), 3);
      expect(targetPlayCountForDifficulty(5), 3);
      expect(targetPlayCountForDifficulty(999), 3);
    });
  });
}
