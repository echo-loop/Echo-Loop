/// DictionaryPanel 内容渲染测试（本地词典源各数据场景）
///
/// 使用预置缓存的内存数据库构造真实 DictionaryService（命中缓存，不发网络请求），
/// 验证弹窗在各种数据场景下的 UI 渲染。
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/providers/pronunciation/pronunciation_providers.dart';
import 'package:echo_loop/providers/saved_word_provider.dart';
import 'package:echo_loop/utils/saved_text_index.dart';
import 'package:echo_loop/models/dict_entry.dart';
import 'package:echo_loop/services/dictionary_service.dart';
import 'package:echo_loop/services/pronunciation/local_audio_clip_player.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:echo_loop/widgets/animated_bookmark_icon.dart';
import 'package:echo_loop/widgets/dictionary/dictionary_panel_host.dart';
import 'package:echo_loop/widgets/tts/speak_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/mock_providers.dart';

/// 词典设置读取的 SharedPreferences（在 setUp 注入），供 [_buildTestPage] override
late SharedPreferences _prefs;

/// 记录桩控制器每次 TTS 文本预热的入参（在 setUp 清空），
/// 供断言「打开弹窗即以单词本身预热」。

/// 记录面板交给统一朗读入口预热的标题单词（在 setUp 清空）。
final List<String> _headwordPrewarmCalls = [];
final List<String> _autoSpeakCalls = [];
String? _initialSpeakingKey;
int _textPlaybackStopCalls = 0;

/// 记录词典自动发音调用，避免测试触碰真实音频播放器。
class _StubTextPlaybackController extends TextPlaybackController {
  @override
  TextPlaybackState build() =>
      TextPlaybackState(playingKey: _initialSpeakingKey);

  @override
  Future<void> speak(
    String text, {
    String? key,
    bool promptIfModelMissing = true,
  }) async {
    _autoSpeakCalls.add(text);
    state = TextPlaybackState(playingKey: key ?? text);
  }

  @override
  Future<AudioPlaybackResult> speakWithResult(
    String text, {
    String? key,
    bool promptIfModelMissing = true,
  }) async {
    await speak(text, key: key, promptIfModelMissing: promptIfModelMissing);
    return AudioPlaybackResult.completed;
  }

  @override
  Future<void> prewarmWord(String word, {required Object owner}) async {
    _headwordPrewarmCalls.add(word);
  }

  @override
  Future<void> prewarmText(String text, {required Object owner}) async {
    _headwordPrewarmCalls.add(text);
  }

  @override
  Future<void> prewarmTexts(
    Iterable<String> texts, {
    required Object owner,
  }) async {}

  @override
  void cancelTextPrewarm({required Object owner}) {}

  @override
  Future<void> stop() async {
    _textPlaybackStopCalls++;
  }
}

/// 测试用在线词典服务：预置词条直接返回，其它词一律未收录。
///
/// 不走真实数据库与网络：widget 测试中异步 I/O 会留下未完成的 Timer。
MockDictionaryService _createTestDictionaryService() {
  final service = MockDictionaryService();
  when(() => service.lookup(any())).thenAnswer((invocation) async {
    final word = invocation.positionalArguments.first as String;
    final json = _seededEntries[dictionaryQueryKey(word)];
    return json == null ? null : DictEntry.fromApiJson(json);
  });
  return service;
}

final _seededEntries = <String, Map<String, Object?>>{
  'abandon': {
    'headword': 'abandon',
    'phonetic': 'əbændən',
    'definitions': [
      {
        'pos': 'vt',
        'translations': ['放弃', '抛弃'],
        'examples': <Object?>[],
      },
      {
        'pos': 'n',
        'translations': ['放任', '狂热'],
        'examples': <Object?>[],
      },
    ],
    'collins': 3,
    'tags': ['gk', 'cet4', 'cet6', 'ky', 'toefl', 'gre'],
  },
  'hello': {
    'headword': 'hello',
    'phonetic': 'heləu',
    'definitions': [
      {
        'pos': 'int',
        'translations': ['你好'],
        'examples': <Object?>[],
      },
    ],
    'collins': 0,
    'tags': <Object?>[],
  },
  'run': {
    'headword': 'run',
    'phonetic': 'rʌn',
    'definitions': [
      {
        'pos': 'vi',
        'translations': ['跑', '奔'],
        'examples': <Object?>[],
      },
    ],
    'collins': 5,
    'tags': ['zk', 'gk', 'cet4'],
  },
};

late DictionaryService _dictionaryService;

class _FakeSavedWordTexts extends SavedWordTexts {
  _FakeSavedWordTexts(this.value);
  final Set<String> value;

  @override
  Stream<Set<String>> build() => Stream.value(value);
}

