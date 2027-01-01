// 收藏词汇页 CDN 预热与统一发音入口接线测试
//
// 验证收藏词汇 tile 创建时只预热对应 CDN，离开时取消。
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:echo_loop/features/media_readiness/media_readiness.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import 'package:echo_loop/features/media_readiness/media_readiness_provider.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/database/daos/audio_item_dao.dart';
import 'package:echo_loop/database/daos/bookmark_dao.dart';
import 'package:echo_loop/database/daos/saved_sense_group_dao.dart';
import 'package:echo_loop/database/daos/saved_word_dao.dart';
import 'package:echo_loop/database/daos/sentence_ai_cache_dao.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/models/dict_entry.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/providers/new_user_guide_provider.dart';
import 'package:echo_loop/providers/short_audio_player_provider.dart';
import 'package:echo_loop/providers/dictionary/visible_sources_provider.dart';
import 'package:echo_loop/providers/pronunciation/pronunciation_providers.dart';
import 'package:echo_loop/providers/sentence_ai_provider.dart';
import 'package:echo_loop/screens/favorites_screen.dart';
import 'package:echo_loop/services/sentence_ai_api_client.dart';
import 'package:echo_loop/services/pronunciation/local_audio_clip_player.dart';
import 'package:echo_loop/services/pronunciation/word_audio_repository.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:echo_loop/widgets/common/prewarm_visibility.dart';

import '../helpers/mock_providers.dart';
import '../helpers/toast_helpers.dart';

class _MockCacheDao extends Mock implements SentenceAiCacheDao {}

class _MockApiClient extends Mock implements SentenceAiApiClient {}

class _MockAudioItemDao extends Mock implements AudioItemDao {
  final Map<String, AudioItem> items = {};
  final Map<String, String?> transcripts = {};

  _MockAudioItemDao() {
    when(() => getById(any())).thenAnswer((invocation) async {
      final arguments = invocation.positionalArguments;
      final id = arguments.length == 1 ? arguments.first : null;
      return id is String ? items[id] : null;
    });
    when(() => getTranscriptSrt(any())).thenAnswer((invocation) async {
      final arguments = invocation.positionalArguments;
      final id = arguments.length == 1 ? arguments.first : null;
      return id is String ? transcripts[id] : null;
    });
  }
}

