import 'package:echo_loop/widgets/common/recording_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 录音按钮要让用户看出是否检测到人声。
void main() {
  const mic = ValueKey('recording-mic');
  const voiceBars = ValueKey('recording-voice-bars');

  Widget wrap({
    required RecordingButtonMode mode,
    bool isVoiceActive = false,
    bool disableAnimations = false,
    VoidCallback? onTap,
  }) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: Center(
        child: RecordingButton(
          mode: mode,
          isVoiceActive: isVoiceActive,
          onTap: onTap ?? () {},
        ),
      ),
    ),
  );

  testWidgets('录音中按是否检测到人声在话筒和声波条之间切换', (tester) async {
    await tester.pumpWidget(wrap(mode: RecordingButtonMode.recording));
    expect(find.byKey(mic), findsOneWidget);
    expect(find.byKey(voiceBars), findsNothing);

    await tester.pumpWidget(
      wrap(mode: RecordingButtonMode.recording, isVoiceActive: true),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.byKey(voiceBars), findsOneWidget);
    expect(find.byKey(mic), findsNothing);

    await tester.pumpWidget(wrap(mode: RecordingButtonMode.recording));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.byKey(mic), findsOneWidget);
    expect(find.byKey(voiceBars), findsNothing);
  });

  testWidgets('等待开口时话筒有明显的明暗变化', (tester) async {
    double opacity() =>
        tester.widget<FadeTransition>(find.byKey(mic)).opacity.value;

    await tester.pumpWidget(wrap(mode: RecordingButtonMode.recording));
    await tester.pump();
    expect(opacity(), closeTo(1, 0.01));

    await tester.pump(const Duration(milliseconds: 1200));
    expect(opacity(), lessThan(0.5));

    await tester.pump(const Duration(milliseconds: 1200));
    expect(opacity(), closeTo(1, 0.01));
  });

  testWidgets('未录音时忽略人声状态，且没有持续动画', (tester) async {
    await tester.pumpWidget(
      wrap(mode: RecordingButtonMode.recording, isVoiceActive: true),
    );
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pumpWidget(
      wrap(mode: RecordingButtonMode.idle, isVoiceActive: true),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(mic), findsOneWidget);
    expect(find.byKey(voiceBars), findsNothing);
  });

  testWidgets('系统减少动画时保持静止，仍能区分是否检测到人声', (tester) async {
    await tester.pumpWidget(
      wrap(mode: RecordingButtonMode.recording, disableAnimations: true),
    );
    expect(tester.hasRunningAnimations, isFalse);

    await tester.pumpWidget(
      wrap(
        mode: RecordingButtonMode.recording,
        isVoiceActive: true,
        disableAnimations: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(voiceBars), findsOneWidget);
    expect(find.byKey(mic), findsNothing);
  });

  testWidgets('说话动画期间仍可点击停止', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      wrap(
        mode: RecordingButtonMode.recording,
        isVoiceActive: true,
        onTap: () => taps++,
      ),
    );
    await tester.tap(find.byType(RecordingButton));
    expect(taps, 1);
  });
}
