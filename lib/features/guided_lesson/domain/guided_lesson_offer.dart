import 'guided_lesson.dart';

/// 一次可以开始的引导：讲解内容及其音频。
class GuidedLessonSession {
  const GuidedLessonSession({
    required this.candidate,
    required this.lesson,
    this.isPreview = false,
  });

  final LessonCandidate candidate;
  final GuidedLesson lesson;

  /// 从开发者选项打开：不上报埋点，也不记为已体验。
  final bool isPreview;
}

/// 测评结束后是否邀请用户精听一句错题。
sealed class GuidedLessonOffer {
  const GuidedLessonOffer();

  /// 等待用户完成引导，期间不能离开测评结果页。
  bool get isPending => this is! NoGuidedLesson;
}

/// 不需要引导：不是新用户、已体验过、没有错题或讲解不可用。
class NoGuidedLesson extends GuidedLessonOffer {
  const NoGuidedLesson();
}

/// 正在获取讲解。
class PreparingGuidedLesson extends GuidedLessonOffer {
  const PreparingGuidedLesson();
}

/// 可以开始。
class GuidedLessonReady extends GuidedLessonOffer {
  const GuidedLessonReady(this.session);

  final GuidedLessonSession session;
}
