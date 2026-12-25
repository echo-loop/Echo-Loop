import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:echo_loop/database/daos/audio_item_dao.dart';
import 'package:echo_loop/database/daos/sentence_ai_cache_dao.dart';
import 'package:echo_loop/database/daos/saved_sense_group_dao.dart';
import 'package:echo_loop/database/daos/saved_word_dao.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/features/remote_config/remote_config.dart';
import 'package:echo_loop/features/remote_config/remote_config_providers.dart';
import 'package:echo_loop/features/subscription/models/premium_feature.dart';
import 'package:echo_loop/features/subscription/models/ai_quota_rejection.dart';
import 'package:echo_loop/features/subscription/providers/subscription_availability.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/models/audio_item.dart' show TranscriptSource;
import 'package:echo_loop/models/sense_group_result.dart';
import 'package:echo_loop/models/sense_group_range_playback.dart';
import 'package:echo_loop/models/sentence.dart';
import 'package:echo_loop/models/sentence_ai_result.dart';
import 'package:echo_loop/providers/audio_sentences_provider.dart';
import 'package:echo_loop/providers/learning_settings_provider.dart';
import 'package:echo_loop/providers/sentence_ai_provider.dart';
import 'package:echo_loop/router/app_router.dart';
import 'package:echo_loop/services/sentence_ai_api_client.dart';
import 'package:echo_loop/widgets/practice/sentence_explanation_view.dart';
import 'package:echo_loop/widgets/dictionary/dictionary_panel_host.dart';
import 'package:echo_loop/widgets/animated_bookmark_icon.dart';
import 'package:flutter_riverpod/misc.dart';

import '../helpers/mock_providers.dart';

class _NoopSentenceAiApiClient extends SentenceAiApiClient {
  _NoopSentenceAiApiClient() : super.withDio(_UnusedDio());
}

class _QuotaSentenceAiNotifier extends SentenceAiNotifier {
  _QuotaSentenceAiNotifier({
    required super.cacheDao,
    required super.apiClient,
    this.reason = AiQuotaRejectionReason.exhausted,
  });

  final AiQuotaRejectionReason reason;

  @override
  Stream<SentenceTranslation> getTranslationStream(
    String text, {
    required String targetLanguage,
    String? previous,
    String? next,
    String? accessToken,
    CancelToken? cancelToken,
  }) async* {
    throw AiFeatureQuotaExceededException(
      feature: PremiumFeature.aiTranslation,
      reason: reason,
    );
  }

  @override
  Stream<SentenceAnalysis> getAnalysisStream(
    String text, {
    required String targetLanguage,
    String? accessToken,
    CancelToken? cancelToken,
  }) async* {
    throw AiFeatureQuotaExceededException(
      feature: PremiumFeature.aiAnalysis,
      reason: reason,
    );
  }

  @override
  Stream<SenseGroupResult> getSenseGroupsStream(
    String text, {
    String? accessToken,
    CancelToken? cancelToken,
  }) async* {
    throw AiFeatureQuotaExceededException(
      feature: PremiumFeature.aiSenseGroup,
      reason: reason,
    );
  }
}

class _RecordingSentenceAiNotifier extends SentenceAiNotifier {
  _RecordingSentenceAiNotifier({
    required super.cacheDao,
    required super.apiClient,
    this.returnCachedResults = false,
  });

  final bool returnCachedResults;
  final translationRequests = <({String? previous, String? next})>[];
  var analysisRequests = 0;
  var senseGroupRequests = 0;

  @override
  SentenceTranslation? getCachedTranslation(
    String text, {
    String? previous,
    String? next,
    String? targetLanguage,
  }) => returnCachedResults
      ? const SentenceTranslation(translation: 'cached fixture translation')
      : null;

  @override
  SentenceAnalysis? getCachedAnalysis(String text, {String? targetLanguage}) =>
      returnCachedResults
      ? const SentenceAnalysis(
          grammar: [
            GrammarPoint(point: 'fixture grammar', note: 'fixture note'),
          ],
        )
      : null;

  @override
  Stream<SentenceTranslation> getTranslationStream(
    String text, {
    required String targetLanguage,
    String? previous,
    String? next,
    String? accessToken,
    CancelToken? cancelToken,
  }) async* {
    translationRequests.add((previous: previous, next: next));
    yield const SentenceTranslation(translation: 'cached-chain translation');
  }

  @override
  Stream<SentenceAnalysis> getAnalysisStream(
    String text, {
    required String targetLanguage,
    String? accessToken,
    CancelToken? cancelToken,
  }) async* {
    analysisRequests++;
    yield const SentenceAnalysis(
      grammar: [GrammarPoint(point: 'g', note: 'n')],
    );
  }

  @override
  Stream<SenseGroupResult> getSenseGroupsStream(
    String text, {
    String? accessToken,
    CancelToken? cancelToken,
  }) async* {
    senseGroupRequests++;
    yield const SenseGroupResult(
      medium: ['Hello world'],
      fine: ['Hello', 'world'],
    );
  }
}

class _TwoGroupSentenceAiNotifier extends _RecordingSentenceAiNotifier {
  _TwoGroupSentenceAiNotifier({
    required super.cacheDao,
    required super.apiClient,
  });

  @override
  Stream<SenseGroupResult> getSenseGroupsStream(
    String text, {
    String? accessToken,
    CancelToken? cancelToken,
  }) async* {
    yield const SenseGroupResult(
      medium: ['Hello', 'world'],
      fine: ['Hello', 'world'],
    );
  }
}

class _UnusedDio extends MockDio {}

class _MockCacheDao extends Mock implements SentenceAiCacheDao {}

class _MockSavedSenseGroupDao extends Mock implements SavedSenseGroupDao {}

class _MockSavedWordDao extends Mock implements SavedWordDao {}

class _MockAudioItemDao extends Mock implements AudioItemDao {}

class _NoopSenseGroupRangePlayback implements SenseGroupRangePlayback {
  @override
  Future<void> cancel() async {}

  @override
  Future<void> play(
    String audioItemId,
    Duration start,
    Duration end, {
    double? speed,
  }) async {}
}

