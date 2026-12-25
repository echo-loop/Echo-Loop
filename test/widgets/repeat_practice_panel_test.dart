import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/models/speech_practice_models.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:echo_loop/widgets/common/recording_button.dart';
import 'package:echo_loop/widgets/common/repeat_practice_panel.dart';

/// 验证 panel 不再承担权限引导职责（已交给入口前置弹窗）。
///
/// 关键回归：
/// - `permissionDenied` 状态下不再显示「前往设置」按钮（按钮槽位仍展示录音按钮）
/// - 失败时按状态显示本地化文案，不把底层异常原文展示给用户
void main() {
  Future<Widget> wrap(Widget child) async {
    return MaterialApp(
      locale: const Locale('en'),
      supportedLocales: const [Locale('en'), Locale('zh')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.light(),
      home: Scaffold(
        body: Center(child: SizedBox(width: 320, child: child)),
      ),
    );
  }

  testWidgets('permissionDenied 状态不再显示「前往设置」按钮', (tester) async {
    await tester.pumpWidget(
      await wrap(
        Builder(
          builder: (context) => RepeatPracticePanel(
            l10n: AppLocalizations.of(context)!,
            theme: Theme.of(context),
            isInPause: true,
            recordingMode: RecordingButtonMode.idle,
            currentAttempt: const SpeechPracticeAttempt(
              promptId: 'attempt-1',
              status: SpeechPracticeAttemptStatus.permissionDenied,
            ),
            onRecordTap: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 「前往设置」入口已迁移至入口前置弹窗；panel 内不再出现。
    expect(find.text('Go to Settings'), findsNothing);
    // 录音按钮仍然存在（点击会重新进入权限流程）。
    expect(find.byType(RecordingButton), findsOneWidget);
  });

  const rawError = 'The request connection took longer than 0:00:15.000000';
  final failureCases =
      <String, (SpeechPracticeAttempt, String Function(AppLocalizations))>{
        '评分请求失败': (
          const SpeechPracticeAttempt(
            promptId: 'attempt-1',
            filePath: '/tmp/repeat.wav',
            status: SpeechPracticeAttemptStatus.error,
            errorMessage: rawError,
          ),
          (l10n) => l10n.recordingRatingFailed,
        ),
        '录音失败': (
          const SpeechPracticeAttempt(
            promptId: 'attempt-1',
            status: SpeechPracticeAttemptStatus.error,
            errorMessage: rawError,
          ),
          (l10n) => l10n.recordingFailedRetry,
        ),
        '未检测到英语': (
          const SpeechPracticeAttempt(
            promptId: 'attempt-1',
            filePath: '/tmp/repeat.wav',
            status: SpeechPracticeAttemptStatus.noEnglishDetected,
            errorMessage: rawError,
          ),
          (l10n) => l10n.listenAndRepeatRecognitionNoEnglish,
        ),
        '权限被拒绝': (
          const SpeechPracticeAttempt(
            promptId: 'attempt-1',
            status: SpeechPracticeAttemptStatus.permissionDenied,
            errorMessage: rawError,
          ),
          (l10n) => l10n.recordingFailedRetry,
        ),
      };
  for (final MapEntry(key: name, value: (attempt, expectedText))
      in failureCases.entries) {
    testWidgets('$name时显示本地化文案，不显示异常原文', (tester) async {
      late AppLocalizations l10n;
      await tester.pumpWidget(
        await wrap(
          Builder(
            builder: (context) {
              l10n = AppLocalizations.of(context)!;
              return RepeatPracticePanel(
                l10n: l10n,
                theme: Theme.of(context),
                isInPause: true,
                recordingMode: RecordingButtonMode.idle,
                currentAttempt: attempt,
                onRecordTap: () {},
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(rawError), findsNothing);
      expect(find.text(expectedText(l10n)), findsOneWidget);
    });
  }

  testWidgets('仅显式启用时在录音 badge 生命周期内显示 AI 评估按钮', (tester) async {
    const attempt = SpeechPracticeAttempt(
      promptId: 'retell:a1:0',
      filePath: '/tmp/retell.m4a',
      status: SpeechPracticeAttemptStatus.passed,
      score: .8,
    );
    await tester.pumpWidget(
      await wrap(
        Builder(
          builder: (context) => RepeatPracticePanel(
            l10n: AppLocalizations.of(context)!,
            theme: Theme.of(context),
            isInPause: true,
            currentAttempt: attempt,
            onRecordTap: () {},
            showAiReviewButton: true,
            onAiReviewTap: () {},
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('retell_ai_review_button')), findsOneWidget);
    expect(find.text('AI review'), findsOneWidget);
    expect(find.byIcon(Icons.auto_awesome_rounded), findsOneWidget);
  });

  testWidgets('AI 评估加载时仍保留可识别的胶囊标签', (tester) async {
    const attempt = SpeechPracticeAttempt(
      promptId: 'retell:a1:0',
      filePath: '/tmp/retell.m4a',
      status: SpeechPracticeAttemptStatus.passed,
      score: .8,
    );
    await tester.pumpWidget(
      await wrap(
        Builder(
          builder: (context) => RepeatPracticePanel(
            l10n: AppLocalizations.of(context)!,
            theme: Theme.of(context),
            isInPause: true,
            currentAttempt: attempt,
            onRecordTap: () {},
            showAiReviewButton: true,
            isAiReviewLoading: true,
            onAiReviewTap: () {},
          ),
        ),
      ),
    );

    expect(find.text('AI review'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('只要有录音就显示 badge，评分失败时降级为录音', (tester) async {
    const attempt = SpeechPracticeAttempt(
      promptId: 'attempt-1',
      filePath: '/tmp/attempt.m4a',
      status: SpeechPracticeAttemptStatus.noEnglishDetected,
    );
    await tester.pumpWidget(
      await wrap(
        Builder(
          builder: (context) => RepeatPracticePanel(
            l10n: AppLocalizations.of(context)!,
            theme: Theme.of(context),
            isInPause: true,
            currentAttempt: attempt,
            onRecordTap: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Recording'), findsOneWidget);
  });
}
