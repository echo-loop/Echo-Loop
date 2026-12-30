import 'package:echo_loop/analytics/models/event_names.dart';
import 'package:echo_loop/analytics/posthog_event_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('允许上报两种 AI 提醒曝光', () {
    expect(
      PostHogEventPolicy.shouldCapture(Events.aiPaceReminderShown),
      isTrue,
    );
    expect(
      PostHogEventPolicy.shouldCapture(Events.aiPauseReminderShown),
      isTrue,
    );
  });

  test('允许上报英语水平测评和精听引导', () {
    for (final event in [
      Events.levelAssessmentStarted,
      Events.levelAssessmentFinished,
      Events.guidedLessonOffered,
      Events.guidedLessonUnavailable,
      Events.guidedLessonStarted,
      Events.guidedLessonStepCompleted,
      Events.guidedLessonCompleted,
    ]) {
      expect(PostHogEventPolicy.shouldCapture(event), isTrue, reason: event);
    }
  });

  test('允许上报取消续费问卷的展示、提交与跳过', () {
    for (final event in [
      Events.cancellationSurveyShown,
      Events.cancellationSurveySubmitted,
      Events.cancellationSurveyDismissed,
    ]) {
      expect(PostHogEventPolicy.shouldCapture(event), isTrue, reason: event);
    }
  });

  group('PostHogEventPolicy', () {
    test('只允许核心漏斗和新增关键结果事件', () {
      expect(PostHogEventPolicy.shouldCapture(Events.learningStart), isTrue);
      expect(PostHogEventPolicy.shouldCapture(Events.collectionCreate), isTrue);
      expect(
        PostHogEventPolicy.shouldCapture(Events.communityCollectionEnroll),
        isTrue,
      );
      expect(PostHogEventPolicy.shouldCapture(Events.audioUpload), isFalse);
      expect(PostHogEventPolicy.shouldCapture(Events.screenView), isFalse);
      expect(
        PostHogEventPolicy.shouldCapture(Events.subscriptionPageViewed),
        isTrue,
      );
      expect(
        PostHogEventPolicy.shouldCapture(Events.blindListenComplete),
        isTrue,
      );
      expect(
        PostHogEventPolicy.shouldCapture(Events.intensiveListenComplete),
        isTrue,
      );
      expect(
        PostHogEventPolicy.shouldCapture(Events.listenRepeatComplete),
        isTrue,
      );
      expect(PostHogEventPolicy.shouldCapture(Events.retellComplete), isTrue);
      expect(
        PostHogEventPolicy.shouldCapture(Events.difficultPracticeComplete),
        isTrue,
      );
      expect(PostHogEventPolicy.shouldCapture(Events.chatTurnResult), isTrue);
      expect(
        PostHogEventPolicy.shouldCapture(Events.dailyGoalCheckedIn),
        isTrue,
      );
      expect(
        PostHogEventPolicy.shouldCapture(Events.ratingPromptRequested),
        isTrue,
      );
      expect(
        PostHogEventPolicy.shouldCapture(Events.themeModeChanged),
        isFalse,
      );
      expect(PostHogEventPolicy.shouldCapture(Events.bookmarkToggle), isFalse);
    });
  });
}