/// 记录取消次数；[play] 返回的 Future 由测试决定何时完成，用于模拟意群试听进行中。
/// 模拟音频未加载到播放器（如文件未下载）时的意群试听失败。
class _UnavailableSenseGroupRangePlayback implements SenseGroupRangePlayback {
  @override
  Future<void> cancel() async {}

  @override
  Future<void> play(
    String audioItemId,
    Duration start,
    Duration end, {
    double? speed,
  }) {
    throw StateError('audio_not_loaded:$audioItemId');
  }
}

class _RecordingSenseGroupRangePlayback implements SenseGroupRangePlayback {
  int cancelCount = 0;
  int playCount = 0;
  final List<double?> speeds = [];
  final Completer<void> _playCompleter = Completer<void>();

  @override
  Future<void> cancel() async {
    cancelCount++;
  }

  @override
  Future<void> play(
    String audioItemId,
    Duration start,
    Duration end, {
    double? speed,
  }) {
    playCount++;
    speeds.add(speed);
    return _playCompleter.future;
  }
}

class MockDio extends Mock implements Dio {}

class _SentenceExplanationScrollHost extends StatefulWidget {
  const _SentenceExplanationScrollHost({super.key, required this.aiNotifier});

  final SentenceAiNotifier aiNotifier;

  @override
  State<_SentenceExplanationScrollHost> createState() =>
      _SentenceExplanationScrollHostState();
}

class _SentenceExplanationScrollHostState
    extends State<_SentenceExplanationScrollHost> {
  var _isActive = true;
  var _sentenceIndex = 0;

  void setActive(bool value) => setState(() => _isActive = value);

  void selectNextSentence() => setState(() => _sentenceIndex = 1);

  @override
  Widget build(BuildContext context) {
    return SentenceExplanationView(
      text: List<String>.filled(
        80,
        'A long sentence for scroll lifecycle.',
      ).join(' '),
      sentenceIndex: _sentenceIndex,
      aiNotifier: widget.aiNotifier,
      enableGuide: false,
      isActiveSentence: _isActive,
    );
  }
}

Session testSession() {
  return Session(
    accessToken: 'test-access-token',
    tokenType: 'bearer',
    user: const User(
      id: 'test-user',
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      createdAt: '2026-07-13T00:00:00.000Z',
    ),
  );
}

/// 材料行与字幕都不存在的 DAO。
_MockAudioItemDao _emptyAudioItemDao() {
  final dao = _MockAudioItemDao();
  when(() => dao.getById(any())).thenAnswer((_) async => null);
  when(() => dao.getTranscriptSrt(any())).thenAnswer((_) async => null);
  return dao;
}