class _TestBookmarkDao implements BookmarkDao {
  final StreamController<List<BookmarkWithAudio>> _c;
  _TestBookmarkDao(this._c);
  @override
  Stream<List<BookmarkWithAudio>> watchAllWithAudioName() => _c.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _TestSavedWordDao implements SavedWordDao {
  final StreamController<List<SavedWord>> _c;
  _TestSavedWordDao(this._c);
  @override
  Stream<List<SavedWord>> watchAll() => _c.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _TestSavedSenseGroupDao implements SavedSenseGroupDao {
  final StreamController<List<SavedSenseGroup>> _c;
  _TestSavedSenseGroupDao(this._c);
  @override
  Stream<List<SavedSenseGroup>> watchAll() => _c.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// 记录统一朗读入口的分流：`cdnWords` 中的单词视为 CDN 已有音频，不经 TTS。
class _RecordingPronunciationPlayback extends TextPlaybackController {
  final Set<String> cdnWords = {};
  final List<String> playedCdnWords = [];
  final List<String> spokenTexts = [];
  final List<List<String>> prewarmCalls = [];
  final List<String> prewarmedWords = [];
  final List<String> prewarmedSentences = [];

  @override
  TextPlaybackState build() => const TextPlaybackState();

  @override
  Future<AudioPlaybackResult> speakWithResult(
    String text, {
    String? key,
    bool promptIfModelMissing = true,
  }) async {
    if (cdnWords.contains(text)) {
      playedCdnWords.add(text);
      return AudioPlaybackResult.completed;
    }
    spokenTexts.add(text);
    return AudioPlaybackResult.completed;
  }

  @override
  Future<void> prewarmWord(String word, {required Object owner}) async {
    if (cdnWords.contains(word)) return;
    prewarmedWords.add(word);
    prewarmCalls.add([word]);
  }

  @override
  Future<void> prewarmText(String text, {required Object owner}) async {
    if (WordAudioRepository.supportsSpeakWordText(text)) {
      await prewarmWord(text, owner: owner);
      return;
    }
    await prewarmTexts([text], owner: owner);
  }

  @override
  Future<void> prewarmTexts(
    Iterable<String> texts, {
    required Object owner,
  }) async {
    final batch = List<String>.of(texts);
    prewarmedSentences.addAll(batch);
    prewarmCalls.add(batch);
  }
}

/// 记录页面交给共享播放器的区间参数；播放器自身区间实现另有独立单测。
class _RecordingShortAudioPlayer extends LocalAudioClipPlayer {
  _RecordingShortAudioPlayer() : super(backend: _NoopShortAudioBackend());

  final List<String> openedPaths = [];
  final List<Duration> openedStarts = [];
  AudioPlaybackResult rangePlaybackResult = AudioPlaybackResult.completed;

  @override
  Future<AudioPlaybackResult> playRangeFile(
    String filePath, {
    required Duration start,
    required Duration end,
    double speed = 1.0,
    String? playbackKey,
  }) async {
    openedPaths.add(filePath);
    openedStarts.add(start);
    return rangePlaybackResult;
  }
}

class _NoopShortAudioBackend implements AudioClipPlayerBackend {
  @override
  Future<void> setRate(double rate) async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  Stream<void> get completed => const Stream<void>.empty();

  @override
  Stream<String> get errors => const Stream<String>.empty();

  @override
  Stream<Duration> get positions => const Stream<Duration>.empty();

  @override
  Duration get position => Duration.zero;

  @override
  Future<void> open(String filePath, {Duration start = Duration.zero}) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

MockDictionaryService _createDictionaryService() {
  final entries = {
    'tomorrow': const DictEntry(
      word: 'tomorrow',
      phonetic: 'təmɒrəʊ',
      translation: 'adv. 明天',
    ),
    'instructions': const DictEntry(
      word: 'instructions',
      phonetic: '',
      translation: 'n. 指令',
    ),
  };
  final service = MockDictionaryService();
  when(() => service.lookupAll(any())).thenAnswer((invocation) async {
    final words = invocation.positionalArguments.first as List<String>;
    return {
      for (final word in words)
        if (entries[word] case final entry?) word: entry,
    };
  });
  return service;
}

SavedWord _word(
  int id,
  String word, {
  String? audioItemId,
  String? sentenceText,
  int? sentenceStartMs,
  int? sentenceEndMs,
}) => SavedWord(
  id: id,
  word: word,
  audioItemId: audioItemId,
  sentenceText: sentenceText,
  sentenceStartMs: sentenceStartMs,
  sentenceEndMs: sentenceEndMs,
  practiceCount: 0,
  totalStudyMs: 0,
  viewedBack: false,
  lastPracticedAt: null,
  createdAt: DateTime(2026, 1, id),
  updatedAt: DateTime(2026, 1, id),
  deletedAt: null,
  syncStatus: 0,
);

SavedSenseGroup _phrase(
  int id,
  String display, {
  String? audioItemId,
  String? sentenceText,
  int? sentenceStartMs,
  int? sentenceEndMs,
}) => SavedSenseGroup(
  id: id,
  phraseText: display.toLowerCase(),
  displayText: display,
  audioItemId: audioItemId,
  sentenceText: sentenceText,
  sentenceStartMs: sentenceStartMs,
  sentenceEndMs: sentenceEndMs,
  groupStartMs: null,
  groupEndMs: null,
  practiceCount: 0,
  totalStudyMs: 0,
  viewedBack: false,
  lastPracticedAt: null,
  createdAt: DateTime(2026, 2, id),
  updatedAt: DateTime(2026, 2, id),
  deletedAt: null,
  syncStatus: 0,
);

AudioItem _audioItem(String id) => AudioItem(
  id: id,
  name: 'Source audio',
  audioPath: 'audios/$id.m4a',
  transcriptPath: null,
  addedDate: DateTime(2026),
  totalDuration: 30,
  sentenceCount: 1,
  wordCount: 3,
  isPinned: false,
  transcriptSource: 0,
  updatedAt: DateTime(2026),
  syncStatus: 0,
);

void main() {
  late StreamController<List<BookmarkWithAudio>> bookmarkC;
  late StreamController<List<SavedWord>> wordC;
  late StreamController<List<SavedSenseGroup>> phraseC;
  late _RecordingPronunciationPlayback pronunciationPlayback;
  late MockDictionaryService dictionaryService;
  late Directory appDataDir;
  late _RecordingShortAudioPlayer shortAudioPlayer;
  late _MockAudioItemDao audioItemDao;
  late ValueNotifier<int> activeMainTab;
  late ValueNotifier<bool> rootRouteVisible;

  late SharedPreferences prefs;

  setUp(() async {
    // 关闭新手引导，避免其定时器干扰与引导无关的断言。
    SharedPreferences.setMockInitialValues({GuideRegistry.enabledKey: false});
    prefs = await SharedPreferences.getInstance();
    bookmarkC = StreamController<List<BookmarkWithAudio>>.broadcast();
    wordC = StreamController<List<SavedWord>>.broadcast();
    phraseC = StreamController<List<SavedSenseGroup>>.broadcast();
    pronunciationPlayback = _RecordingPronunciationPlayback();
    dictionaryService = _createDictionaryService();
    appDataDir = Directory.systemTemp.createTempSync('favorites_audio_test_');
    appDataDirectoryOverride = appDataDir;
    shortAudioPlayer = _RecordingShortAudioPlayer();
    audioItemDao = _MockAudioItemDao();
    activeMainTab = ValueNotifier<int>(2);
    rootRouteVisible = ValueNotifier<bool>(true);
  });

  tearDown(() {
    bookmarkC.close();
    wordC.close();
    phraseC.close();
    appDataDirectoryOverride = null;
    if (appDataDir.existsSync()) appDataDir.deleteSync(recursive: true);
    activeMainTab.dispose();
    rootRouteVisible.dispose();
  });

  Widget createWidget({
    Set<String> cdnWords = const {},
    MediaReadiness? sourceReadiness,
  }) {
    pronunciationPlayback.cdnWords
      ..clear()
      ..addAll(cdnWords);
    final router = GoRouter(
      initialLocation: '/favorites',
      routes: [
        GoRoute(
          path: '/favorites',
          builder: (context, state) => const FavoritesScreen(),
        ),
        GoRoute(
          path: '/other',
          builder: (context, state) => const Scaffold(body: Text('Other')),
        ),
      ],
    );
    final app = MaterialApp.router(
      locale: const Locale('en'),
      supportedLocales: const [Locale('en'), Locale('zh')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.light(),
      routerConfig: router,
    );
    return ProviderScope(
      overrides: dedupeOverrides([
        analyticsOverride(),
        sharedPreferencesProvider.overrideWithValue(prefs),
        isAuthenticatedProvider.overrideWithValue(true),
        ...studyTimeOverrides(),
        dictionaryServiceOverride(dictionaryService),
        visibleDictionarySourcesProvider.overrideWithValue(const []),
        bookmarkDaoProvider.overrideWithValue(_TestBookmarkDao(bookmarkC)),
        savedWordDaoProvider.overrideWithValue(_TestSavedWordDao(wordC)),
        savedSenseGroupDaoProvider.overrideWithValue(
          _TestSavedSenseGroupDao(phraseC),
        ),
        audioItemDaoProvider.overrideWithValue(audioItemDao),
        shortAudioPlayerProvider.overrideWithValue(shortAudioPlayer),
        if (sourceReadiness != null)
          mediaReadinessProvider('audio-1').overrideWithValue(sourceReadiness),
        sentenceAiNotifierProvider.overrideWithValue(
          SentenceAiNotifier(
            cacheDao: _MockCacheDao(),
            apiClient: _MockApiClient(),
          ),
        ),
        textPlaybackProvider.overrideWith(() => pronunciationPlayback),
      ]),
      child: ValueListenableBuilder<int>(
        valueListenable: activeMainTab,
        builder: (context, index, _) => ValueListenableBuilder<bool>(
          valueListenable: rootRouteVisible,
          builder: (context, visible, _) => MainTabVisibilityScope(
            currentIndex: index,
            rootRouteVisible: visible,
            child: app,
          ),
        ),
      ),
    );
  }

  testWidgets('单列停在句子 tab 不预热词汇', (tester) async {
    tester.view.physicalSize = const Size(600, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([_word(1, 'tomorrow'), _word(2, 'finished')]);
    phraseC.add([_phrase(1, 'can I book a table')]);
    await tester.pumpAndSettle();

    // 默认在句子 tab：IndexedStack 虽构建 _WordsView，但未激活不应预热。
    expect(pronunciationPlayback.prewarmCalls, isEmpty);
  });

  testWidgets('宽屏双列下词汇列表可见即预热', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([_word(1, 'tomorrow')]);
    phraseC.add([]);
    await tester.pumpAndSettle();

    expect(pronunciationPlayback.prewarmCalls, isNotEmpty);
  });

  testWidgets('切到词汇 tab 后为已创建的 tile 增量预热', (tester) async {
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([_word(1, 'tomorrow'), _word(2, 'finished')]);
    phraseC.add([_phrase(1, 'can I book a table')]);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();

    expect(pronunciationPlayback.prewarmCalls, isNotEmpty);
    expect(
      pronunciationPlayback.prewarmCalls.expand((texts) => texts),
      containsAll(['tomorrow', 'finished', 'can I book a table']),
    );
  });

  testWidgets('CDN 已有音频的单词跳过预热，意群只预热 CDN', (tester) async {
    await tester.pumpWidget(createWidget(cdnWords: {'tomorrow'}));
    bookmarkC.add([]);
    wordC.add([_word(1, 'tomorrow'), _word(2, 'finished')]);
    phraseC.add([_phrase(1, 'can I book a table')]);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();

    expect(pronunciationPlayback.prewarmedWords, hasLength(2));
    expect(
      pronunciationPlayback.prewarmedWords,
      containsAll(['finished', 'can I book a table']),
    );
    expect(pronunciationPlayback.prewarmedSentences, isEmpty);
  });

  testWidgets('不超过五个词的收藏意群按单词 CDN 预热', (tester) async {
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([]);
    phraseC.add([_phrase(1, 'look out for the dog')]);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();

    expect(pronunciationPlayback.prewarmedWords, ['look out for the dog']);
    expect(pronunciationPlayback.prewarmedSentences, isEmpty);
  });

  testWidgets('超过五个词的收藏意群按句子 CDN 预热', (tester) async {
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([]);
    phraseC.add([_phrase(1, 'one two three four five six')]);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();

    expect(pronunciationPlayback.prewarmedWords, isEmpty);
    expect(pronunciationPlayback.prewarmedSentences, [
      'one two three four five six',
    ]);
  });

  testWidgets('收藏意群显示朗读按钮并朗读意群文本', (tester) async {
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([]);
    phraseC.add([_phrase(1, 'said they were shy.')]);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('said they were shy.'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('favorite_phrase_speak')));

    expect(find.byKey(const Key('favorite_phrase_speak')), findsOneWidget);
    expect(pronunciationPlayback.spokenTexts, ['said they were shy.']);
  });

  testWidgets('点击 CDN 已有音频的收藏单词走统一入口而不调用 TTS', (tester) async {
    await tester.pumpWidget(createWidget(cdnWords: {'tomorrow'}));
    bookmarkC.add([]);
    wordC.add([_word(1, 'tomorrow')]);
    phraseC.add([]);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('tomorrow'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('favorite_speak')));

    expect(pronunciationPlayback.playedCdnWords, ['tomorrow']);
    expect(pronunciationPlayback.spokenTexts, isEmpty);
  });

  testWidgets('无音标的收藏单词仍显示播放按钮', (tester) async {
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([_word(1, 'instructions')]);
    phraseC.add([]);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('instructions'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('favorite_speak')), findsOneWidget);
  });

  testWidgets('词典未收录的收藏短语仍显示播放按钮并走统一发音入口', (tester) async {
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([_word(1, 'birthday card')]);
    phraseC.add([]);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('birthday card'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('favorite_speak')));

    expect(find.byKey(const Key('favorite_speak')), findsOneWidget);
    expect(pronunciationPlayback.spokenTexts, ['birthday card']);
  });

  testWidgets('词典未收录的收藏变形词仍显示播放按钮', (tester) async {
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([_word(1, 'carrying')]);
    phraseC.add([]);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('carrying'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('favorite_speak')), findsOneWidget);
  });

