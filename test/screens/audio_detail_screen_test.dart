import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:echo_loop/features/community_collections/data/community_collection_repository.dart';
import 'package:echo_loop/features/community_collections/models/key_vocabulary.dart';
import 'package:echo_loop/features/community_collections/widgets/community_difficulty_badge.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/models/media_tag.dart';
import 'package:echo_loop/screens/audio_detail_screen.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart';
import 'package:echo_loop/models/dictionary/dictionary_lookup_result.dart';
import 'package:echo_loop/providers/dictionary/dictionary_registry.dart';
import 'package:echo_loop/providers/dictionary/lookup_controller.dart';
import 'package:echo_loop/providers/dictionary/visible_sources_provider.dart';
import 'package:echo_loop/services/dictionary/dictionary_source.dart';
import 'package:echo_loop/widgets/dictionary/dictionary_panel.dart';
import 'package:echo_loop/widgets/dictionary/dictionary_panel_host.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/mock_providers.dart';

/// 不访问网络、查无结果的 AI 词典源；释义渲染由词典面板自己的测试覆盖。
class _FakeAiSource implements DictionarySource {
  @override
  String get id => 'ai';
  @override
  IconData get icon => Icons.abc;
  @override
  bool get canBeDisabled => false;
  @override
  bool get requiresNetwork => false;

  @override
  Future<DictionaryLookupResult?> lookup(
    DictionaryLookupRequest request, {
    CancelToken? cancelToken,
  }) async => null;
}

class _MockRepository extends Mock implements CommunityCollectionRepository {}