void main() {
  Future<void> pumpAuthTestApp(
    WidgetTester tester, {
    required SentenceAiCacheDao cacheDao,
    required SavedSenseGroupDao savedSenseGroupDao,
    SentenceAiNotifier? aiNotifier,
    bool signedIn = false,
    bool autoShowAiExplanation = true,
    bool autoShowAiAnalysis = false,
    bool autoShowAiTranslation = true,
    bool autoShowAiSenseGroups = false,
    bool? sentenceAutoShowAiExplanation,
    bool? sentenceAutoShowAiAnalysis,
    bool? sentenceAutoShowAiTranslation,
    bool? sentenceAutoShowAiSenseGroups,
    bool useProviderAiNotifier = false,
    bool wrapDictionaryPanelHost = false,
    Widget? content,
    SenseGroupRangePlayback? senseGroupRangePlayback,
    String? audioItemId,
    int? sentenceIndex,
    List<Override> extraOverrides = const [],
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(
      LearningSettingsKeys.autoShowAiExplanation,
      autoShowAiExplanation,
    );
    await prefs.setBool(
      LearningSettingsKeys.autoShowAiAnalysis,
      autoShowAiAnalysis,
    );
    await prefs.setBool(
      LearningSettingsKeys.autoShowAiTranslation,
      autoShowAiTranslation,
    );
    await prefs.setBool(
      LearningSettingsKeys.autoShowAiSenseGroups,
      autoShowAiSenseGroups,
    );
    final savedWordDao = _MockSavedWordDao();
    when(savedWordDao.watchAll).thenAnswer((_) => const Stream.empty());
    when(savedWordDao.watchSavedWordTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));
    when(() => savedWordDao.getByWord(any())).thenAnswer((_) async => null);
    when(() => savedWordDao.removeWord(any())).thenAnswer((_) async {});
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) {
            final defaultContent = SentenceExplanationView(
              text: 'Hello world.',
              enableGuide: false,
              audioItemId: audioItemId,
              sentenceIndex: sentenceIndex,
              senseGroupRangePlayback: senseGroupRangePlayback,
              autoShowAiExplanation: sentenceAutoShowAiExplanation,
              autoShowAiAnalysis: sentenceAutoShowAiAnalysis,
              autoShowAiTranslation: sentenceAutoShowAiTranslation,
              autoShowAiSenseGroups: sentenceAutoShowAiSenseGroups,
              aiNotifier: useProviderAiNotifier
                  ? null
                  : aiNotifier ??
                        SentenceAiNotifier(
                          cacheDao: cacheDao,
                          apiClient: _NoopSentenceAiApiClient(),
                        ),
            );
            return Scaffold(
              body: wrapDictionaryPanelHost
                  ? DictionaryPanelHost(child: content ?? defaultContent)
                  : content ?? defaultContent,
            );
          },
        ),
        GoRoute(
          path: AppRoutes.login,
          builder: (context, state) => const Scaffold(body: Text('Login page')),
        ),
        GoRoute(
          path: AppRoutes.paywall,
          builder: (context, state) =>
              const Scaffold(body: Text('Paywall page')),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: dedupeOverrides([
          analyticsOverride(),
          usageOverride(),
          ...learningSettingsOverrides(
            prefs: prefs,
            autoShowAiExplanation: autoShowAiExplanation,
            autoShowAiAnalysis: autoShowAiAnalysis,
            autoShowAiTranslation: autoShowAiTranslation,
            autoShowAiSenseGroups: autoShowAiSenseGroups,
          ),
          supabaseSessionProvider.overrideWithValue(
            AsyncData<Session?>(signedIn ? testSession() : null),
          ),
          savedSenseGroupDaoProvider.overrideWithValue(savedSenseGroupDao),
          savedWordDaoProvider.overrideWithValue(savedWordDao),
          subscriptionAvailabilityProvider.overrideWithValue(true),
          subscriptionEntitlementOverride(pro: false),
          ...extraOverrides,
        ]),
        child: MaterialApp.router(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('默认布局讲解工具栏与正文位于同一滚动区', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
    );

    final scrollView = find.descendant(
      of: find.byType(SentenceExplanationView),
      matching: find.byType(SingleChildScrollView),
    );
    expect(scrollView, findsOneWidget);
    expect(
      find.ancestor(of: find.text('Analysis'), matching: scrollView),
      findsOneWidget,
    );
  });

  testWidgets('重新进入句子讲解时同步滚动区回到工具栏顶部', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    final hostKey = GlobalKey<_SentenceExplanationScrollHostState>();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      content: _SentenceExplanationScrollHost(
        key: hostKey,
        aiNotifier: SentenceAiNotifier(
          cacheDao: cacheDao,
          apiClient: _NoopSentenceAiApiClient(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final scrollable = find.descendant(
      of: find.byType(SentenceExplanationView),
      matching: find.byType(Scrollable),
    );
    await tester.drag(scrollable, const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(
      tester.state<ScrollableState>(scrollable).position.pixels,
      greaterThan(0),
    );

    hostKey.currentState!.setActive(false);
    await tester.pump();
    hostKey.currentState!.setActive(true);
    await tester.pump();
    await tester.pump();

    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.pixels, 0);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('analysis'))).dy,
      greaterThanOrEqualTo(tester.getTopLeft(scrollable).dy),
    );

    await tester.drag(scrollable, const Offset(0, -160));
    await tester.pumpAndSettle();
    hostKey.currentState!.selectNextSentence();
    await tester.pump();
    await tester.pump();
    expect(tester.state<ScrollableState>(scrollable).position.pixels, 0);
  });

  testWidgets('未显式注入 notifier 时 AI 工具栏仍使用 Provider 发起请求', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    final aiNotifier = _RecordingSentenceAiNotifier(
      cacheDao: cacheDao,
      apiClient: _NoopSentenceAiApiClient(),
    );
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      signedIn: true,
      useProviderAiNotifier: true,
      autoShowAiAnalysis: false,
      extraOverrides: [
        sentenceAiNotifierProvider.overrideWithValue(aiNotifier),
      ],
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(aiNotifier.translationRequests, hasLength(1));
  });

  testWidgets('未登录请求新意群时展示可关闭的登录弹窗', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
    );

    await tester.tap(find.text('Chunks'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Sign in to use AI features'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Sign in to use AI features'), findsNothing);

    await tester.tap(find.text('Chunks'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Sign In'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Login page'), findsOneWidget);
  });

  testWidgets('未登录请求新翻译时展示登录弹窗', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
    );

    await tester.tap(find.text('Translation'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Sign in to use AI features'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
  });

  for (final button in ['Translation', 'Analysis']) {
    testWidgets('$button 超出额度后可打开订阅页', (tester) async {
      final cacheDao = _MockCacheDao();
      final savedSenseGroupDao = _MockSavedSenseGroupDao();
      when(() => cacheDao.getByHash(any(), any()))
          .thenAnswer((_) async => null);
      when(savedSenseGroupDao.watchSavedPhraseTexts)
          .thenAnswer((_) => Stream<Set<String>>.value(const {}));

      final aiNotifier = _QuotaSentenceAiNotifier(
        cacheDao: cacheDao,
        apiClient: _NoopSentenceAiApiClient(),
      );
      await pumpAuthTestApp(
        tester,
        cacheDao: cacheDao,
        savedSenseGroupDao: savedSenseGroupDao,
        aiNotifier: aiNotifier,
        signedIn: true,
      );

      final buttonKey = button == 'Translation' ? 'translation' : 'analysis';
      await tester.tap(find.byKey(ValueKey(buttonKey)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      const quotaTitle = 'Not enough AI credits';
      expect(find.text(quotaTitle), findsOneWidget);
      final dialogTitle = tester.widget<Text>(find.text(quotaTitle));
      final dialogTheme = Theme.of(tester.element(find.byType(AlertDialog)));
      expect(dialogTitle.style, dialogTheme.textTheme.titleLarge);
      expect(find.text('Got it'), findsOneWidget);
      expect(find.text('Upgrade Now'), findsOneWidget);
      expect(find.text('Paywall page'), findsNothing);

      await tester.tap(find.text('Upgrade Now'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Paywall page'), findsOneWidget);
    });
  }

  testWidgets('后端 limit=0 时句子 AI 弹窗显示免费版不支持文案', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      aiNotifier: _QuotaSentenceAiNotifier(
        cacheDao: cacheDao,
        apiClient: _NoopSentenceAiApiClient(),
        reason: AiQuotaRejectionReason.unsupportedForFreePlan,
      ),
    );

    await tester.tap(find.byKey(const ValueKey('translation')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.text("The free plan doesn't support AI translation"),
      findsOneWidget,
    );
    expect(
      find.text('Upgrade to unlock this feature and more AI features.'),
      findsOneWidget,
    );
  });

  testWidgets('手动点击超额弹窗关闭后，按钮可再次点击并再次弹窗', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      aiNotifier: _QuotaSentenceAiNotifier(
        cacheDao: cacheDao,
        apiClient: _NoopSentenceAiApiClient(),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('translation')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text("Not enough AI credits"), findsOneWidget);

    await tester.tap(find.text('Got it'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text("Not enough AI credits"), findsNothing);

    await tester.tap(find.byKey(const ValueKey('translation')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text("Not enough AI credits"), findsOneWidget);
  });

  testWidgets('手动点击意群超额时也强制弹窗并允许再次弹窗', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      aiNotifier: _QuotaSentenceAiNotifier(
        cacheDao: cacheDao,
        apiClient: _NoopSentenceAiApiClient(),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('senseGroup')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text("Not enough AI credits"), findsOneWidget);

    await tester.tap(find.text('Got it'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text("Not enough AI credits"), findsNothing);

    await tester.tap(find.byKey(const ValueKey('senseGroup')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text("Not enough AI credits"), findsOneWidget);
  });

  testWidgets('点击意群 AI 后立即关闭操作栏并打开词典面板', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    final audioItemDao = _emptyAudioItemDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      signedIn: true,
      audioItemId: 'audio-1',
      autoShowAiExplanation: false,
      aiNotifier: _RecordingSentenceAiNotifier(
        cacheDao: cacheDao,
        apiClient: _NoopSentenceAiApiClient(),
      ),
      wrapDictionaryPanelHost: true,
      senseGroupRangePlayback: _NoopSenseGroupRangePlayback(),
      extraOverrides: [
        dictionaryServiceOverride(),
        audioItemDaoProvider.overrideWithValue(audioItemDao),
      ],
    );

    await tester.tap(find.byKey(const ValueKey('senseGroup')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hello world'));
    await tester.pump();
    expect(
      find.byKey(const Key('selection_toolbar_button_Analysis')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const Key('selection_toolbar_button_Analysis')),
    );
    await tester.pump();

    expect(
      find.byKey(const Key('selection_toolbar_button_Analysis')),
      findsNothing,
    );
    expect(find.byKey(const Key('dict_panel_surface')), findsOneWidget);
  });

  testWidgets('意群生成后不打断正在播放的整句', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    final rangePlayback = _RecordingSenseGroupRangePlayback();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      signedIn: true,
      autoShowAiExplanation: false,
      aiNotifier: _RecordingSentenceAiNotifier(
        cacheDao: cacheDao,
        apiClient: _NoopSentenceAiApiClient(),
      ),
      senseGroupRangePlayback: rangePlayback,
    );

    await tester.tap(find.byKey(const ValueKey('senseGroup')));
    await tester.pumpAndSettle();

    expect(rangePlayback.cancelCount, 0);
  });

  testWidgets('意群试听中切换意群模式时才停止意群试听', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    final audioItemDao = _MockAudioItemDao();
    final rangePlayback = _RecordingSenseGroupRangePlayback();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(() => audioItemDao.getById('audio-1')).thenAnswer((_) async => null);
    when(() => audioItemDao.getTranscriptSrt('audio-1'))
        .thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      signedIn: true,
      autoShowAiExplanation: false,
      aiNotifier: _RecordingSentenceAiNotifier(
        cacheDao: cacheDao,
        apiClient: _NoopSentenceAiApiClient(),
      ),
      senseGroupRangePlayback: rangePlayback,
      audioItemId: 'audio-1',
      extraOverrides: [audioItemDaoProvider.overrideWithValue(audioItemDao)],
    );

    await tester.tap(find.byKey(const ValueKey('senseGroup')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hello world'));
    await tester.pumpAndSettle();
    expect(rangePlayback.playCount, 1);
    expect(rangePlayback.cancelCount, 0);

    await tester.tap(find.byKey(const ValueKey('senseGroup')));
    await tester.pumpAndSettle();

    expect(rangePlayback.cancelCount, 1);
  });

  testWidgets('意群试听中销毁讲解视图会停止意群试听', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    final audioItemDao = _MockAudioItemDao();
    final rangePlayback = _RecordingSenseGroupRangePlayback();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(() => audioItemDao.getById('audio-1')).thenAnswer((_) async => null);
    when(() => audioItemDao.getTranscriptSrt('audio-1'))
        .thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      signedIn: true,
      autoShowAiExplanation: false,
      aiNotifier: _RecordingSentenceAiNotifier(
        cacheDao: cacheDao,
        apiClient: _NoopSentenceAiApiClient(),
      ),
      senseGroupRangePlayback: rangePlayback,
      audioItemId: 'audio-1',
      extraOverrides: [audioItemDaoProvider.overrideWithValue(audioItemDao)],
    );

    await tester.tap(find.byKey(const ValueKey('senseGroup')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hello world'));
    await tester.pumpAndSettle();
    expect(rangePlayback.playCount, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));

    expect(rangePlayback.cancelCount, 1);
  });

  testWidgets('收藏意群后操作栏保持显示并随收藏真值切换为取消收藏', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    final audioItemDao = _MockAudioItemDao();
    final database = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    addTearDown(database.close);
    final savedTexts = StreamController<Set<String>>.broadcast();
    addTearDown(savedTexts.close);
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => savedTexts.stream);
    when(() => savedSenseGroupDao.getByPhraseText(any())).thenAnswer(
      (_) async => SavedSenseGroup(
        id: 1,
        phraseText: 'hello world',
        displayText: 'Hello world',
        practiceCount: 0,
        totalStudyMs: 0,
        viewedBack: false,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
        syncStatus: 0,
      ),
    );
    when(
      () => savedSenseGroupDao.saveSenseGroup(
        phraseText: any(named: 'phraseText'),
        displayText: any(named: 'displayText'),
        audioItemId: any(named: 'audioItemId'),
        sentenceText: any(named: 'sentenceText'),
        sentenceStartMs: any(named: 'sentenceStartMs'),
        sentenceEndMs: any(named: 'sentenceEndMs'),
        groupStartMs: any(named: 'groupStartMs'),
        groupEndMs: any(named: 'groupEndMs'),
      ),
    ).thenAnswer((_) async => savedTexts.add({'hello world'}));
    when(() => savedSenseGroupDao.removeSenseGroup('hello world'))
        .thenAnswer((_) async => savedTexts.add(const {}));
    when(() => audioItemDao.getById('audio-1')).thenAnswer((_) async => null);
    when(() => audioItemDao.getTranscriptSrt('audio-1'))
        .thenAnswer((_) async => null);

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      signedIn: true,
      autoShowAiExplanation: false,
      aiNotifier: _RecordingSentenceAiNotifier(
        cacheDao: cacheDao,
        apiClient: _NoopSentenceAiApiClient(),
      ),
      wrapDictionaryPanelHost: true,
      senseGroupRangePlayback: _NoopSenseGroupRangePlayback(),
      audioItemId: 'audio-1',
      extraOverrides: [
        appDatabaseProvider.overrideWithValue(database),
        audioItemDaoProvider.overrideWithValue(audioItemDao),
        dictionaryServiceOverride(),
        remoteFeatureEnabledProvider(RemoteFeature.aiChatAssistant)
            .overrideWithValue(false),
      ],
    );
    savedTexts.add(const {});

    await tester.tap(find.byKey(const ValueKey('senseGroup')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hello world'));
    await tester.pump();

    final analysisButtonFinder = find.byKey(
      const Key('selection_toolbar_button_Analysis'),
    );
    await tester.tap(find.byKey(const Key('selection_toolbar_button_Save')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('selection_toolbar_button_Unsave')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('selection_toolbar_surface')),
      findsOneWidget,
    );

    await tester.tap(analysisButtonFinder);
    await tester.pump();

    final bookmark = tester.widget<AnimatedBookmarkIcon>(
      find.byKey(const Key('dict_panel_bookmark')),
    );
    expect(bookmark.isSaved, isTrue);

    expect(bookmark.onPressed, isNotNull);
    bookmark.onPressed!.call();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AnimatedBookmarkIcon>(
            find.byKey(const Key('dict_panel_bookmark')),
          )
          .isSaved,
      isFalse,
    );
  });

  testWidgets('意群音频不可用时提示用户且不向外抛出异常', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    final audioItemDao = _emptyAudioItemDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      signedIn: true,
      audioItemId: 'audio-1',
      autoShowAiExplanation: false,
      aiNotifier: _TwoGroupSentenceAiNotifier(
        cacheDao: cacheDao,
        apiClient: _NoopSentenceAiApiClient(),
      ),
      senseGroupRangePlayback: _UnavailableSenseGroupRangePlayback(),
      extraOverrides: [
        audioItemDaoProvider.overrideWithValue(audioItemDao),
        remoteFeatureEnabledProvider(RemoteFeature.aiChatAssistant)
            .overrideWithValue(false),
      ],
    );

    await tester.tap(find.byKey(const ValueKey('senseGroup')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hello'));
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(SentenceExplanationView)),
    )!;
    expect(tester.takeException(), isNull);
    expect(find.text(l10n.sentenceAudioUnavailable), findsOneWidget);
    // 提示会自动消失；等待其计时器结束，避免测试结束时残留计时器。
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  group('意群播放依赖词级时间戳', () {
    late _RecordingSenseGroupRangePlayback playback;
    late _MockSavedSenseGroupDao savedSenseGroupDao;
    late AppLocalizations l10n;

    /// toast 需要若干帧才插入浮层；不能 pumpAndSettle，试听进行中时它不会结束。
    Future<void> pumpToastFrames(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    /// 展示来源为 [source] 的字幕中的句子，并点击第一个意群。
    Future<void> tapFirstGroup(
      WidgetTester tester, {
      required TranscriptSource source,
      String? wordTimestampsJson,
    }) async {
      playback = _RecordingSenseGroupRangePlayback();
      savedSenseGroupDao = _MockSavedSenseGroupDao();
      final cacheDao = _MockCacheDao();
      final database = AppDatabase(
        NativeDatabase.memory(setup: configureAppDatabaseConnection),
      );
      addTearDown(database.close);
      await tester.runAsync(
        () => database
            .into(database.audioItems)
            .insert(
              AudioItemsCompanion.insert(
                id: 'audio-1',
                name: 'Audio',
                addedDate: DateTime(2026),
                updatedAt: DateTime(2026),
                transcriptSource: Value(source.index),
                wordTimestampsJson: Value(wordTimestampsJson),
              ),
            ),
      );
      final row = (await tester.runAsync(
        () => database.audioItemDao.getById('audio-1'),
      ))!;
      final audioItemDao = _MockAudioItemDao();
      when(() => audioItemDao.getById('audio-1')).thenAnswer((_) async => row);
      when(() => audioItemDao.getTranscriptSrt('audio-1'))
          .thenAnswer((_) async => null);
      when(() => cacheDao.getByHash(any(), any()))
          .thenAnswer((_) async => null);
      when(savedSenseGroupDao.watchSavedPhraseTexts)
          .thenAnswer((_) => Stream<Set<String>>.value(const {}));

      await pumpAuthTestApp(
        tester,
        cacheDao: cacheDao,
        savedSenseGroupDao: savedSenseGroupDao,
        signedIn: true,
        audioItemId: 'audio-1',
        autoShowAiExplanation: false,
        aiNotifier: _TwoGroupSentenceAiNotifier(
          cacheDao: cacheDao,
          apiClient: _NoopSentenceAiApiClient(),
        ),
        senseGroupRangePlayback: playback,
        extraOverrides: [
          audioItemDaoProvider.overrideWithValue(audioItemDao),
          remoteFeatureEnabledProvider(RemoteFeature.aiChatAssistant)
              .overrideWithValue(false),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('senseGroup')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hello'));
      await pumpToastFrames(tester);
      l10n = AppLocalizations.of(
        tester.element(find.byType(SentenceExplanationView)),
      )!;
    }

    Future<void> dismissToast(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('导入字幕没有词级时间戳：不播放，提示一次且快捷菜单仍可用', (tester) async {
      await tapFirstGroup(tester, source: TranscriptSource.local);

      expect(playback.playCount, 0);
      expect(find.text(l10n.senseGroupWordTimestampsMissing), findsOneWidget);
      expect(
        find.byKey(const Key('selection_toolbar_button_Save')),
        findsOneWidget,
      );

      await tester.tap(find.text('Hello'));
      await pumpToastFrames(tester);
      expect(playback.playCount, 0);
      expect(find.text(l10n.senseGroupWordTimestampsMissing), findsOneWidget);
      await dismissToast(tester);
    });

    testWidgets('导入字幕自带词级时间戳：正常播放，不提示', (tester) async {
      await tapFirstGroup(
        tester,
        source: TranscriptSource.local,
        wordTimestampsJson:
            '[{"word":"Hello","startTime":0.0,"endTime":0.4},'
            '{"word":"world","startTime":0.4,"endTime":1.0}]',
      );

      expect(playback.playCount, 1);
      expect(find.text(l10n.senseGroupWordTimestampsMissing), findsNothing);
    });

    testWidgets('AI 转录暂无词级时间戳：沿用均分兜底播放，不提示', (tester) async {
      await tapFirstGroup(tester, source: TranscriptSource.ai);

      expect(playback.playCount, 1);
      expect(find.text(l10n.senseGroupWordTimestampsMissing), findsNothing);
    });
  });

  testWidgets('意群操作栏显示时可一次点击直接切换到其它意群', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    final audioItemDao = _emptyAudioItemDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {'world'}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      signedIn: true,
      audioItemId: 'audio-1',
      autoShowAiExplanation: false,
      aiNotifier: _TwoGroupSentenceAiNotifier(
        cacheDao: cacheDao,
        apiClient: _NoopSentenceAiApiClient(),
      ),
      senseGroupRangePlayback: _NoopSenseGroupRangePlayback(),
      extraOverrides: [
        audioItemDaoProvider.overrideWithValue(audioItemDao),
        remoteFeatureEnabledProvider(RemoteFeature.aiChatAssistant)
            .overrideWithValue(false),
      ],
    );

    await tester.tap(find.byKey(const ValueKey('senseGroup')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hello'));
    await tester.pump();
    expect(
      find.byKey(const Key('selection_toolbar_button_Save')),
      findsOneWidget,
    );

    await tester.tap(find.text('world'));
    await tester.pump();

    expect(
      find.byKey(const Key('selection_toolbar_button_Unsave')),
      findsOneWidget,
    );
  });

  testWidgets('点击讲解区外的按钮打开弹窗时，意群操作栏自动关闭', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      signedIn: true,
      autoShowAiExplanation: false,
      content: Column(
        children: [
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (_) => const Text('Sheet content'),
              ),
              child: const Text('Open sheet'),
            ),
          ),
          Expanded(
            child: SentenceExplanationView(
              text: 'Hello world.',
              enableGuide: false,
              audioItemId: 'audio-1',
              senseGroupRangePlayback: _NoopSenseGroupRangePlayback(),
              aiNotifier: _TwoGroupSentenceAiNotifier(
                cacheDao: cacheDao,
                apiClient: _NoopSentenceAiApiClient(),
              ),
            ),
          ),
        ],
      ),
      extraOverrides: [
        audioItemDaoProvider.overrideWithValue(_emptyAudioItemDao()),
        remoteFeatureEnabledProvider(RemoteFeature.aiChatAssistant)
            .overrideWithValue(false),
      ],
    );

    final surface = find.byKey(const ValueKey('selection_toolbar_surface'));
    await tester.tap(find.byKey(const ValueKey('senseGroup')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hello'));
    await tester.pumpAndSettle();
    expect(surface, findsOneWidget);

    await tester.tap(find.text('Open sheet'));
    await tester.pumpAndSettle();

    expect(find.text('Sheet content'), findsOneWidget);
    expect(surface, findsNothing);
  });

  testWidgets('未登录收藏意群时，操作栏关闭并显示登录提示', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      audioItemId: 'audio-1',
      autoShowAiExplanation: false,
      aiNotifier: _TwoGroupSentenceAiNotifier(
        cacheDao: cacheDao,
        apiClient: _NoopSentenceAiApiClient(),
      ),
      senseGroupRangePlayback: _NoopSenseGroupRangePlayback(),
      extraOverrides: [
        audioItemDaoProvider.overrideWithValue(_emptyAudioItemDao()),
        remoteFeatureEnabledProvider(RemoteFeature.aiChatAssistant)
            .overrideWithValue(false),
      ],
    );

    await tester.tap(find.byKey(const ValueKey('senseGroup')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hello'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('selection_toolbar_button_Save')));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      find.byKey(const ValueKey('selection_toolbar_surface')),
      findsNothing,
    );
  });

  testWidgets('点击意群时操作栏不闪烁，播完后高亮保持到操作栏关闭', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    final audioItemDao = _emptyAudioItemDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      signedIn: true,
      audioItemId: 'audio-1',
      autoShowAiExplanation: false,
      aiNotifier: _TwoGroupSentenceAiNotifier(
        cacheDao: cacheDao,
        apiClient: _NoopSentenceAiApiClient(),
      ),
      senseGroupRangePlayback: _NoopSenseGroupRangePlayback(),
      extraOverrides: [
        audioItemDaoProvider.overrideWithValue(audioItemDao),
        remoteFeatureEnabledProvider(RemoteFeature.aiChatAssistant)
            .overrideWithValue(false),
      ],
    );

    final surface = find.byKey(const ValueKey('selection_toolbar_surface'));
    final primary = Theme.of(
      tester.element(find.byType(SentenceExplanationView)),
    ).colorScheme.primary;
    Color borderColorOf(String text) {
      final badge = tester.widget<Container>(
        find.ancestor(of: find.text(text), matching: find.byType(Container))
            .first,
      );
      final border = (badge.decoration! as BoxDecoration).border! as Border;
      return border.top.color;
    }

    await tester.tap(find.byKey(const ValueKey('senseGroup')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hello'));
    await tester.pumpAndSettle();
    expect(surface, findsOneWidget);
    expect(borderColorOf('Hello'), primary);

    // 按住期间操作栏仍在，松手后的首帧直接指向新意群。
    for (final text in ['Hello', 'world']) {
      final gesture = await tester.startGesture(
        tester.getCenter(find.text(text)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(surface, findsOneWidget);
      await gesture.up();
      await tester.pump();
      expect(surface, findsOneWidget);
      await tester.pumpAndSettle();
      expect(borderColorOf(text), primary);
    }
    expect(borderColorOf('Hello'), isNot(primary));

    // 拖动关闭操作栏，选中高亮同时取消。
    final drag = await tester.startGesture(
      tester.getCenter(find.text('world')),
    );
    await drag.moveBy(const Offset(60, 0));
    await tester.pump();
    expect(surface, findsNothing);
    expect(borderColorOf('world'), isNot(primary));
    await drag.up();
    await tester.pumpAndSettle();
  });

  testWidgets('快捷菜单设置的意群速度立即重播并对其它意群生效', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    final audioItemDao = _MockAudioItemDao();
    final rangePlayback = _RecordingSenseGroupRangePlayback();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(() => audioItemDao.getById('audio-1')).thenAnswer((_) async => null);
    when(() => audioItemDao.getTranscriptSrt('audio-1'))
        .thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      signedIn: true,
      autoShowAiExplanation: false,
      aiNotifier: _TwoGroupSentenceAiNotifier(
        cacheDao: cacheDao,
        apiClient: _NoopSentenceAiApiClient(),
      ),
      senseGroupRangePlayback: rangePlayback,
      audioItemId: 'audio-1',
      extraOverrides: [
        audioItemDaoProvider.overrideWithValue(audioItemDao),
        remoteFeatureEnabledProvider(RemoteFeature.aiChatAssistant)
            .overrideWithValue(true),
      ],
    );
    Finder button(String label) =>
        find.byKey(Key('selection_toolbar_button_$label'));

    await tester.tap(find.byKey(const ValueKey('senseGroup')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hello'));
    await tester.pumpAndSettle();

    // 速度位于复制与收藏之间。
    final centers = [
      for (final label in ['Copy', '1.0x', 'Save', 'Analysis', 'Ask AI'])
        tester.getCenter(button(label).hitTestable()).dx,
    ];
    expect(centers, orderedEquals([...centers]..sort()));

    await tester.tap(button('1.0x'));
    await tester.pumpAndSettle();
    for (final label in ['0.5x', '0.6x', '0.8x', '1.0x', '1.2x']) {
      expect(button(label).hitTestable(), findsOneWidget);
    }
    await tester.tap(button('0.6x'));
    await tester.pumpAndSettle();

    expect(button('0.6x'), findsOneWidget);
    expect(button('Copy'), findsOneWidget);
    await tester.tap(find.text('world'));
    await tester.pumpAndSettle();
    expect(rangePlayback.speeds, [1.0, 0.6, 0.6]);
  });

  testWidgets('自动加载翻译和解析同时超额时只展示一个弹窗', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));

    final aiNotifier = _QuotaSentenceAiNotifier(
      cacheDao: cacheDao,
      apiClient: _NoopSentenceAiApiClient(),
    );
    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      signedIn: true,
      aiNotifier: aiNotifier,
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text("Not enough AI credits"), findsOneWidget);
    expect(find.text('Got it'), findsOneWidget);
    expect(find.text('Upgrade Now'), findsOneWidget);
  });

  testWidgets('默认自动显示翻译，但不自动解析或请求意群', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));
    final aiNotifier = _RecordingSentenceAiNotifier(
      cacheDao: cacheDao,
      apiClient: _NoopSentenceAiApiClient(),
    );

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      signedIn: true,
      aiNotifier: aiNotifier,
    );
    await tester.pumpAndSettle();

    expect(aiNotifier.translationRequests, hasLength(1));
    expect(aiNotifier.analysisRequests, 0);
    expect(aiNotifier.senseGroupRequests, 0);
  });

  testWidgets('关闭 AI 讲解总开关时不自动请求任何 AI 内容', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));
    final aiNotifier = _RecordingSentenceAiNotifier(
      cacheDao: cacheDao,
      apiClient: _NoopSentenceAiApiClient(),
    );

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      signedIn: true,
      autoShowAiExplanation: false,
      aiNotifier: aiNotifier,
    );
    await tester.pumpAndSettle();

    expect(aiNotifier.translationRequests, isEmpty);
    expect(aiNotifier.analysisRequests, 0);
    expect(aiNotifier.senseGroupRequests, 0);
  });

  testWidgets('显式 AI 自动展示设置优先于全局学习设置', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));
    final aiNotifier = _RecordingSentenceAiNotifier(
      cacheDao: cacheDao,
      apiClient: _NoopSentenceAiApiClient(),
      returnCachedResults: true,
    );

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      signedIn: true,
      sentenceAutoShowAiExplanation: false,
      sentenceAutoShowAiAnalysis: true,
      sentenceAutoShowAiTranslation: true,
      sentenceAutoShowAiSenseGroups: true,
      aiNotifier: aiNotifier,
    );
    await tester.pumpAndSettle();

    expect(aiNotifier.translationRequests, isEmpty);
    expect(aiNotifier.analysisRequests, 0);
    expect(aiNotifier.senseGroupRequests, 0);
    expect(find.text('cached fixture translation'), findsNothing);
    expect(find.text('fixture grammar'), findsNothing);
  });

  testWidgets('只开启意群子开关时自动请求意群，不请求解析和翻译', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));
    final aiNotifier = _RecordingSentenceAiNotifier(
      cacheDao: cacheDao,
      apiClient: _NoopSentenceAiApiClient(),
    );

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      signedIn: true,
      autoShowAiAnalysis: false,
      autoShowAiTranslation: false,
      autoShowAiSenseGroups: true,
      aiNotifier: aiNotifier,
    );
    await tester.pumpAndSettle();

    expect(aiNotifier.translationRequests, isEmpty);
    expect(aiNotifier.analysisRequests, 0);
    expect(aiNotifier.senseGroupRequests, 1);
  });

  testWidgets('关闭自动显示后仍可手动点击翻译', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));
    final aiNotifier = _RecordingSentenceAiNotifier(
      cacheDao: cacheDao,
      apiClient: _NoopSentenceAiApiClient(),
    );

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      signedIn: true,
      autoShowAiExplanation: false,
      aiNotifier: aiNotifier,
    );

    await tester.tap(find.byKey(const ValueKey('translation')));
    await tester.pumpAndSettle();

    expect(aiNotifier.translationRequests, hasLength(1));
    expect(find.text('cached-chain translation'), findsOneWidget);
  });

  testWidgets('自动翻译等待前后句上下文就绪后再请求', (tester) async {
    final cacheDao = _MockCacheDao();
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    final audioItemDao = _MockAudioItemDao();
    final aiNotifier = _RecordingSentenceAiNotifier(
      cacheDao: cacheDao,
      apiClient: _NoopSentenceAiApiClient(),
    );
    final sentencesCompleter = Completer<List<Sentence>>();

    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));
    when(() => audioItemDao.getById('audio-1')).thenAnswer((_) async => null);

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      aiNotifier: aiNotifier,
      signedIn: true,
      audioItemId: 'audio-1',
      sentenceIndex: 1,
      extraOverrides: [
        audioItemDaoProvider.overrideWithValue(audioItemDao),
        audioSentencesProvider('audio-1')
            .overrideWith((_) => sentencesCompleter.future),
      ],
    );

    await tester.pump(const Duration(milliseconds: 50));
    expect(aiNotifier.translationRequests, isEmpty);

    sentencesCompleter.complete([
      Sentence(
        index: 0,
        text: 'Previous sentence.',
        startTime: Duration.zero,
        endTime: const Duration(seconds: 1),
      ),
      Sentence(
        index: 1,
        text: 'Hello world.',
        startTime: const Duration(seconds: 1),
        endTime: const Duration(seconds: 2),
      ),
      Sentence(
        index: 2,
        text: 'Next sentence.',
        startTime: const Duration(seconds: 2),
        endTime: const Duration(seconds: 3),
      ),
    ]);
    await tester.pumpAndSettle();

    expect(aiNotifier.translationRequests, hasLength(1));
    expect(
      aiNotifier.translationRequests.single.previous,
      'Previous sentence.',
    );
    expect(aiNotifier.translationRequests.single.next, 'Next sentence.');
    expect(find.text('cached-chain translation'), findsOneWidget);
  });

  /// 搭建句子编号可由测试切换为"待定 → 就绪"的讲解视图，返回切换句柄。
  Future<ValueNotifier<({bool isPending, int? index})>> pumpPendingIndexApp(
    WidgetTester tester, {
    required _RecordingSentenceAiNotifier aiNotifier,
    required SentenceAiCacheDao cacheDao,
    bool autoShowAiExplanation = true,
    bool autoShowAiAnalysis = false,
  }) async {
    final savedSenseGroupDao = _MockSavedSenseGroupDao();
    final audioItemDao = _MockAudioItemDao();
    final sentenceContext = ValueNotifier<({bool isPending, int? index})>((
      isPending: true,
      index: null,
    ));
    addTearDown(sentenceContext.dispose);

    when(savedSenseGroupDao.watchSavedPhraseTexts)
        .thenAnswer((_) => Stream<Set<String>>.value(const {}));
    when(() => audioItemDao.getById('audio-1')).thenAnswer((_) async => null);

    await pumpAuthTestApp(
      tester,
      cacheDao: cacheDao,
      savedSenseGroupDao: savedSenseGroupDao,
      aiNotifier: aiNotifier,
      signedIn: true,
      autoShowAiExplanation: autoShowAiExplanation,
      autoShowAiAnalysis: autoShowAiAnalysis,
      content: ValueListenableBuilder(
        valueListenable: sentenceContext,
        builder: (context, value, _) => SentenceExplanationView(
          text: 'Hello world.',
          enableGuide: false,
          audioItemId: 'audio-1',
          sentenceIndex: value.index,
          isSentenceIndexPending: value.isPending,
          aiNotifier: aiNotifier,
        ),
      ),
      extraOverrides: [
        audioItemDaoProvider.overrideWithValue(audioItemDao),
        audioSentencesProvider('audio-1').overrideWith(
          (_) async => [
            Sentence(
              index: 0,
              text: 'Previous sentence.',
              startTime: Duration.zero,
              endTime: const Duration(seconds: 1),
            ),
            Sentence(
              index: 1,
              text: 'Hello world.',
              startTime: const Duration(seconds: 1),
              endTime: const Duration(seconds: 2),
            ),
            Sentence(
              index: 2,
              text: 'Next sentence.',
              startTime: const Duration(seconds: 2),
              endTime: const Duration(seconds: 3),
            ),
          ],
        ),
      ],
    );
    await tester.pumpAndSettle();
    return sentenceContext;
  }

  testWidgets('句子编号解析中时不自动翻译，编号就绪后只带上下文请求一次', (tester) async {
    final cacheDao = _MockCacheDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    final aiNotifier = _RecordingSentenceAiNotifier(
      cacheDao: cacheDao,
      apiClient: _NoopSentenceAiApiClient(),
    );
    final sentenceContext = await pumpPendingIndexApp(
      tester,
      aiNotifier: aiNotifier,
      cacheDao: cacheDao,
      autoShowAiAnalysis: true,
    );

    // 编号未定时不能按无上下文翻译，但解析不依赖上下文，照常请求。
    expect(aiNotifier.translationRequests, isEmpty);
    expect(aiNotifier.analysisRequests, 1);

    sentenceContext.value = (isPending: false, index: 1);
    await tester.pumpAndSettle();

    expect(aiNotifier.translationRequests, [
      (previous: 'Previous sentence.', next: 'Next sentence.'),
    ]);
    expect(aiNotifier.analysisRequests, 1);
  });

  testWidgets('句子编号解析中手动点翻译，等编号就绪后带上下文请求', (tester) async {
    final cacheDao = _MockCacheDao();
    when(() => cacheDao.getByHash(any(), any())).thenAnswer((_) async => null);
    final aiNotifier = _RecordingSentenceAiNotifier(
      cacheDao: cacheDao,
      apiClient: _NoopSentenceAiApiClient(),
    );
    final sentenceContext = await pumpPendingIndexApp(
      tester,
      aiNotifier: aiNotifier,
      cacheDao: cacheDao,
      autoShowAiExplanation: false,
    );

    await tester.tap(find.byKey(const ValueKey('translation')));
    await tester.pump();
    expect(aiNotifier.translationRequests, isEmpty);

    sentenceContext.value = (isPending: false, index: 1);
    await tester.pumpAndSettle();

    expect(aiNotifier.translationRequests, [
      (previous: 'Previous sentence.', next: 'Next sentence.'),
    ]);
    expect(find.text('cached-chain translation'), findsOneWidget);
  });
}
