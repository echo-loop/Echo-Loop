import 'dart:async';

import 'package:echo_loop/features/guided_lesson/data/guided_lesson_api.dart';
import 'package:echo_loop/features/guided_lesson/domain/guided_lesson.dart';

/// 接口返回的讲解示例，与后端契约一致。
Map<String, dynamic> lessonJson() => {
  'questionId': 'C1-0',
  'sentence': {
    'text': "If it had been earlier, I'd never have had the nerve to try.",
    'startMs': 1000,
    'endMs': 6000,
  },
  'translation': '如果更早一些，我绝不会有胆量去尝试。',
  'senseGroups': [
    {
      'text': 'If it had been earlier,',
      'startMs': 1000,
      'endMs': 2500,
      'meaning': '如果发生得更早',
      'note': '`had been` 表示与过去事实相反的假设。',
      'example': {
        'sentence': 'If it had been cheaper, I would have bought it.',
        'translation': '如果便宜些，我就买了。',
      },
    },
    {
      'text': "I'd never have had the nerve to try.",
      'startMs': 2600,
      'endMs': 6000,
      'meaning': '我绝不会有胆量去尝试',
      'note': 'have the nerve 表示有胆量。',
      'example': {
        'sentence': "I didn't have the nerve to ask.",
        'translation': '我没敢开口问。',
      },
    },
  ],
  'fineSenseGroups': [
    for (final (text, startMs, endMs, meaning) in [
      ('If it had been earlier,', 1000, 2500, '如果发生得更早'),
      ("I'd never have had", 2600, 4200, '我绝不会有'),
      ('the nerve to try.', 4200, 6000, '尝试的胆量'),
    ])
      {
        'text': text,
        'startMs': startMs,
        'endMs': endMs,
        'meaning': meaning,
        'note': '小意群的用法',
        'example': {'sentence': 'Example.', 'translation': '例句翻译'},
      },
  ],
  'vocabulary': [
    {'term': 'have the nerve', 'note': '有胆量做某事。'},
  ],
  'listening': [
    {'phrase': "I'd never have had", 'note': '连读较快，容易听漏。'},
  ],
  'grammar': [
    {'point': '过去虚拟条件句', 'note': '表示与过去事实相反的假设。'},
  ],
};

class FakeLessonApi implements GuidedLessonRemoteDataSource {
  /// 有讲解的题目；默认都没有，与尚未支持讲解的后端一致。
  final availableIds = <String>{};
  final requests = <String>[];
  Object? error;

  /// 设置后，请求会等到它完成才返回。
  Completer<void>? gate;

  @override
  Future<GuidedLesson?> fetch({
    required String questionId,
    required String locale,
  }) async {
    requests.add(questionId);
    await gate?.future;
    if (error case final error?) throw error;
    return availableIds.contains(questionId)
        ? GuidedLesson.fromJson(lessonJson())
        : null;
  }
}
