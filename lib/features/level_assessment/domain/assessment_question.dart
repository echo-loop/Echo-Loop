/// 题目等级。结果分为六档，但 Pre-A1 没有对应的题目。
enum QuestionLevel {
  a1('A1', 0),
  a2('A2', 1),
  b1('B1', 2),
  b2('B2', 3),
  c1('C1', 4);

  const QuestionLevel(this.apiValue, this.defaultDifficulty);

  final String apiValue;

  /// 选题时使用的典型难度；估计水平时使用题目自身的参数。
  final double defaultDifficulty;
}

/// 一道听力选择题。选项固定三个，“不确定”由界面添加。
class AssessmentQuestion {
  const AssessmentQuestion({
    required this.id,
    required this.level,
    required this.audioUrl,
    required this.audioUrlChina,
    required this.text,
    required this.options,
    required this.correctOption,
    required this.parameters,
  });

  static const optionCount = 3;

  final String id;
  final QuestionLevel level;
  final Uri audioUrl;
  final Uri? audioUrlChina;
  final String text;
  final List<String> options;
  final int correctOption;
  final ItemParameters parameters;

  /// 内容无效时抛出 [FormatException]。
  factory AssessmentQuestion.fromJson(Object? json, QuestionLevel level) {
    if (json is! Map) throw const FormatException('题目必须是对象');
    final id = json['id'];
    final audioUrl = _readUrl(json['audioUrl']);
    final text = json['text'];
    final options = json['options'];
    final correctOption = json['correctOption'];
    final discrimination = json['discrimination'];
    final difficulty = json['difficulty'];
    final guessing = json['guessing'];
    if (id is! String ||
        audioUrl == null ||
        text is! String ||
        options is! List ||
        options.length != optionCount ||
        options.any((option) => option is! String) ||
        correctOption is! int ||
        correctOption < 0 ||
        correctOption >= optionCount ||
        discrimination is! num ||
        discrimination <= 0 ||
        difficulty is! num ||
        guessing is! num ||
        guessing < 0 ||
        guessing >= 1) {
      throw const FormatException('题目内容无效');
    }
    return AssessmentQuestion(
      id: id,
      level: level,
      audioUrl: audioUrl,
      audioUrlChina: _readUrl(json['audioUrlChina']),
      text: text,
      options: List.unmodifiable(options.cast<String>()),
      correctOption: correctOption,
      parameters: ItemParameters(
        discrimination: discrimination.toDouble(),
        difficulty: difficulty.toDouble(),
        guessing: guessing.toDouble(),
      ),
    );
  }

  static Uri? _readUrl(Object? value) {
    final uri = value is String ? Uri.tryParse(value) : null;
    return uri != null && uri.hasScheme ? uri : null;
  }
}

/// 三参数逻辑斯蒂模型的题目参数。
class ItemParameters {
  const ItemParameters({
    this.discrimination = 1.7,
    required this.difficulty,
    this.guessing = 0.25,
  });

  final double discrimination;
  final double difficulty;
  final double guessing;
}
