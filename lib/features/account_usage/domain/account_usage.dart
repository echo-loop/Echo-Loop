/// 后端返回的 AI 套餐与各周期用量。
class AccountUsage {
  const AccountUsage({required this.plan, required this.periods});

  factory AccountUsage.fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const FormatException('Usage response must be a JSON object');
    }
    final periods = json['periods'];
    if (periods is! List<Object?>) {
      throw const FormatException('Usage periods must be a JSON array');
    }
    return AccountUsage(
      plan: _text(json['plan']),
      periods: List.unmodifiable(periods.map(CreditPeriodUsage.fromJson)),
    );
  }

  final String plan;
  final List<CreditPeriodUsage> periods;
}

/// 各周期的积分上限、已结算用量和重置时间。
class CreditPeriodUsage {
  const CreditPeriodUsage({
    required this.type,
    required this.limit,
    required this.used,
    required this.resetAt,
  });

  factory CreditPeriodUsage.fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const FormatException('Credit period must be a JSON object');
    }
    return CreditPeriodUsage(
      type: _text(json['type']),
      limit: _nullableCredits(json, 'limit'),
      used: _credits(json['used']),
      resetAt: DateTime.parse(_text(json['resetAt'])),
    );
  }

  final String type;
  final int? limit;
  final int used;
  final DateTime resetAt;

  /// 进度按已结算用量计算，展示范围为 0 到 100%。
  double? get progress {
    final limit = this.limit;
    if (limit == null) return null;
    if (limit == 0) return 1;
    return (used / limit).clamp(0.0, 1.0);
  }
}

String _text(Object? value) {
  if (value is String && value.isNotEmpty) return value;
  throw const FormatException('Expected non-empty usage field');
}

int _credits(Object? value) {
  if (value is int && value >= 0) return value;
  throw const FormatException('Expected non-negative credit amount');
}

int? _nullableCredits(Map<String, Object?> json, String key) {
  if (json.containsKey(key) && json[key] == null) return null;
  return _credits(json[key]);
}