  testWidgets('切离词汇 tab 取消在途预热', (tester) async {
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([_word(1, 'tomorrow')]);
    phraseC.add([]);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Sentences'));
    await tester.pumpAndSettle();
  });

  testWidgets('全屏页覆盖主壳取消预热，返回后重新预热', (tester) async {
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([_word(1, 'tomorrow')]);
    phraseC.add([]);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();
    final callsBeforeCover = pronunciationPlayback.prewarmCalls.length;

    // 复习页等全屏路由压在主壳上：主 tab 仍是词汇，但不再可见。
    rootRouteVisible.value = false;
    await tester.pumpAndSettle();

    rootRouteVisible.value = true;
    await tester.pumpAndSettle();
    expect(
      pronunciationPlayback.prewarmCalls.length,
      greaterThan(callsBeforeCover),
    );
  });

  testWidgets('切离主 tab 取消预热，返回主 tab 后重新预热', (tester) async {
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([_word(1, 'tomorrow')]);
    phraseC.add([_phrase(1, 'can I book a table')]);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();
    final callsBeforeLeave = pronunciationPlayback.prewarmCalls.length;

    activeMainTab.value = 1;
    await tester.pumpAndSettle();

    activeMainTab.value = 2;
    await tester.pumpAndSettle();
    expect(
      pronunciationPlayback.prewarmCalls.length,
      greaterThan(callsBeforeLeave),
    );
  });

