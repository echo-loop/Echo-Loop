import 'package:echo_loop/features/remote_config/study_tab_banner.dart';
import 'package:echo_loop/features/remote_config/remote_config.dart';
import 'package:echo_loop/features/subscription/providers/subscription_availability.dart';
import 'package:echo_loop/features/user_region/user_region_providers.dart';
import 'package:echo_loop/features/remote_config/remote_config_providers.dart';
import 'package:echo_loop/features/daily_goal_check_in/providers/daily_check_in_share_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:echo_loop/database/daos/stage_completion_dao.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/providers/audio_library_provider.dart';
import 'package:echo_loop/providers/learning_progress_provider.dart';
import 'package:echo_loop/providers/learning_session/bookmark_review_provider.dart';
import 'package:echo_loop/providers/learning_session/favorite_review_due_count_provider.dart';
import 'package:echo_loop/providers/learning_session/favorite_vocabulary_review_provider.dart';
import 'package:echo_loop/providers/study_stats_provider.dart';
import 'package:echo_loop/providers/study_task_provider.dart';
import 'package:echo_loop/router/app_router.dart';
import 'package:echo_loop/screens/study_screen.dart';
import 'package:echo_loop/providers/time_provider.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mock_providers.dart';

Widget createStudyScreenTestWidget({
  required SharedPreferences prefs,
  List<AudioItem> audioItems = const [],
  AudioLibraryState? audioLibraryState,
  required LearningProgressState progressState,
  DateTime? fixedNow,
  List<RecentCompletion>? recentCompletions,
  AudioItem? recommendedMaterial,
  AsyncValue<AudioItem?>? recommendationState,
  StudyStats stats = const StudyStats(),
  RemoteConfig remoteConfig = RemoteConfig.defaults,
  Future<int> Function()? sentenceDueLoader,
  Future<int> Function()? vocabularyDueLoader,
  BookmarkReview? bookmarkReview,
  FavoriteVocabularyReview? vocabularyReview,
  bool canSubscribe = true,
}) {
  final router = GoRouter(
    initialLocation: '/study',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            Scaffold(body: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/collections',
                builder: (context, state) =>
                    const Scaffold(body: Text('Library')),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/study',
                builder: (context, state) => const StudyScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/favorites',
                builder: (context, state) =>
                    const Scaffold(body: Text('Favorites')),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                builder: (context, state) =>
                    const Scaffold(body: Text('Settings')),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/audio/:audioId/plan',
        builder: (context, state) =>
            const Scaffold(body: Text('Learning Plan')),
      ),
      GoRoute(
        path: AppRoutes.bookmarkReview,
        builder: (context, state) =>
            const Scaffold(body: Text('Sentence Review Page')),
      ),
      GoRoute(
        path: AppRoutes.favoriteVocabularyReview,
        builder: (context, state) =>
            const Scaffold(body: Text('Vocabulary Review Page')),
      ),
      GoRoute(
        path: AppRoutes.paywall,
        builder: (context, state) => const Scaffold(body: Text('Paywall Page')),
      ),
    ],
  );

  return ProviderScope(
    overrides: dedupeOverrides([
      dailyShareUserIdProvider.overrideWithValue(null),
      initialRemoteConfigProvider.overrideWithValue(remoteConfig),
      subscriptionAvailabilityProvider.overrideWithValue(canSubscribe),
      usageOverride(),
      analyticsOverride(),
      isChinaUserProvider.overrideWithValue(false),
      ...learningSettingsOverrides(prefs: prefs),
      audioLibraryProvider.overrideWith(
        () => TestAudioLibrary(
          audioLibraryState ?? AudioLibraryState(audioItems: audioItems),
        ),
      ),
      learningProgressProvider.overrideWith(
        () => TestLearningProgressNotifier(progressState),
      ),
      studyStatsProvider.overrideWith(() => _TestStudyStatsNotifier(stats)),
      studyTimeServiceProvider.overrideWithValue(TestStudyTimeService()),
      if (fixedNow != null) nowProvider.overrideWithValue(() => fixedNow),
      if (recentCompletions != null)
        recentCompletionsProvider.overrideWith(
          (ref) => Future.value(recentCompletions),
        ),
      favoriteSentenceDueCountProvider.overrideWith(
        (ref) => sentenceDueLoader?.call() ?? Future.value(0),
      ),
      favoriteVocabularyDueCountProvider.overrideWith(
        (ref) => vocabularyDueLoader?.call() ?? Future.value(0),
      ),
      if (bookmarkReview != null)
        bookmarkReviewProvider.overrideWith(() => bookmarkReview),
      if (vocabularyReview != null)
        favoriteVocabularyReviewProvider.overrideWith(() => vocabularyReview),
      studyRecommendationProvider.overrideWithValue(
        recommendationState ?? AsyncData<AudioItem?>(recommendedMaterial),
      ),
    ]),
    child: MaterialApp.router(
      locale: const Locale('en'),
      supportedLocales: const [Locale('en'), Locale('zh')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
    ),
  );
}

class _TestStudyStatsNotifier extends StudyStatsNotifier {
  final StudyStats _stats;

  _TestStudyStatsNotifier(this._stats);

  @override
  Future<StudyStats> build() async => _stats;
}

const testStudyTabBanner = StudyTabBanner(
  'join-community-v1',
  false,
  StudyTabBannerTranslation('加入社区', '/zh-CN/social', null),
  StudyTabBannerTranslation('加入社群', '/zh-CN/social', null),
  StudyTabBannerTranslation('Join Community', '/en/social', null),
);
const testStudyTabBannerConfig = RemoteConfig(
  version: 1,
  ttlSeconds: 86400,
  context: RemoteConfigContext(),
  features: RemoteConfigFeatures.defaults,
  studyTabBanners: [testStudyTabBanner],
);
