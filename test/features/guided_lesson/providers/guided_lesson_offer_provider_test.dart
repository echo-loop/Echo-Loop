import 'dart:async';

import 'package:echo_loop/analytics/analytics_providers.dart';
import 'package:echo_loop/analytics/models/event_names.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/guided_lesson/data/guided_lesson_store.dart';
import 'package:echo_loop/features/guided_lesson/domain/guided_lesson.dart';
import 'package:echo_loop/features/guided_lesson/domain/guided_lesson_offer.dart';
import 'package:echo_loop/features/guided_lesson/providers/guided_lesson_offer_provider.dart';
import 'package:echo_loop/features/guided_lesson/providers/guided_lesson_providers.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/mock_providers.dart';
import '../../level_assessment/helpers.dart' show RecordingAnalytics;
import '../helpers.dart';

class _StudyTime extends TestStudyTimeService {
  int seconds = 0;

  @override
  Future<int> getTotalStudyTime() async => seconds;
}

LessonCandidate _candidate(String id) =>
    LessonCandidate(questionId: id, level: 'C1', audioPath: '/tmp/$id.m4a');

void main() {
  late SharedPreferences preferences;
  late FakeLessonApi api;
  late RecordingAnalytics analytics;
  late _StudyTime studyTime;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    api = FakeLessonApi()..availableIds.addAll(['a', 'b', 'c', 'd']);
    analytics = RecordingAnalytics();
    studyTime = _StudyTime();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        analyticsServiceProvider.overrideWithValue(analytics),
        studyTimeServiceProvider.overrideWithValue(studyTime),
        guidedLessonApiProvider.overrideWithValue(api),
      ],
    );
    addTearDown(container.dispose);
    container.listen(guidedLessonOfferProvider, (_, _) {});
  });

  GuidedLessonOffer offer() => container.read(guidedLessonOfferProvider);
  Future<void> prepare([List<String> ids = const ['a', 'b', 'c', 'd']]) =>
      container.read(guidedLessonOfferProvider.notifier).prepare([
        for (final id in ids) _candidate(id),
      ], locale: 'zh');
  List<Object?> unavailableReasons() => [
    for (final (name, params) in analytics.events)
      if (name == Events.guidedLessonUnavailable) params[EventParams.reason],
  ];

  test('使用排在最前且有讲解的错题，准备期间就不能离开', () async {
    api.availableIds.remove('a');
    final prepared = prepare();
    expect(offer(), isA<PreparingGuidedLesson>());
    await prepared;
    final ready = offer() as GuidedLessonReady;
    expect(ready.session.candidate.questionId, 'b');
    expect(api.requests, ['a', 'b']);
    final (name, params) = analytics.events.single;
    expect(name, Events.guidedLessonOffered);
    expect(params, {
      EventParams.questionId: 'b',
      EventParams.questionLevel: 'C1',
    });
  });

  test('已体验过的用户不再邀请，也不请求讲解', () async {
    await preferences.setBool(GuidedLessonStore.completedKey, true);
    await prepare();
    expect(offer(), isA<NoGuidedLesson>());
    expect(api.requests, isEmpty);
    expect(analytics.events, isEmpty);
  });

  test('没有错题、已不是新用户、题目都没有讲解时不邀请', () async {
    await prepare([]);
    expect(offer(), isA<NoGuidedLesson>());
    studyTime.seconds = newLearnerStudyLimit.inSeconds;
    await prepare();
    expect(offer(), isA<NoGuidedLesson>());
    expect(api.requests, isEmpty);
    studyTime.seconds = newLearnerStudyLimit.inSeconds - 1;
    api.availableIds.clear();
    await prepare();
    expect(offer(), isA<NoGuidedLesson>());
    expect(api.requests, ['a', 'b', 'c'], reason: '最多尝试三道题');
    expect(unavailableReasons(), [
      'no_mistake',
      'not_new_learner',
      'no_lesson',
    ]);
  });

  test('开发者重置后，老用户也能再次体验', () async {
    studyTime.seconds = 100000;
    await container.read(guidedLessonStoreProvider).reset();
    await prepare();
    expect(offer(), isA<GuidedLessonReady>());
  });

  test('请求失败时恢复正常结果页', () async {
    api.error = Exception('offline');
    await prepare();
    expect(offer(), isA<NoGuidedLesson>());
    expect(unavailableReasons(), ['failed']);
  });

  test('等待过久时放弃，迟到的讲解不会再弹出来', () {
    fakeAsync((async) {
      final gate = api.gate = Completer<void>();
      unawaited(prepare());
      async.elapse(lessonPrepareTimeout);
      expect(offer(), isA<NoGuidedLesson>());
      expect(unavailableReasons(), ['timeout']);
      gate.complete();
      async.flushMicrotasks();
      expect(offer(), isA<NoGuidedLesson>());
    });
  });
}
