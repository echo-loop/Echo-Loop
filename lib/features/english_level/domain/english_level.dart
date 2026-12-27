/// 英语听力水平，从低到高。
enum EnglishLevel {
  preA1('pre_a1', 'Pre-A1'),
  a1('a1', 'A1'),
  a2('a2', 'A2'),
  b1('b1', 'B1'),
  b2('b2', 'B2'),
  c1Plus('c1_plus', 'C1+');

  const EnglishLevel(this.apiValue, this.label);

  /// 接口与本地存储使用的稳定标识。
  final String apiValue;

  /// CEFR 名称，各语言通用。
  final String label;

  static EnglishLevel? tryParse(Object? value) {
    for (final level in values) {
      if (level.apiValue == value) return level;
    }
    return null;
  }
}

/// 水平的来源。
enum EnglishLevelSource {
  /// 测评得出的结果。
  assessment('assessment'),

  /// 用户自行选择。
  manual('manual'),

  /// 没有测评结果时，测评开始前的自评。
  selfAssessment('self_assessment');

  const EnglishLevelSource(this.apiValue);

  final String apiValue;

  static EnglishLevelSource? tryParse(Object? value) {
    for (final source in values) {
      if (source.apiValue == value) return source;
    }
    return null;
  }
}

/// 用户当前的水平，测评结果可能跨相邻两级，单一等级时 [low] 与 [high] 相同。
class UserEnglishLevel {
  UserEnglishLevel({
    required this.low,
    required this.high,
    required this.source,
    required this.setAt,
    this.assessedAt,
  }) {
    if (low.index > high.index) {
      throw ArgumentError('水平下限不能高于上限');
    }
  }

  final EnglishLevel low;
  final EnglishLevel high;
  final EnglishLevelSource source;

  /// 设置时间；多设备之间以较晚的设置为准。
  final DateTime setAt;

  /// 最近一次得出测评结果的时间，手动修改时保留。
  final DateTime? assessedAt;

  bool get isSingleLevel => low == high;

  /// 内容无效时抛出 [FormatException]。
  factory UserEnglishLevel.fromJson(Object? json) {
    if (json is! Map) throw const FormatException('水平必须是对象');
    final low = EnglishLevel.tryParse(json['low']);
    final high = EnglishLevel.tryParse(json['high']);
    final source = EnglishLevelSource.tryParse(json['source']);
    final setAt = _readTime(json['setAt']);
    if (low == null ||
        high == null ||
        low.index > high.index ||
        source == null ||
        setAt == null) {
      throw const FormatException('水平内容无效');
    }
    return UserEnglishLevel(
      low: low,
      high: high,
      source: source,
      setAt: setAt,
      assessedAt: _readTime(json['assessedAt']),
    );
  }

  Map<String, Object?> toJson() => {
    'low': low.apiValue,
    'high': high.apiValue,
    'source': source.apiValue,
    'setAt': _writeTime(setAt),
    'assessedAt': switch (assessedAt) {
      final time? => _writeTime(time),
      null => null,
    },
  };

  static DateTime? _readTime(Object? value) =>
      value is String ? DateTime.tryParse(value)?.toUtc() : null;

  /// 统一到毫秒精度，避免本机与服务端往返后同一时间不相等。
  static String _writeTime(DateTime time) =>
      DateTime.fromMillisecondsSinceEpoch(
        time.millisecondsSinceEpoch,
        isUtc: true,
      ).toIso8601String();

  @override
  bool operator ==(Object other) =>
      other is UserEnglishLevel &&
      other.low == low &&
      other.high == high &&
      other.source == source &&
      other.setAt.isAtSameMomentAs(setAt) &&
      other.assessedAt?.millisecondsSinceEpoch ==
          assessedAt?.millisecondsSinceEpoch;

  @override
  int get hashCode => Object.hash(
    low,
    high,
    source,
    setAt.millisecondsSinceEpoch,
    assessedAt?.millisecondsSinceEpoch,
  );
}