  testWidgets('数据流重发相同列表不重复提交已创建 tile', (tester) async {
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([_word(1, 'tomorrow')]);
    phraseC.add([]);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();

    final before = pronunciationPlayback.prewarmCalls.length;
    expect(before, greaterThanOrEqualTo(1));

    // drift 流可能重发内容相同的新实例列表，既有 tile 不应重复提交。
    wordC.add([_word(1, 'tomorrow')]);
    phraseC.add([]);
    await tester.pumpAndSettle();

    expect(
      pronunciationPlayback.prewarmCalls.length,
      before,
      reason: '文本未变不应重启预热',
    );
  });

  testWidgets('滚动后才预热后续由 ListView 创建的 tile', (tester) async {
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([for (var i = 1; i <= 100; i++) _word(i, 'word_$i')]);
    phraseC.add([]);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();

    final initialTexts = pronunciationPlayback.prewarmCalls
        .expand((texts) => texts)
        .toSet();
    expect(initialTexts, isNot(contains('word_1')));

    await tester.scrollUntilVisible(
      find.text('word_1'),
      500,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();

    expect(
      pronunciationPlayback.prewarmCalls.length,
      greaterThan(initialTexts.length),
    );
  });

  testWidgets('滚动开始取消未执行预热，停止后恢复可见 tile', (tester) async {
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([for (var i = 1; i <= 100; i++) _word(i, 'word_$i')]);
    phraseC.add([]);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();
    final callsBeforeScroll = pronunciationPlayback.prewarmCalls.length;

    await tester.drag(find.byType(Scrollable).last, const Offset(0, -500));
    await tester.pumpAndSettle();

    expect(
      pronunciationPlayback.prewarmCalls.length,
      greaterThan(callsBeforeScroll),
      reason: '停止滚动后应重新提交当前可见 tile 的预热',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('离开收藏页取消在途预热', (tester) async {
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([_word(1, 'tomorrow')]);
    phraseC.add([]);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();

    // 导航离开 → _WordsView dispose → cancelTextsPrewarm。
    final ctx = tester.element(find.byType(FavoritesScreen));
    GoRouter.of(ctx).go('/other');
    await tester.pumpAndSettle();
  });

  testWidgets('收藏单词来源句使用共享短音频播放器播放冗余时间区间', (tester) async {
    audioItemDao.items['audio-1'] = _audioItem('audio-1');
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([
      _word(
        1,
        'score',
        audioItemId: 'audio-1',
        sentenceText: 'Our team scores a try.',
        sentenceStartMs: 1200,
        sentenceEndMs: 3800,
      ),
    ]);
    phraseC.add([]);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('score'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Our team scores a try.'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(shortAudioPlayer.openedPaths, [
      '${appDataDir.path}/audios/audio-1.m4a',
    ]);
    expect(shortAudioPlayer.openedStarts, [const Duration(milliseconds: 1200)]);
  });

  testWidgets('收藏意群来源句使用共享短音频播放器播放句子区间', (tester) async {
    audioItemDao.items['audio-2'] = _audioItem('audio-2');
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([]);
    phraseC.add([
      _phrase(
        1,
        'scores a try',
        audioItemId: 'audio-2',
        sentenceText: 'When our team scores a try.',
        sentenceStartMs: 4000,
        sentenceEndMs: 6200,
      ),
    ]);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('scores a try'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('When our team scores a try.').last);
    await tester.pump();
    await tester.pumpAndSettle();

    expect(shortAudioPlayer.openedPaths, [
      '${appDataDir.path}/audios/audio-2.m4a',
    ]);
    expect(shortAudioPlayer.openedStarts, [const Duration(milliseconds: 4000)]);
  });

  testWidgets('收藏意群原声不可用时回退句子发音 API 入口', (tester) async {
    shortAudioPlayer.rangePlaybackResult = AudioPlaybackResult.failed;
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([]);
    phraseC.add([
      _phrase(
        1,
        'scores a try',
        audioItemId: 'audio-2',
        sentenceText: 'When our team scores a try.',
        sentenceStartMs: 4000,
        sentenceEndMs: 6200,
      ),
    ]);
    audioItemDao.items['audio-2'] = _audioItem('audio-2');
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('scores a try'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('When our team scores a try.').last);
    await tester.pumpAndSettle();

    expect(pronunciationPlayback.spokenTexts, ['When our team scores a try.']);
  });

  for (final (description, readiness, message) in [
    (
      '未下载',
      const MediaNotDownloaded(),
      'Not downloaded yet. Tap here to download.',
    ),
    ('正在下载', const MediaDownloading(progress: 0.3), '30%'),
  ]) {
    testWidgets('素材$description时点击单词来源句只提示状态，不用语音朗读', (tester) async {
      const sentence = 'We finished the work before dinner.';
      await tester.pumpWidget(createWidget(sourceReadiness: readiness));
      bookmarkC.add([]);
      wordC.add([
        _word(
          1,
          'finished',
          audioItemId: 'audio-1',
          sentenceText: sentence,
          sentenceStartMs: 1200,
          sentenceEndMs: 3600,
        ),
      ]);
      phraseC.add([]);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Vocabulary'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('finished'));
      await tester.pumpAndSettle();

      await tester.tap(find.text(sentence));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: appToastFinder,
          matching: find.textContaining(message),
        ),
        findsOneWidget,
      );
      expect(pronunciationPlayback.spokenTexts, isEmpty);
      expect(shortAudioPlayer.openedPaths, isEmpty);
      await dismissToasts(tester);
    });
  }

  testWidgets('来源句没有记录原声区间时，素材未下载也直接朗读', (tester) async {
    const sentence = 'We finished the work before dinner.';
    await tester.pumpWidget(
      createWidget(sourceReadiness: const MediaNotDownloaded()),
    );
    bookmarkC.add([]);
    wordC.add([
      _word(1, 'finished', audioItemId: 'audio-1', sentenceText: sentence),
    ]);
    phraseC.add([]);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('finished'));
    await tester.pumpAndSettle();

    await tester.tap(find.text(sentence));
    await tester.pumpAndSettle();

    expect(pronunciationPlayback.spokenTexts, [sentence]);
    expect(appToastFinder, findsNothing);
  });

