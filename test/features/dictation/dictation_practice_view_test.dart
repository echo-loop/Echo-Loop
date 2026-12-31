// 听写练习视图测试：三种作答方式从输入到查看结果的完整交互。
import 'package:echo_loop/features/dictation/domain/dictation_attempt.dart';
import 'package:echo_loop/features/dictation/domain/sentence_practice_mode.dart';
import 'package:echo_loop/features/dictation/providers/dictation_session_provider.dart';
import 'package:echo_loop/features/dictation/widgets/cloze_sentence.dart';
import 'package:echo_loop/features/dictation/widgets/dictation_practice_view.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:echo_loop/widgets/dictionary/dictionary_panel_host.dart';
import 'package:echo_loop/widgets/practice/selectable_sentence_text.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _checkButton = ValueKey('dictation-check-button');
const _nextButton = ValueKey('dictation-next-button');
const _restartButton = ValueKey('dictation-restart-button');

void main() {
  late List<String> events;

  setUp(() => events = []);

  DictationExerciseKey keyFor(SentencePracticeMode mode, String text) =>
      (sentenceIndex: 0, text: text, mode: mode, blankRatioPercent: 40);

  Future<ProviderContainer> pumpView(
    WidgetTester tester,
    DictationExerciseKey key, {
    bool isLast = false,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.light(),
          home: Scaffold(
            body: DictionaryPanelHost(
              child: DictationPracticeView(
                sessionId: 'item-1',
                exerciseKey: key,
                isActive: true,
                isLast: isLast,
                lookupOrigin: const DictionaryLookupOrigin(),
                onAnswerChanged: () => events.add('changed'),
                onChecked: () => events.add('checked'),
                onNext: () => events.add('next'),
                onUnclear: () => events.add('unclear'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return ProviderScope.containerOf(
      tester.element(find.byType(DictationPracticeView)),
    );
  }

  testWidgets('完整听写：输入后检查，展示得分与原句，可继续下一句', (tester) async {
    await pumpView(
      tester,
      keyFor(SentencePracticeMode.fullDictation, 'I went home early.'),
    );
    expect(find.text('显示答案'), findsOneWidget);
    expect(find.text('正确答案'), findsNothing);

    await tester.enterText(find.byType(TextField), 'i want home early');
    await tester.pump();
    expect(find.text('检查'), findsOneWidget);
    await tester.tap(find.byKey(_checkButton));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
    expect(find.text('3/4 个词正确'), findsOneWidget);
    expect(find.text('你的答案'), findsOneWidget);
    expect(find.text('正确答案'), findsOneWidget);

    await tester.tap(find.byKey(_nextButton));
    expect(events, ['changed', 'checked', 'next']);
  });

  testWidgets('完整听写：键盘完成键直接检查，全对时只展示原句', (tester) async {
    await pumpView(
      tester,
      keyFor(SentencePracticeMode.fullDictation, 'Go home.'),
      isLast: true,
    );
    await tester.enterText(find.byType(TextField), 'go home');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.text('全部正确'), findsOneWidget);
    expect(find.text('你的答案'), findsNothing);
    expect(find.text('完成'), findsOneWidget);
  });

  testWidgets('没有作答时直接显示答案，不显示得分', (tester) async {
    await pumpView(
      tester,
      keyFor(SentencePracticeMode.fullDictation, 'Go home.'),
    );
    await tester.tap(find.byKey(_checkButton));
    await tester.pumpAndSettle();
    expect(find.text('正确答案'), findsOneWidget);
    expect(find.textContaining('个词正确'), findsNothing);
  });

  testWidgets('重做清空输入并回到作答状态', (tester) async {
    await pumpView(
      tester,
      keyFor(SentencePracticeMode.fullDictation, 'Go home.'),
    );
    await tester.enterText(find.byType(TextField), 'go');
    await tester.pump();
    await tester.tap(find.byKey(_checkButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_restartButton));
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      isEmpty,
    );
  });

  testWidgets('填空听写：回车依次移到下一个空，填完最后一个空后检查', (tester) async {
    final key = keyFor(
      SentencePracticeMode.typedCloze,
      'Purple elephants quietly climb mountains',
    );
    final container = await pumpView(tester, key);
    TypedClozeAttempt attempt() =>
        container.read(dictationSessionProvider('item-1')).attemptFor(key)
            as TypedClozeAttempt;
    final answers = [for (final blank in attempt().exercise.blanks) blank.text];
    expect(answers, hasLength(2));

    await tester.enterText(
      find.byKey(const ValueKey('dictation-blank-0')),
      answers[0],
    );
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    expect(attempt().isChecked, isFalse);
    // 焦点已移到第二个空，直接输入即可。
    tester.testTextInput.enterText('wrong');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(attempt().isChecked, isTrue);
    expect(attempt().answers, [answers[0], 'wrong']);
    expect(find.text('1/2 个词正确'), findsOneWidget);
    expect(find.textContaining(answers[1], findRichText: true), findsOneWidget);
  });

  testWidgets('填空听写：空格移到下一个空且不写入内容，最后一个空不会误触发检查', (tester) async {
    final key = keyFor(
      SentencePracticeMode.typedCloze,
      'Purple elephants quietly climb mountains',
    );
    final container = await pumpView(tester, key);
    TypedClozeAttempt attempt() =>
        container.read(dictationSessionProvider('item-1')).attemptFor(key)
            as TypedClozeAttempt;
    bool hasFocus(int index) => tester
        .widget<TextField>(find.byKey(ValueKey('dictation-blank-$index')))
        .focusNode!
        .hasFocus;

    final first = find.byKey(const ValueKey('dictation-blank-0'));
    await tester.enterText(first, 'one ');
    await tester.pump();
    expect(attempt().answers, ['one', '']);
    expect(hasFocus(1), isTrue);

    tester.testTextInput.enterText('two ');
    await tester.pump();
    expect(attempt().answers, ['one', 'two']);
    expect(hasFocus(1), isTrue);
    expect(attempt().isChecked, isFalse);
  });

  testWidgets('填空听写：输入法未上屏的拼写含空格时不跳转', (tester) async {
    final key = keyFor(
      SentencePracticeMode.typedCloze,
      'Purple elephants quietly climb mountains',
    );
    await pumpView(tester, key);
    final first = find.byKey(const ValueKey('dictation-blank-0'));
    await tester.showKeyboard(first);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'ni hao',
        selection: TextSelection.collapsed(offset: 6),
        composing: TextRange(start: 0, end: 6),
      ),
    );
    await tester.pump();
    final field = tester.widget<TextField>(first);
    expect(field.controller!.text, 'ni hao');
    expect(field.focusNode!.hasFocus, isTrue);
  });

  testWidgets('macOS 上输入框聚焦时切到英文，检查后恢复原输入法', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    const channel = MethodChannel('top.echo-loop/input_source');
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call.method);
      return true;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    try {
      await pumpView(
        tester,
        keyFor(
          SentencePracticeMode.typedCloze,
          'Purple elephants quietly climb mountains',
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, ['activateEnglish']);

      // 在两个空之间移动不重复切换。
      tester.testTextInput.enterText('one ');
      await tester.pumpAndSettle();
      expect(calls, ['activateEnglish']);

      await tester.tap(find.byKey(_checkButton));
      await tester.pumpAndSettle();
      expect(calls, ['activateEnglish', 'restore']);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('选词填空：点选、取回、检查', (tester) async {
    final key = keyFor(
      SentencePracticeMode.wordBankCloze,
      'Purple elephants quietly climb mountains',
    );
    final container = await pumpView(tester, key);
    WordBankClozeAttempt attempt() =>
        container.read(dictationSessionProvider('item-1')).attemptFor(key)
            as WordBankClozeAttempt;

    Finder option(int index) => find.byKey(ValueKey('dictation-option-$index'));
    await tester.tap(option(0));
    await tester.pump();
    expect(tester.widget<OutlinedButton>(option(0)).onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('dictation-slot-0')));
    await tester.pump();
    expect(tester.widget<OutlinedButton>(option(0)).onPressed, isNotNull);

    for (final blank in attempt().exercise.blanks) {
      await tester.tap(option(attempt().options.indexOf(blank.text)));
      await tester.pump();
    }
    await tester.tap(find.byKey(_checkButton));
    await tester.pumpAndSettle();
    expect(find.text('全部正确'), findsOneWidget);
  });

  testWidgets('填空结果就地批改：错词带删除线，间隔和答案不带', (tester) async {
    final key = keyFor(
      SentencePracticeMode.typedCloze,
      'Purple elephants quietly climb mountains',
    );
    final container = await pumpView(tester, key);
    final attempt =
        container.read(dictationSessionProvider('item-1')).attemptFor(key)
            as TypedClozeAttempt;
    final answers = [for (final blank in attempt.exercise.blanks) blank.text];
    await tester.enterText(
      find.byKey(const ValueKey('dictation-blank-0')),
      answers[0],
    );
    await tester.enterText(
      find.byKey(const ValueKey('dictation-blank-1')),
      'wrong',
    );
    await tester.pump();
    await tester.tap(find.byKey(_checkButton));
    await tester.pumpAndSettle();

    final styles = <String, TextStyle?>{};
    final text = tester.widget<RichText>(
      find.descendant(
        of: find.byType(SelectableSentenceText),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is RichText && widget.text.toPlainText().contains('wrong'),
        ),
      ),
    );
    text.text.visitChildren((span) {
      if (span is TextSpan && span.text != null) {
        styles[span.text!] = span.style;
      }
      return true;
    });
    expect(text.text.toPlainText(), contains('wrong ${answers[1]}'));
    expect(styles['wrong']?.decoration, TextDecoration.lineThrough);
    expect(styles[' ']?.decoration, isNot(TextDecoration.lineThrough));
    expect(styles[answers[1]]?.decoration, isNot(TextDecoration.lineThrough));
    expect(styles[answers[0]]?.color, AppTheme.successColor);
  });

  for (final mode in [
    SentencePracticeMode.typedCloze,
    SentencePracticeMode.wordBankCloze,
  ]) {
    testWidgets('宽屏下短句与按钮一起居中 ${mode.name}', (tester) async {
      await pumpView(tester, keyFor(mode, 'Go home now.'));
      final sentence = tester.getRect(
        find
            .descendant(
              of: find.byType(ClozeSentence),
              matching: find.byType(Wrap),
            )
            .first,
      );
      final view = tester.getRect(find.byType(DictationPracticeView));
      expect(sentence.width, lessThan(400));
      expect(sentence.center.dx, closeTo(view.center.dx, 0.5));
    });
  }

  testWidgets('没有可听写单词时给出说明，仍可继续', (tester) async {
    await pumpView(tester, keyFor(SentencePracticeMode.typedCloze, '♪ ♪'));
    expect(find.text('这句话没有可听写的单词'), findsOneWidget);
    await tester.tap(find.byKey(_checkButton));
    await tester.pumpAndSettle();
    expect(find.byKey(_nextButton), findsOneWidget);
  });
}
