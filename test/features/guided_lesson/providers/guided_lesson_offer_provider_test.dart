import 'dart:async';

import 'package:echo_loop/analytics/analytics_providers.dart';
import 'package:echo_loop/analytics/models/event_names.dart';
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

import '../../level_assessment/helpers.dart' show RecordingAnalytics;
import '../helpers.dart';

LessonCandidate _candidate(String id) =>
    LessonCandidate(questionId: id, level: 'C1', audioPath: '/tmp/$id.m4a');

void main() {
  late SharedPreferences preferences;
  late FakeLessonApi api;
  late RecordingAnalytics analytics;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    api = FakeLessonApi()..availableIds.addAll(['a', 'b', 'c', 'd']);
    analytics = RecordingAnalytics();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        analyticsServiceProvider.overrideWithValue(analytics),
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

  test('没有错题、题目都没有讲解时不邀请', () async {
    await prepare([]);
    expect(offer(), isA<NoGuidedLesson>());
    expect(api.requests, isEmpty);
    api.availableIds.clear();
    await prepare();
    expect(offer(), isA<NoGuidedLesson>());
    expect(api.requests, ['a', 'b', 'c'], reason: '最多尝试三道题');
    expect(unavailableReasons(), ['no_mistake', 'no_lesson']);
  });

  test('开发者重置后能再次体验', () async {
    await preferences.setBool(GuidedLessonStore.completedKey, true);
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