void main() {
  final baseItem = AudioItem(
    id: 'audio-1',
    name: 'A Puma at Large',
    addedDate: DateTime(2026, 1, 1),
    totalDuration: 129,
    sentenceCount: 10,
    wordCount: 198,
  );

  Future<void> pumpDetail(WidgetTester tester, AudioItem item) {
    return tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AudioDetailScreen(audioItem: item),
      ),
    );
  }

  testWidgets('显示音频名称与元信息', (tester) async {
    await pumpDetail(tester, baseItem);
    await tester.pumpAndSettle();

    expect(find.text('A Puma at Large'), findsOneWidget);
    expect(find.textContaining('10 sentences'), findsOneWidget);
  });

  testWidgets('完整展示长描述，不做截断', (tester) async {
    final longDescription = List.filled(
      20,
      'Zoologists confirmed the puma from tracks and fur.',
    ).join(' ');
    await pumpDetail(tester, baseItem.copyWith(description: longDescription));
    await tester.pumpAndSettle();

    final text = tester.widget<Text>(
      find.byKey(const Key('audio_detail_description')),
    );
    expect(text.data, longDescription);
    expect(text.maxLines, isNull);
  });

  testWidgets('描述为空白时显示暂无简介占位', (tester) async {
    await pumpDetail(tester, baseItem.copyWith(description: '   '));
    await tester.pumpAndSettle();

    expect(find.text('No description yet'), findsOneWidget);
  });

  testWidgets('有难度时显示难度徽章', (tester) async {
    await pumpDetail(tester, baseItem.copyWith(difficulty: 'B1'));
    await tester.pumpAndSettle();

    expect(find.byType(CommunityDifficultyBadge), findsOneWidget);
  });

  testWidgets('没有难度时不显示难度徽章', (tester) async {
    await pumpDetail(tester, baseItem);
    await tester.pumpAndSettle();

    expect(find.byType(CommunityDifficultyBadge), findsNothing);
  });

  testWidgets('有标签时按界面语言显示', (tester) async {
    await pumpDetail(
      tester,
      baseItem.copyWith(
        communityTags: const [
          MediaTag(id: 'film', names: {'en': 'Film & TV', 'zh-CN': '影视综艺'}),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Film & TV'), findsOneWidget);
  });

  group('关键词汇', () {
    const cached = KeyVocabulary(text: 'cached word', definitions: {});
    const fresh = KeyVocabulary(
      text: 'method acting',
      definitions: {'en': 'an acting approach'},
    );
    late _MockRepository repository;

    late SharedPreferences prefs;
    final aiSource = _FakeAiSource();

    setUp(() async {
      repository = _MockRepository();
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
    });

    void stub({
      List<KeyVocabulary>? cache,
      required Future<List<KeyVocabulary>> Function() refresh,
    }) {
      when(() => repository.getCachedKeyVocabulary('audio-1'))
          .thenAnswer((_) async => cache);
      when(
        () => repository.refreshKeyVocabulary(
          'audio-1',
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) => refresh());
    }

    Future<void> pumpCommunityDetail(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            communityCollectionRepositoryProvider.overrideWithValue(repository),
            analyticsOverride(),
            dictionaryServiceOverride(),
            sharedPreferencesProvider.overrideWithValue(prefs),
            dictionarySourcesProvider.overrideWithValue([aiSource]),
            dictionarySourcesByIdProvider.overrideWithValue({'ai': aiSource}),
            resolvedDefaultSourceIdProvider.overrideWithValue('ai'),
            dictionaryLookupContextProvider.overrideWithValue(
              const DictionaryLookupContext(
                accessToken: 'token',
                targetLanguage: 'en',
              ),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AudioDetailScreen(
              audioItem: baseItem.copyWith(remoteAudioId: 'remote-1'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('显示服务端返回的词汇与释义', (tester) async {
      stub(cache: const [cached], refresh: () async => const [fresh]);
      await pumpCommunityDetail(tester);

      expect(find.text('Key vocabulary  1'), findsOneWidget);
      expect(find.text('method acting'), findsOneWidget);
      expect(find.text('an acting approach'), findsOneWidget);
      expect(find.text('cached word'), findsNothing);
    });

    testWidgets('更新失败时继续显示缓存', (tester) async {
      stub(
        cache: const [cached],
        refresh: () async => throw Exception('offline'),
      );
      await pumpCommunityDetail(tester);

      expect(find.text('cached word'), findsOneWidget);
      expect(find.text('Failed to load, tap to retry'), findsNothing);
    });

    testWidgets('没有缓存且加载失败时可重试', (tester) async {
      var attempts = 0;
      stub(
        refresh: () async =>
            ++attempts == 1 ? throw Exception('offline') : const [fresh],
      );
      await pumpCommunityDetail(tester);
      await tester.tap(find.text('Failed to load, tap to retry'));
      await tester.pumpAndSettle();

      expect(find.text('method acting'), findsOneWidget);
    });

    testWidgets('点击词汇打开 AI 查词，可直接切换并用返回关闭', (tester) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      stub(refresh: () async => const [fresh, cached]);
      await pumpCommunityDetail(tester);
      // 面板内可能有持续播放的加载动画，不能用 pumpAndSettle。
      Future<void> pumpPanel() async {
        for (var frame = 0; frame < 10; frame++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      DictionaryPanelQuery query() =>
          tester.widget<DictionaryPanel>(find.byType(DictionaryPanel)).query;

      await tester.tap(find.text('method acting'));
      await pumpPanel();
      expect(query().word, 'method acting');
      expect(query().preferredSourceId, 'ai');
      expect(query().audioItemId, 'audio-1');

      await tester.tap(find.widgetWithText(ListTile, 'cached word'));
      await pumpPanel();
      expect(query().word, 'cached word');

      await tester.binding.handlePopRoute();
      await pumpPanel();
      expect(find.byType(DictionaryPanel), findsNothing);
      expect(find.byType(AudioDetailScreen), findsOneWidget);
    });

    testWidgets('首次加载期间和没有关键词汇时都不显示分区', (tester) async {
      final response = Completer<List<KeyVocabulary>>();
      stub(refresh: () => response.future);
      await pumpCommunityDetail(tester);
      expect(find.textContaining('Key vocabulary'), findsNothing);

      response.complete(const []);
      await tester.pumpAndSettle();
      expect(find.textContaining('Key vocabulary'), findsNothing);
    });
  });
}
