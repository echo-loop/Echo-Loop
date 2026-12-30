import '../../../models/sentence_ai_result.dart';

/// 测评中答错的一道题，讲解的候选材料。
class LessonCandidate {
  const LessonCandidate({
    required this.questionId,
    required this.level,
    required this.audioPath,
  });

  final String questionId;

  /// 题目等级，仅用于日志和埋点。
  final String level;

  /// 答题时已下载到本机的音频，在测评页面关闭前有效。
  final String audioPath;
}

/// 意群及其在本句中的讲解；时间以题目音频的开头为 0。
class LessonSenseGroup {
  const LessonSenseGroup({
    required this.text,
    required this.start,
    required this.end,
    required this.meaning,
    required this.note,
    required this.example,
    required this.exampleTranslation,
  });

  final String text;
  final Duration start;
  final Duration end;
  final String meaning;
  final String note;
  final String example;
  final String exampleTranslation;

  factory LessonSenseGroup.fromJson(Object? json) {
    final object = _object(json, 'senseGroup');
    final (:start, :end) = _timeRange(object);
    final example = _object(object['example'], 'example');
    return LessonSenseGroup(
      text: _text(object, 'text'),
      start: start,
      end: end,
      meaning: _text(object, 'meaning'),
      note: _text(object, 'note'),
      example: _text(example, 'sentence'),
      exampleTranslation: _text(example, 'translation'),
    );
  }
}

/// 一句话的完整讲解。内容由后端预先生成，不需要登录，也不消耗 AI 额度。
class GuidedLesson {
  const GuidedLesson({
    required this.text,
    required this.start,
    required this.end,
    required this.translation,
    required this.senseGroups,
    required this.fineSenseGroups,
    required this.analysis,
  });

  final String text;
  final Duration start;
  final Duration end;
  final String translation;

  /// 大意群。
  final List<LessonSenseGroup> senseGroups;

  /// 小意群；讲解没有提供时与大意群相同。
  final List<LessonSenseGroup> fineSenseGroups;
  final SentenceAnalysis analysis;

  /// 引导用户先点的意群：词最多的一组通常最难听清，相同时取靠前的。
  int get suggestedGroupIndex {
    var suggested = 0;
    for (final (index, group) in senseGroups.indexed) {
      if (_wordCount(group.text) > _wordCount(senseGroups[suggested].text)) {
        suggested = index;
      }
    }
    return suggested;
  }

  static int _wordCount(String text) => text.split(' ').length;

  /// 内容缺失或无效时抛出 [FormatException]：引导不可跳过，不能展示残缺的讲解。
  factory GuidedLesson.fromJson(Object? json) {
    final object = _object(json, 'lesson');
    final sentence = _object(object['sentence'], 'sentence');
    final (:start, :end) = _timeRange(sentence);
    final senseGroups = _senseGroups(object['senseGroups']);
    final fine = object['fineSenseGroups'];
    final analysis = SentenceAnalysis.fromJson({
      for (final key in ['vocabulary', 'listening', 'grammar'])
        key: object[key],
    });
    if (analysis.grammar.every((point) => point.isEmpty)) {
      throw const FormatException('讲解缺少解析');
    }
    return GuidedLesson(
      text: _text(sentence, 'text'),
      start: start,
      end: end,
      translation: _text(object, 'translation'),
      senseGroups: senseGroups,
      // 早期生成的讲解没有小意群。
      fineSenseGroups: fine == null ? senseGroups : _senseGroups(fine),
      analysis: analysis,
    );
  }
}

List<LessonSenseGroup> _senseGroups(Object? json) {
  if (json is! List || json.isEmpty) {
    throw const FormatException('讲解缺少意群');
  }
  return List.unmodifiable(json.map(LessonSenseGroup.fromJson));
}

Map<String, dynamic> _object(Object? value, String name) =>
    value is Map<String, dynamic>
    ? value
    : throw FormatException('讲解字段 $name 必须是对象');

String _text(Map<String, dynamic> object, String key) {
  final value = object[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('讲解字段 $key 无效');
  }
  return value.trim();
}

({Duration start, Duration end}) _timeRange(Map<String, dynamic> object) {
  final start = object['startMs'];
  final end = object['endMs'];
  if (start is! int || end is! int || start < 0 || end <= start) {
    throw const FormatException('讲解的播放时间无效');
  }
  return (
    start: Duration(milliseconds: start),
    end: Duration(milliseconds: end),
  );
}