/// 构建打开面板的测试页面（经 DictionaryPanelHost 非 modal 打开）
Widget _buildTestPage(
  String word, {
  String? sentenceText,
  GlobalKey<DictionaryPanelHostState>? hostKey,
  Set<String> savedWords = const {},
}) {
  return ProviderScope(
    overrides: dedupeOverrides([
      analyticsOverride(),
      isAuthenticatedProvider.overrideWithValue(true),
      dictionaryServiceOverride(_dictionaryService),
      sharedPreferencesProvider.overrideWithValue(_prefs),
      textPlaybackProvider.overrideWith(_StubTextPlaybackController.new),
      savedTextIndexProvider.overrideWithValue(const SavedTextIndex.empty()),
      savedWordTextsProvider.overrideWith(
        () => _FakeSavedWordTexts(savedWords),
      ),
    ]),
    child: MaterialApp(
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
        body: DictionaryPanelHost(
          key: hostKey,
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => DictionaryPanelHost.of(context).show(
                DictionaryPanelQuery(word: word, sentenceText: sentenceText),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 打开弹窗并等待渲染
///
/// 先 pump 让异步 lookup 完成（避免 CircularProgressIndicator 动画
/// 导致 pumpAndSettle 永远等不到 settle），再 pumpAndSettle 等弹窗动画结束。
Future<void> _openSheet(WidgetTester tester, String word) async {
  await tester.pumpWidget(_buildTestPage(word));
  await tester.tap(find.text('Open'));
  await tester.pump();
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
    _headwordPrewarmCalls.clear();
    _autoSpeakCalls.clear();
    _initialSpeakingKey = null;
    _textPlaybackStopCalls = 0;
    _dictionaryService = _createTestDictionaryService();
  });

  group('DictionaryPanel', () {
    testWidgets('关闭面板不会停止宿主页正在播放的句子', (tester) async {
      _initialSpeakingKey = 'favorite-vocabulary-review-source';
      await _prefs.setString(
        'dictionary_settings',
        '{"autoSpeakOnLookup":false}',
      );
      await _openSheet(tester, 'run');

      await tester.tap(find.byKey(const Key('dict_panel_close')));
      await tester.pumpAndSettle();

      expect(_textPlaybackStopCalls, 0);
    });

    testWidgets('关闭面板仍会停止词典自身发起的朗读', (tester) async {
      _initialSpeakingKey = 'run';
      await _openSheet(tester, 'run');

      await tester.tap(find.byKey(const Key('dict_panel_close')));
      await tester.pumpAndSettle();

      expect(_textPlaybackStopCalls, greaterThan(0));
    });

    testWidgets('关闭面板立即停止自动发音', (tester) async {
      await _openSheet(tester, 'run');

      await tester.tap(find.byKey(const Key('dict_panel_close')));

      expect(_textPlaybackStopCalls, greaterThan(0));
    });

    testWidgets('TTS 开始时不会被词典面板监听器再次停止', (tester) async {
      await _prefs.setString(
        'dictionary_settings',
        '{"autoSpeakOnLookup":false}',
      );
      await _openSheet(tester, 'run');

      await tester.tap(find.byType(SpeakButton));
      await tester.pump();

      expect(_textPlaybackStopCalls, 0);
    });

    testWidgets('显示完整词典内容（音标、释义、星级、标签）', (tester) async {
      await _openSheet(tester, 'abandon');

      // 单词
      expect(find.text('abandon'), findsOneWidget);
      // 音标
      expect(find.text('/əbændən/'), findsOneWidget);
      // 释义（多行）
      expect(find.text('放弃, 抛弃'), findsOneWidget);
      expect(find.text('放任, 狂热'), findsOneWidget);
      // 词性标签
      expect(find.text('vt.'), findsOneWidget);
      expect(find.text('n.'), findsOneWidget);
      // 考试标签（只显示 cet4/cet6/toefl/gre，不显示 gk/ky）
      expect(find.text('CET4'), findsOneWidget);
      expect(find.text('CET6'), findsOneWidget);
      expect(find.text('TOEFL'), findsOneWidget);
      expect(find.text('GRE'), findsOneWidget);
    });

    testWidgets('柯林斯星级渲染正确数量的星星', (tester) async {
      await _openSheet(tester, 'abandon');

      // collins=3，应有 5 个星星图标
      final starIcons = find.byIcon(Icons.star_rounded);
      expect(starIcons, findsNWidgets(5));
    });

    testWidgets('无星级时不显示星星', (tester) async {
      await _openSheet(tester, 'hello');

      // collins=0，不应有星星图标
      expect(find.byIcon(Icons.star_rounded), findsNothing);
    });

    testWidgets('无考试标签时不显示标签', (tester) async {
      await _openSheet(tester, 'hello');

      // tag 为空
      expect(find.text('CET4'), findsNothing);
      expect(find.text('CET6'), findsNothing);
      expect(find.text('TOEFL'), findsNothing);
      expect(find.text('IELTS'), findsNothing);
      expect(find.text('GRE'), findsNothing);
    });

    testWidgets('未收录单词显示提示', (tester) async {
      await _openSheet(tester, 'xyznotaword');

      expect(find.text('xyznotaword'), findsOneWidget);
      expect(find.text('Word not found in dictionary'), findsOneWidget);
    });

    testWidgets('未收录单词标题会去掉前后标点', (tester) async {
      await _openSheet(tester, 'prioritize.');

      expect(find.text('prioritize'), findsOneWidget);
      expect(find.text('prioritize.'), findsNothing);
      expect(find.text('Word not found in dictionary'), findsOneWidget);
    });

    testWidgets('标题保留右侧撇号（dogs\' 不被截断）', (tester) async {
      await _openSheet(tester, '"Dogs\'"');

      // 标题剥首尾引号、保留原大小写与右撇号
      expect(find.text("Dogs'"), findsOneWidget);
      expect(find.text('Word not found in dictionary'), findsOneWidget);
    });

    testWidgets('未收录变形词不回退原形', (tester) async {
      await _openSheet(tester, 'running');

      expect(find.text('running'), findsWidgets);
      expect(find.text('/rʌn/'), findsNothing);
      expect(find.text('Word not found in dictionary'), findsOneWidget);
    });

    testWidgets('标题保留大小写，本地查询仍大小写不敏感（Abandon）', (tester) async {
      await _openSheet(tester, 'Abandon');

      expect(find.text('Abandon'), findsOneWidget);
      expect(find.text('/əbændən/'), findsOneWidget);
    });

    // NOTE: AI 解析功能已暂时隐藏（见 dictionary_panel.dart），
    // 相关测试待功能恢复后重新添加。

    testWidgets('打开弹窗即以单词本身预热（不等 AI 查询返回）', (tester) async {
      await tester.pumpWidget(_buildTestPage('running'));
      await tester.tap(find.text('Open'));
      // 仅 pump 一帧：弹窗刚插入、initState 已执行，查词 microtask 尚未落定。
      await tester.pump();

      // 首次预热应为单词本身（归一化词形），先于查词完成的完整批次。
      expect(_headwordPrewarmCalls, isNotEmpty);
      expect(_headwordPrewarmCalls.first, 'running');

      // 未收录的变形词不产生原形结果，初始预热不被后续查询改写。
      await tester.pumpAndSettle();
      expect(_headwordPrewarmCalls.first, 'running');
    });

    testWidgets('默认开启时打开查词面板自动发音且不因重建重复播放', (tester) async {
      await _openSheet(tester, 'running');

      expect(_autoSpeakCalls, ['running']);
      await tester.pump();
      expect(_autoSpeakCalls, ['running']);
    });

    testWidgets('切换到新词时自动发音一次', (tester) async {
      final hostKey = GlobalKey<DictionaryPanelHostState>();
      await tester.pumpWidget(_buildTestPage('running', hostKey: hostKey));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      hostKey.currentState!.show(const DictionaryPanelQuery(word: 'walk'));
      await tester.pump();

      expect(_autoSpeakCalls, ['running', 'walk']);
    });

    testWidgets('显示文本被编辑过的收藏按原唯一键显示已收藏', (tester) async {
      final hostKey = GlobalKey<DictionaryPanelHostState>();
      await tester.pumpWidget(
        _buildTestPage('run', hostKey: hostKey, savedWords: {'hold on to'}),
      );
      bool isSaved() => tester
          .widget<AnimatedBookmarkIcon>(
            find.byKey(const Key('dict_panel_bookmark')),
          )
          .isSaved;

      hostKey.currentState!.show(
        const DictionaryPanelQuery(word: 'hold on to ... paper'),
      );
      await tester.pumpAndSettle();
      expect(isSaved(), isFalse);

      hostKey.currentState!.show(
        const DictionaryPanelQuery(
          word: 'hold on to ... paper',
          bookmarkKey: 'hold on to',
        ),
      );
      await tester.pumpAndSettle();
      expect(isSaved(), isTrue);
    });

    testWidgets('关闭自动发音后查词不触发播放', (tester) async {
      await _prefs.setString(
        'dictionary_settings',
        '{"autoSpeakOnLookup":false}',
      );
      await _openSheet(tester, 'running');

      expect(_autoSpeakCalls, isEmpty);
    });

    testWidgets('打开弹窗时标题单词交给统一入口预热（CDN 优先，TTS 兜底）', (tester) async {
      await _openSheet(tester, 'running');

      expect(_headwordPrewarmCalls, isNotEmpty);
      expect(_headwordPrewarmCalls, everyElement('running'));
    });

    testWidgets('标题预热保留查词大小写，与标题点击朗读的文本一致', (tester) async {
      await _openSheet(tester, 'US');

      expect(_headwordPrewarmCalls, isNotEmpty);
      expect(_headwordPrewarmCalls, everyElement('US'));
    });

    testWidgets('弹窗内容可滚动', (tester) async {
      await _openSheet(tester, 'abandon');

      expect(find.byType(SingleChildScrollView), findsOneWidget);
    });

    testWidgets('滑入动画期间内容区不套 AnimatedSwitcher（防闪烁），滑入结束后启用', (tester) async {
      await tester.pumpWidget(_buildTestPage('abandon'));
      await tester.tap(find.text('Open'));
      // 滑入途中（弹窗进场动画约 250ms）：内容区应直接渲染，无切换过渡
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(AnimatedSwitcher), findsNothing);

      // 滑入结束后：启用 AnimatedSwitcher 供切换数据源平滑过渡
      await tester.pumpAndSettle();
      expect(find.byType(AnimatedSwitcher), findsOneWidget);
    });
  });
}
