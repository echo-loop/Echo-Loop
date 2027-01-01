import 'package:echo_loop/features/daily_goal_check_in/providers/daily_check_in_share_provider.dart';
// 学习统计头部组件 Widget 测试
//
// 验证今日卡片、本周柱状图、词汇量 badge 的渲染和交互。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:drift/native.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/daily_goal_check_in/widgets/daily_check_in_share_icon.dart';
import 'package:echo_loop/widgets/study/study_stats_header.dart';
import 'package:echo_loop/providers/learning_settings_provider.dart';
import 'package:echo_loop/providers/study_stats_provider.dart';
import 'package:echo_loop/theme/app_theme.dart';

import '../helpers/svg_icon_finder.dart';

import '../helpers/mock_providers.dart';

// ========== 测试用 Mock ==========

/// 测试用 StudyStatsNotifier — 返回预设数据，不访问 StudyTimeService
class _TestStudyStatsNotifier extends StudyStatsNotifier {
  final StudyStats _data;

  _TestStudyStatsNotifier(this._data);

  @override
  Future<StudyStats> build() async => _data;
}

void main() {
  /// 每个测试共享的内存数据库，tearDown 时关闭
  late AppDatabase testDb;
  late SharedPreferences prefs;

  setUp(() async {
    testDb = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  tearDown(() => testDb.close());

  Widget createTestWidget({
    required StudyStats stats,
    Locale locale = const Locale('en'),
    AppDatabase? db,
    LearningSettings learningSettings = const LearningSettings(),
    String? shareUserId,
    VoidCallback? onOpenCalendar,
  }) {
    final effectiveDb = db ?? testDb;
    return ProviderScope(
      overrides: dedupeOverrides([
        analyticsOverride(),
        dailyShareUserIdProvider.overrideWithValue(shareUserId),
        appDatabaseProvider.overrideWithValue(effectiveDb),
        sharedPreferencesProvider.overrideWithValue(prefs),
        studyStatsProvider.overrideWith(() => _TestStudyStatsNotifier(stats)),
        initialLearningSettingsProvider.overrideWithValue(learningSettings),
      ]),
      child: MaterialApp(
        locale: locale,
        supportedLocales: const [Locale('en'), Locale('zh')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.light(),
        home: Scaffold(
          body: StudyStatsHeader(onOpenCalendar: onOpenCalendar ?? () {}),
        ),
      ),
    );
  }

  group('StudyStatsHeader — 今日卡片', () {
    testWidgets('显示今日时长', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(
            todaySeconds: 1800, // 30 min
            weekTotalSeconds: 7200,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Today'), findsOneWidget);
      expect(find.text('30 min'), findsOneWidget);
    });

    testWidgets('零时长显示 0 min', (tester) async {
      await tester.pumpWidget(createTestWidget(stats: const StudyStats()));
      await tester.pumpAndSettle();

      expect(find.text('0 min'), findsOneWidget);
    });

    testWidgets('大时长格式化为小时分钟', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(
            todaySeconds: 5400, // 90 min = 1h 30m
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1h 30m'), findsOneWidget);
    });

    testWidgets('词汇今日新增显示在今日卡片内', (tester) async {
      await tester.pumpWidget(
        createTestWidget(stats: const StudyStats(todayNewWordForms: 42)),
      );
      await tester.pumpAndSettle();

      expect(find.text('42'), findsOneWidget);
    });

    testWidgets('听、说、新词三项都有维度标签，避免只看到数字', (tester) async {
      await tester.pumpWidget(
        createTestWidget(stats: const StudyStats(todaySeconds: 60)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Listen'), findsOneWidget);
      expect(find.text('Speak'), findsOneWidget);
      expect(find.text('New words'), findsOneWidget);
    });

    testWidgets('未打卡时右侧显示目标时长与完成百分比徽章，进度条按已学比例填充', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(todaySeconds: 300), // 5 min
          learningSettings: const LearningSettings(dailyGoalMinutes: 10),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Goal 10 min'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      expect(find.text('Checked in today'), findsNothing);
      expect(find.byIcon(Icons.check), findsNothing);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, closeTo(0.5, 1e-9));
    });

    testWidgets('未打卡且已学超过目标时进度条与百分比徽章都封顶为 100%', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(todaySeconds: 1800), // 30 min
          learningSettings: const LearningSettings(dailyGoalMinutes: 10),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Goal 10 min'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, 1.0);
    });

    testWidgets('未登录用户已打卡时显示状态胶囊，不显示分享入口', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(todaySeconds: 900, isTodayCheckedIn: true),
          learningSettings: const LearningSettings(dailyGoalMinutes: 10),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Checked in today'), findsOneWidget);
      expect(find.text('Goal 10 min'), findsNothing);
      expect(find.text('100%'), findsNothing);
      expect(svgIcon('assets/icon/check-circle-3.svg'), findsNothing);
      expect(find.byType(DailyCheckInShareIcon), findsNothing);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, 1.0);
    });

    testWidgets('登录用户的打卡状态胶囊同时包含分享图标并作为一个按钮', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(todaySeconds: 900, isTodayCheckedIn: true),
          learningSettings: const LearningSettings(dailyGoalMinutes: 10),
          shareUserId: 'test-user',
        ),
      );
      await tester.pumpAndSettle();

      final shareButton = find
          .ancestor(
            of: find.byType(DailyCheckInShareIcon),
            matching: find.byType(InkWell),
          )
          .first;
      expect(
        find.descendant(
          of: shareButton,
          matching: svgIcon('assets/icon/check-circle-3.svg'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: shareButton,
          matching: find.text('Checked in today'),
        ),
        findsOneWidget,
      );
      expect(tester.widget<InkWell>(shareButton).onTap, isNotNull);
    });
  });

  group('StudyStatsHeader — 本周柱状图', () {
    testWidgets('标题行显示本周累计时长', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(
            weekTotalSeconds: 7200, // 2h 0m
            dailySeconds: [0, 0, 0, 0, 0, 0, 600],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('This Week: 2h 0m'), findsOneWidget);
      expect(find.byIcon(Icons.date_range_outlined), findsOneWidget);
    });

    testWidgets('有学习数据时显示柱状图卡片', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(dailySeconds: [0, 0, 0, 0, 0, 0, 600]),
        ),
      );
      await tester.pumpAndSettle();

      // 两张 Card：今日卡片 + 柱状图卡片
      expect(find.byType(Card), findsNWidgets(2));
    });

    for (final (width, isTwoColumn) in [(1200.0, true), (400.0, false)]) {
      testWidgets('宽度 $width 时两张卡片${isTwoColumn ? '并排等高' : '上下排列'}', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          createTestWidget(
            stats: const StudyStats(dailySeconds: [0, 0, 0, 0, 0, 0, 600]),
          ),
        );
        await tester.pumpAndSettle();

        final today = tester.getRect(find.byType(Card).first);
        final weekly = tester.getRect(find.byType(Card).last);
        if (isTwoColumn) {
          expect(weekly.left, greaterThan(today.right));
          expect(weekly.top, today.top);
          expect(weekly.height, today.height);
        } else {
          expect(weekly.top, greaterThan(today.bottom));
        }
      });
    }

    testWidgets('全零数据不显示柱状图卡片', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(dailySeconds: [0, 0, 0, 0, 0, 0, 0]),
        ),
      );
      await tester.pumpAndSettle();

      // 仅今日卡片，无柱状图
      expect(find.byType(Card), findsOneWidget);
    });

    testWidgets('柱状图显示星期标签', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(dailySeconds: [300, 600, 0, 0, 0, 0, 900]),
        ),
      );
      await tester.pumpAndSettle();

      final weekdayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      for (final label in weekdayLabels) {
        expect(find.text(label), findsAtLeast(1));
      }
    });

    testWidgets('非零柱体显示分钟数', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(
            dailySeconds: [0, 0, 0, 0, 0, 0, 1800], // 30 min
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('30m'), findsOneWidget);
    });

    testWidgets('点击卡片标题或无数据的柱子打开学习日历，有数据的柱子与关闭按钮不触发', (tester) async {
      var openCount = 0;
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(
            weekTotalSeconds: 7200,
            dailySeconds: [0, 0, 0, 0, 0, 0, 600],
          ),
          onOpenCalendar: () => openCount++,
        ),
      );
      await tester.pumpAndSettle();

      // 标题与无数据的柱子不接收指针事件，按坐标点击其下方的卡片点击层
      await tester.tapAt(tester.getCenter(find.text('This Week: 2h 0m')));
      await tester.pumpAndSettle();
      expect(openCount, 1);

      const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      await tester.tapAt(
        tester.getCenter(find.text(weekdays[yesterday.weekday - 1])),
      );
      await tester.pumpAndSettle();
      expect(openCount, 2);

      await tester.tap(find.byTooltip('Hide weekly chart'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(openCount, 2);

      await tester.tap(find.text('10m'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(openCount, 2);
    });

    for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
      testWidgets('关闭按钮不撑高标题行且与标题居中对齐（${platform.name}）', (tester) async {
        await tester.pumpWidget(
          createTestWidget(
            stats: const StudyStats(
              weekTotalSeconds: 7200,
              dailySeconds: [0, 0, 0, 0, 0, 0, 600],
            ),
          ),
        );
        await tester.pumpAndSettle();

        final title = find.text('This Week: 2h 0m');
        final cardTop = tester
            .getTopLeft(
              find.ancestor(of: title, matching: find.byType(Stack)).first,
            )
            .dy;
        final titleCenter = tester.getCenter(title).dy;
        expect(titleCenter - cardTop, closeTo(21, 1));
        expect(
          tester.getCenter(find.byIcon(Icons.close_rounded)).dy,
          closeTo(titleCenter, 1),
        );
        // 首个柱子的内容区紧随标题行，标题行高度不受点击区域影响
        expect(
          tester.getTopLeft(find.text('10m')).dy - cardTop,
          closeTo(43, 1),
        );
      }, variant: TargetPlatformVariant.only(platform));
    }

    testWidgets('指针位于有数据的柱子或关闭按钮上时不命中卡片点击层，避免整卡高亮', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(
            weekTotalSeconds: 7200,
            dailySeconds: [0, 0, 0, 0, 0, 0, 600],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final title = find.text('This Week: 2h 0m');
      final cardInk = tester.renderObject(
        find
            .descendant(
              of: find.ancestor(of: title, matching: find.byType(Stack)).first,
              matching: find.byType(InkWell),
            )
            .first,
      );
      bool hitsCardInk(Finder finder) => tester
          .hitTestOnBinding(tester.getCenter(finder))
          .path
          .any((entry) => entry.target == cardInk);

      expect(hitsCardInk(title), isTrue);
      expect(hitsCardInk(find.text('10m')), isFalse);
      expect(hitsCardInk(find.byIcon(Icons.close_rounded)), isFalse);
    });

    testWidgets('取消确认框后保留柱状图且不写入设置', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(
            weekTotalSeconds: 7200,
            dailySeconds: [0, 0, 0, 0, 0, 0, 600],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Hide weekly chart'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('This Week: 2h 0m'), findsOneWidget);
      expect(prefs.getBool(LearningSettingsKeys.showWeeklyStudyChart), isNull);
    });

    testWidgets('确认后隐藏柱状图、今日卡片保留并写入关闭状态', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(
            weekTotalSeconds: 7200,
            todaySeconds: 600,
            dailySeconds: [0, 0, 0, 0, 0, 0, 600],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Hide weekly chart'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
      await tester.pumpAndSettle();

      expect(find.text('This Week: 2h 0m'), findsNothing);
      expect(find.byType(Card), findsOneWidget);
      expect(prefs.getBool(LearningSettingsKeys.showWeeklyStudyChart), isFalse);
    });

    testWidgets('设置中已关闭时不显示柱状图', (tester) async {
      // 设置从 SP 构建，需直接写入 SP 而非仅覆盖 initialLearningSettingsProvider
      await prefs.setBool(LearningSettingsKeys.showWeeklyStudyChart, false);
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(
            weekTotalSeconds: 7200,
            dailySeconds: [0, 0, 0, 0, 0, 0, 600],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('This Week: 2h 0m'), findsNothing);
    });
  });

  group('StudyStatsHeader — 词汇量', () {
    testWidgets('点击词汇区域打开底部弹窗', (tester) async {
      await testDb.learnedWordFormDao.insertIfAbsentAll({
        'beta': DateTime(2026, 3, 12, 10),
      });

      await tester.pumpWidget(
        createTestWidget(stats: const StudyStats(todayNewWordForms: 1)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('1'));
      await tester.pumpAndSettle();

      expect(find.text('Vocab'), findsWidgets);
      expect(find.text('1 words'), findsOneWidget);
      expect(find.text('beta'), findsOneWidget);
    });
  });

  group('StudyStatsHeader — 今日卡片 clamp', () {
    testWidgets('input+output > total 时 clamp 显示正确', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          locale: const Locale('zh'),
          stats: const StudyStats(
            todaySeconds: 1500, // 25 min
            todayInputSeconds: 1440, // 24 min（超过 total）
            todayOutputSeconds: 1260, // 21 min
            dailySeconds: [0, 0, 0, 0, 0, 0, 1500],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 总时长正常显示 25 分钟（中文格式）
      expect(find.text('25 分钟'), findsOneWidget);

      // input: min(1440, 1500) = 1440 → 24分
      // output: min(1260, 1500) = 1260 → 21分（听说独立 clamp，不互相挤占）
      expect(find.text('24分'), findsOneWidget);
      expect(find.text('21分'), findsOneWidget);
    });

    testWidgets('input+output <= total 时不 clamp', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          locale: const Locale('zh'),
          stats: const StudyStats(
            todaySeconds: 1800, // 30 min
            todayInputSeconds: 900, // 15 min
            todayOutputSeconds: 600, // 10 min
            dailySeconds: [0, 0, 0, 0, 0, 0, 1800],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('30 分钟'), findsOneWidget);
      expect(find.text('15分'), findsOneWidget);
      expect(find.text('10分'), findsOneWidget);
    });
  });

  group('StudyStatsHeader — 柱状图基于 totalSeconds', () {
    testWidgets('柱顶标签显示 total 而非 input+output', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(
            todaySeconds: 1500, // 25 min
            weekTotalSeconds: 1500,
            dailySeconds: [0, 0, 0, 0, 0, 0, 1500],
            dailyInputSeconds: [0, 0, 0, 0, 0, 0, 1440],
            dailyOutputSeconds: [0, 0, 0, 0, 0, 0, 1260],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 柱顶应显示 25m（基于 totalSeconds 1500/60=25）
      expect(find.text('25m'), findsOneWidget);
      // 不应显示 45m（input+output 的错误值）
      expect(find.text('45m'), findsNothing);
    });

    testWidgets('input+output > total 时柱状图 clamp 不溢出', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(
            weekTotalSeconds: 1800,
            dailySeconds: [0, 0, 0, 0, 0, 0, 1800],
            dailyInputSeconds: [0, 0, 0, 0, 0, 0, 1200],
            dailyOutputSeconds: [0, 0, 0, 0, 0, 0, 900],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 柱顶显示 30m（totalSeconds 1800/60=30）
      expect(find.text('30m'), findsOneWidget);
    });

    testWidgets('三段堆叠高度包含浮点误差时不触发布局溢出', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(
            weekTotalSeconds: 1800,
            dailySeconds: [0, 0, 0, 0, 0, 0, 1800],
            dailyInputSeconds: [0, 0, 0, 0, 0, 0, 299],
            dailyOutputSeconds: [0, 0, 0, 0, 0, 0, 701],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('30m'), findsOneWidget);
    });
  });

  group('StudyStatsHeader — 听/说弹窗推荐表格', () {
    testWidgets('点击听区域弹窗显示完整推荐表（英文）', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(todaySeconds: 600, todayInputSeconds: 300),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.headphones_outlined));
      await tester.pumpAndSettle();

      // 弹窗标题
      expect(find.text('Listening Details'), findsOneWidget);
      // 小节标题 + 表头
      expect(find.text('Daily minimum recommendation'), findsOneWidget);
      expect(find.text('Listening (input)'), findsOneWidget);
      expect(find.text('Speaking (output)'), findsOneWidget);
      // 等级标签
      expect(find.text('Beginner'), findsOneWidget);
      expect(find.text('Intermediate'), findsOneWidget);
      expect(find.text('Advanced'), findsOneWidget);
      // 听力时长
      expect(find.text('12min'), findsAtLeast(1));
      expect(find.text('15min'), findsAtLeast(1));
      expect(find.text('18min'), findsAtLeast(1));
      // 说的时长
      expect(find.text('8min'), findsOneWidget);
      expect(find.text('10min'), findsAtLeast(1));
      // 输入 + 输出词数（~5,000w 出现 2 次：初级输入 + 高级输出）
      expect(find.text('~5,000w'), findsNWidgets(2));
      expect(find.text('~1,700w'), findsOneWidget);
      // 脚注
      expect(
        find.text('Input/output ratio trends from ~3:2 to ~1:1 as level rises'),
        findsOneWidget,
      );
    });

    testWidgets('点击说区域弹窗显示完整推荐表（英文）', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(todaySeconds: 600, todayOutputSeconds: 300),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.mic_outlined));
      await tester.pumpAndSettle();

      // 弹窗标题 + 表头
      expect(find.text('Speaking Details'), findsOneWidget);
      expect(find.text('Listening (input)'), findsOneWidget);
      expect(find.text('Speaking (output)'), findsOneWidget);
      // 听 + 说时长都出现
      expect(find.text('12min'), findsAtLeast(1));
      expect(find.text('15min'), findsAtLeast(1));
      expect(find.text('18min'), findsAtLeast(1));
      expect(find.text('8min'), findsOneWidget);
      expect(find.text('10min'), findsAtLeast(1));
      // 输出词数（~5,000w 出现 2 次：初级输入 + 高级输出）
      expect(find.text('~1,700w'), findsOneWidget);
      expect(find.text('~3,500w'), findsOneWidget);
      expect(find.text('~5,000w'), findsNWidgets(2));
    });

    testWidgets('点击听区域弹窗显示完整推荐表（中文）', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(todaySeconds: 600, todayInputSeconds: 300),
          locale: const Locale('zh'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.headphones_outlined));
      await tester.pumpAndSettle();

      // 弹窗标题
      expect(find.text('听力详情'), findsOneWidget);
      // 小节标题
      expect(find.text('每日推荐最少练习量'), findsOneWidget);
      // 表头
      expect(find.text('听力（输入）'), findsOneWidget);
      expect(find.text('口语（输出）'), findsOneWidget);
      // 中文等级名
      expect(find.text('初级'), findsOneWidget);
      expect(find.text('中级'), findsOneWidget);
      expect(find.text('高级'), findsOneWidget);
      // 听力时长
      expect(find.text('12分钟'), findsAtLeast(1));
      expect(find.text('15分钟'), findsAtLeast(1));
      expect(find.text('18分钟'), findsAtLeast(1));
      // 说的时长
      expect(find.text('8分钟'), findsOneWidget);
      expect(find.text('10分钟'), findsAtLeast(1));
      // 中文脚注
      expect(find.text('输入输出比随水平提升从 ~3:2 趋近 ~1:1'), findsOneWidget);
    });
  });

  group('StudyStatsHeader — 中文本地化', () {
    testWidgets('中文标签', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          stats: const StudyStats(
            todaySeconds: 1800,
            weekTotalSeconds: 3600,
            learnedWordFormCount: 1234,
            todayNewWordForms: 12,
            dailySeconds: [0, 0, 0, 0, 0, 0, 1800],
          ),
          locale: const Locale('zh'),
        ),
      );
      await tester.pumpAndSettle();

      // 今日卡片
      expect(find.text('今日'), findsOneWidget);
      expect(find.text('30 分钟'), findsOneWidget);
      // 本周柱状图标题
      expect(find.text('本周: 1小时0分钟'), findsOneWidget);
      // 词汇今日新增（嵌入今日卡片）
      expect(find.text('12'), findsOneWidget);
    });
  });
}
