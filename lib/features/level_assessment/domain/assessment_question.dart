/// 题目等级。结果分为六档，但 Pre-A1 没有对应的题目。
enum QuestionLevel {
  a1('A1'),
  a2('A2'),
  b1('B1'),
  b2('B2'),
  c1('C1');

  const QuestionLevel(this.apiValue);

  final String apiValue;
}

/// 一道听力选择题。选项固定三个，“没听懂”由界面添加。
class AssessmentQuestion {
  const AssessmentQuestion({
    required this.id,
    required this.level,
    required this.audioUrl,
    required this.audioUrlChina,
    required this.duration,
    required this.text,
    required this.options,
    required this.correctOption,
  });

  static const optionCount = 3;

  final String id;
  final QuestionLevel level;
  final Uri audioUrl;
  final Uri? audioUrlChina;

  /// 音频时长，用于显示播放进度。
  final Duration duration;
  final String text;
  final List<String> options;
  final int correctOption;

  /// 内容无效时抛出 [FormatException]。
  factory AssessmentQuestion.fromJson(Object? json, QuestionLevel level) {
    if (json is! Map) throw const FormatException('题目必须是对象');
    final id = json['id'];
    final audioUrl = _readUrl(json['audioUrl']);
    final durationMs = json['durationMs'];
    final text = json['text'];
    final options = json['options'];
    final correctOption = json['correctOption'];
    if (id is! String ||
        audioUrl == null ||
        durationMs is! int ||
        durationMs <= 0 ||
        text is! String ||
        options is! List ||
        options.length != optionCount ||
        options.any((option) => option is! String) ||
        correctOption is! int ||
        correctOption < 0 ||
        correctOption >= optionCount) {
      throw const FormatException('题目内容无效');
    }
    return AssessmentQuestion(
      id: id,
      level: level,
      audioUrl: audioUrl,
      audioUrlChina: _readUrl(json['audioUrlChina']),
      duration: Duration(milliseconds: durationMs),
      text: text,
      options: List.unmodifiable(options.cast<String>()),
      correctOption: correctOption,
    );
  }

  static Uri? _readUrl(Object? value) {
    final uri = value is String ? Uri.tryParse(value) : null;
    return uri != null && uri.hasScheme ? uri : null;
  }
}
