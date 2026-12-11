import 'package:echo_loop/features/account_usage/domain/account_usage.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _period({int? limit = 500, int used = 120}) => {
  'type': 'weekly',
  'limit': limit,
  'used': used,
  'resetAt': '2026-12-15T08:00:00.000Z',
};

void main() {
  test('解析简化后的用量响应', () {
    final usage = AccountUsage.fromJson({
      'plan': 'free',
      'periods': [
        _period(),
        {..._period(limit: 1000), 'type': 'monthly'},
      ],
    });
    expect(usage.plan, 'free');
    expect(usage.periods.map((period) => period.type), ['weekly', 'monthly']);
    final weekly = usage.periods.first;
    expect(weekly.progress, 0.24);
    expect(weekly.resetAt, DateTime.utc(2026, 12, 15, 8));
  });

  test('不限量没有进度，超额和零上限显示满额', () {
    expect(CreditPeriodUsage.fromJson(_period(limit: null)).progress, isNull);
    expect(CreditPeriodUsage.fromJson(_period(used: 600)).progress, 1);
    expect(CreditPeriodUsage.fromJson(_period(limit: 0, used: 0)).progress, 1);
  });

  test('缺失周期或用量为负时拒绝响应', () {
    expect(
      () => AccountUsage.fromJson({'plan': 'free'}),
      throwsFormatException,
    );
    expect(
      () => CreditPeriodUsage.fromJson(_period(used: -1)),
      throwsFormatException,
    );
  });
}