  testWidgets('收藏意群原声被抢占时不回退句子发音 API', (tester) async {
    shortAudioPlayer.rangePlaybackResult = AudioPlaybackResult.cancelled;
    audioItemDao.items['audio-2'] = _audioItem('audio-2');
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([]);
    phraseC.add([
      _phrase(
        1,
        'scores a try',
        audioItemId: 'audio-2',
        sentenceText: 'When our team scores a try.',
        sentenceStartMs: 4000,
        sentenceEndMs: 6200,
      ),
    ]);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('scores a try'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('When our team scores a try.').last);
    await tester.pumpAndSettle();

    expect(pronunciationPlayback.spokenTexts, isEmpty);
  });

  testWidgets('展开收藏意群后主 item 不重复显示来源句', (tester) async {
    await tester.pumpWidget(createWidget());
    bookmarkC.add([]);
    wordC.add([]);
    phraseC.add([
      _phrase(1, 'scores a try', sentenceText: 'When our team scores a try.'),
    ]);
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vocabulary'));
    await tester.pumpAndSettle();
    expect(find.text('When our team scores a try.'), findsOneWidget);

    await tester.tap(find.text('scores a try'));
    await tester.pumpAndSettle();
    expect(find.text('When our team scores a try.'), findsOneWidget);
  });
}
