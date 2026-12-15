/// 学习计划「大阶段内不限顺序」的 macOS 交互测试。
///
/// 走真实计划页 + 真实 [LearningProgressNotifier]（进度与完成记录写入内存数据库），
/// 播放器使用测试替身模拟播完。结合 AppLogger 日志核对：
/// - 点选非当前步骤即可开始，完成后只记该步、指针回到第一个未处理步骤，
///   完成弹窗不再提供「继续」；
/// - 精听前打开难句跟读（无难句）给出提示；任意步骤（含首次学习入口）可跳过；
/// - 只剩最后一个未处理步骤时完成弹窗显示「完成首次学习」，完成后进入首轮复习，
///   未解锁的复习步骤不可点选。
///
/// 数据库为内存库，不读写本机学习数据。
///
/// 运行：flutter test integration_test/learning_plan_free_order_test.dart -d macos --flavor dev
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart' as db;
import 'package:echo_loop/database/enums.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/main.dart';
import 'package:echo_loop/models/speech_practice_models.dart';
import 'package:echo_loop/providers/learning_progress_provider.dart';
import 'package:echo_loop/providers/learning_session/blind_listen_player_provider.dart';
import 'package:echo_loop/providers/learning_session/learning_session_provider.dart';
import 'package:echo_loop/router/app_router.dart';
import 'package:echo_loop/screens/blind_listen_player_screen.dart';
import 'package:echo_loop/screens/learning_plan_screen.dart';
import 'package:echo_loop/services/app_logger.dart';
import 'package:echo_loop/services/speech_permission_service.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:echo_loop/widgets/dialogs/step_complete_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:window_manager/window_manager.dart';

import 'helpers/test_main_setup.dart';
import 'helpers/test_notifiers.dart';

const _audioId = 'test-audio-1';
const _planRoute = '/collections/test-collection-1/test-audio-1/plan';

/// 真实进度逻辑：只把初始态置为「已加载、无进度」，其余全部走生产实现。
class _RealLearningProgressNotifier extends LearningProgressNotifier {
  @override
  LearningProgressState build() {
    super.build();
    return const LearningProgressState();
  }
}

/// 麦克风权限直接放行，避免 macOS 弹系统授权。
class _GrantedSpeechPermissionService implements SpeechPermissionService {
  static const _granted = SpeechPracticePermissionState(
    microphone: SpeechPracticePermissionStatus.granted,
    speech: SpeechPracticePermissionStatus.granted,
  );

  @override
  bool get isSupported => true;

  @override
  Future<SpeechPracticePermissionState> getStatus() async => _granted;

  @override
  Future<SpeechPracticePermissionState> request() async => _granted;

  @override
  Future<void> openAppSettings() async {}
}

void main() {
  setupIntegrationTestBinding();
  registerCommonSetUpAll();

  // macOS 会暂停被遮挡窗口的帧刷新，测试期间把窗口置顶，避免 pump 卡住。
  setUpAll(() async {
    await windowManager.ensureInitialized();
    await windowManager.show();
    await windowManager.focus();
    await windowManager.setAlwaysOnTop(true);
  });

  tearDownAll(() async {
    await windowManager.setAlwaysOnTop(false);
    await windowManager.hide();
  });

  late db.AppDatabase database;
  Directory? appDir;
  late AppLocalizations l10n;

  setUp(() async {
    database = db.AppDatabase(
      NativeDatabase.memory(setup: db.configureAppDatabaseConnection),
    );
    // 临时数据目录 + 占位音频文件：让计划页的媒体就绪检查通过，不触碰本机数据。
    final dir = await Directory.systemTemp.createTemp('free-order-test-');
    appDir = dir;
    appDataDirectoryOverride = dir;
    // 用一段真实音频做素材（复制到临时目录，不导入本机音频库）。
    // macOS 沙盒内读不到 ~/Downloads，运行前需在宿主侧把任意 mp3 复制为
    // App 容器 tmp 下的 free_order_fixture.mp3（即 Directory.systemTemp）。
    final fixture = File('${Directory.systemTemp.path}/free_order_fixture.mp3');
    expect(fixture.existsSync(), isTrue, reason: '缺少音频素材 ${fixture.path}');
    await Directory('${dir.path}/audios').create(recursive: true);
    await fixture.copy('${dir.path}/audios/test.mp3');
    AppLogger.instance.clear();
  });

  tearDown(() async {
    appDataDirectoryOverride = null;
    await appDir?.delete(recursive: true);
    appDir = null;
    await database.close();
  });

  /// 本用例产生的进度相关日志（只取本次改动关注的几类）。
  List<String> flowLogs() => [
    for (final entry in AppLogger.instance.entries)
      if ((entry.tag == 'LearningProgress' || entry.tag == 'LearningPlan') &&
          (entry.message.startsWith('点选步骤卡') ||
              entry.message.startsWith('选择子步骤') ||
              entry.message.startsWith('completeCurrentSubStage') ||
              entry.message.startsWith('跳过子步骤') ||
              entry.message.startsWith('难句跟读入口无难句')))
        entry.message,
  ];

  Future<void> pumpFor(WidgetTester tester, [int milliseconds = 300]) async {
    final end = DateTime.now().add(Duration(milliseconds: milliseconds));
    do {
      await tester.pump(const Duration(milliseconds: 50));
    } while (DateTime.now().isBefore(end));
  }

  Future<void> waitFor(
    WidgetTester tester,
    Finder finder,
    String reason,
  ) async {
    for (var i = 0; i < 60 && finder.evaluate().isEmpty; i++) {
      await pumpFor(tester, 100);
    }
    if (finder.evaluate().isEmpty) {
      final texts = [
        for (final element in find.byType(Text).evaluate())
          (element.widget as Text).data,
      ].whereType<String>();
      AppLogger.log('FreeOrderTest', '未找到 $reason，当前文本：${texts.join(' | ')}');
    }
    expect(finder, findsWidgets, reason: reason);
  }

  Future<ProviderContainer> openPlan(WidgetTester tester) async {
    await tester.pumpWidget(
      createTestAppWithAudio(
        progressOverride: createTestLearningProgress(),
        extraOverrides: [
          learningProgressProvider.overrideWith(
            _RealLearningProgressNotifier.new,
          ),
          learningProgressDaoProvider.overrideWithValue(
            database.learningProgressDao,
          ),
          stageCompletionDaoProvider.overrideWithValue(
            database.stageCompletionDao,
          ),
          speechPermissionServiceProvider.overrideWithValue(
            _GrantedSpeechPermissionService(),
          ),
        ],
      ),
    );
    await safeSettle(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(EchoLoopApp)),
    );
    // 学习进度外键指向音频表，先插入音频行。
    final now = DateTime.now();
    await database
        .into(database.audioItems)
        .insert(
          db.AudioItemsCompanion.insert(
            id: _audioId,
            name: 'Test Audio',
            addedDate: now,
            updatedAt: now,
          ),
        );
    // 与真实首次打开一致：新建 v2 进度（入口为逐句精听）并落库。
    await container
        .read(learningProgressProvider.notifier)
        .ensureProgress(_audioId);
    // 用 go 建立与真实入口一致的完整路由栈（合集页 → 计划页）；push 叠在
    // /study 外壳上时，练习页返回会触发外壳重解析而塌栈回首页。
    container.read(appRouterProvider).go(_planRoute);
    await waitFor(tester, find.byType(LearningPlanScreen), '应进入学习计划页');
    l10n = AppLocalizations.of(
      tester.element(find.byType(LearningPlanScreen)),
    )!;
    await waitFor(tester, find.text(l10n.startLearning), '计划页底部应为开始学习');
    return container;
  }

  LearningProgressState progressState(ProviderContainer c) =>
      c.read(learningProgressProvider);

  /// 点击计划页首次学习区的步骤卡（按标题，先滚动到可见）。
  Future<void> tapStep(WidgetTester tester, String title) async {
    await waitFor(tester, find.text(title), '步骤卡 $title');
    final step = find.text(title).first;
    await tester.ensureVisible(step);
    await pumpFor(tester);
    await tester.tap(step);
    await pumpFor(tester, 800);
  }

  /// 在盲听播放器里模拟播完，弹出完成对话框。
  Future<void> finishBlindListen(WidgetTester tester) async {
    await waitFor(tester, find.byType(BlindListenPlayerScreen), '应进入盲听播放器');
    final container = ProviderScope.containerOf(
      tester.element(find.byType(BlindListenPlayerScreen)),
    );
    (container.read(learningSessionProvider.notifier) as TestLearningSession)
        .setState(
          const LearningSessionState(
            learningMode: LearningMode.blindListen,
            audioItemId: _audioId,
            blindListenPassCount: 1,
            targetBlindListenPasses: 1,
          ),
        );
    final player = container.read(
      blindListenPlayerProvider.notifier,
    ) as TestBlindListenPlayer;
    player.setState(
      player.state.copyWith(
        isPlaying: true,
        currentParagraphIndex: 0,
        totalParagraphs: 1,
      ),
    );
    await pumpFor(tester, 100);
    player.setState(
      player.state.copyWith(isPlaying: false, stepFinished: true),
    );
    await waitFor(tester, find.byType(StepCompleteDialog), '应弹出完成对话框');
  }

  testWidgets('乱序完成：先点选全文盲听并完成，只记该步，指针回到逐句精听', (tester) async {
    final container = await openPlan(tester);

    await tapStep(tester, l10n.stepBlindListening);
    expect(
      progressState(container).progressMap[_audioId]!.currentSubStage,
      SubStageType.blindListen,
      reason: '点选后当前任务切到盲听',
    );
    await waitFor(tester, find.text(l10n.startPractice), '应弹出盲听段落选择弹窗');
    await pumpFor(tester, 800);
    await tester.tap(find.text(l10n.startPractice).last);
    await pumpFor(tester, 800);

    await finishBlindListen(tester);
    // 完成后统一回计划页：只有「完成」，没有「继续」
    expect(find.text(l10n.continueButton), findsNothing);
    expect(find.text(l10n.done), findsOneWidget);
    await tester.tap(find.text(l10n.done));
    await pumpFor(tester, 1200);

    final state = progressState(container);
    final progress = state.progressMap[_audioId]!;
    expect(progress.currentStage, LearningStage.firstLearn);
    expect(progress.currentSubStage, SubStageType.intensiveListen);
    expect(state.completionsFor(_audioId), {'firstLearn:blindListen'});
    expect(state.isStarted(_audioId), isTrue, reason: '有完成记录即视为已开始');
    // 指针回到入口步骤，但底部按钮仍是「继续学习」
    await waitFor(tester, find.text(l10n.continueLearning), '底部按钮应为继续学习');

    // 落库：数据库里的完成记录与进度一致
    final rows = await database.stageCompletionDao.getCompletionKeysByAudio();
    expect(rows[_audioId], {'firstLearn:blindListen'});

    final logs = flowLogs();
    expect(
      logs,
      containsAllInOrder([
        startsWith('点选步骤卡 audio=$_audioId target=firstLearn:blindListen'),
        contains(
          '选择子步骤 audio=$_audioId stage=firstLearn '
          'from=intensiveListen to=blindListen',
        ),
        allOf(
          contains(
            'from=firstLearn:blindListen → to=firstLearn:intensiveListen',
          ),
          contains('(advancedToNextStage=false)'),
          contains('blindListen=done'),
          contains('intensiveListen=todo'),
        ),
      ]),
    );
  });

  testWidgets('跳过与提示：无难句跟读提示，入口可跳过，最后一步完成后进入首轮复习', (tester) async {
    final container = await openPlan(tester);
    SubStageType current() =>
        progressState(container).progressMap[_audioId]!.currentSubStage;

    // 1. 精听前打开难句跟读：无难句 → 提示先做精听或改选全文
    await tapStep(tester, l10n.stepShadowing);
    await waitFor(
      tester,
      find.text(l10n.listenAndRepeatNoDifficultYetHint),
      '应提示先做逐句精听或改选全文跟读',
    );
    // 简报照常打开，可直接跳过
    await waitFor(tester, find.text(l10n.retellSkip), '难句跟读简报应提供跳过');
    await tester.tap(find.text(l10n.retellSkip).last);
    await pumpFor(tester, 800);
    expect(
      progressState(container).progressMap[_audioId]!.skippedSubStageKeys,
      {'firstLearn:listenAndRepeat'},
    );
    expect(current(), SubStageType.intensiveListen);

    // 2. 点选段落复述并跳过
    await tapStep(tester, l10n.stepRetelling);
    await waitFor(tester, find.text(l10n.retellSkip), '复述简报应提供跳过');
    await tester.tap(find.text(l10n.retellSkip).last);
    await pumpFor(tester, 800);
    expect(current(), SubStageType.intensiveListen);

    // 3. 首次学习入口（逐句精听）也可跳过 → 只剩全文盲听
    await tapStep(tester, l10n.stepIntensiveListening);
    await waitFor(tester, find.text(l10n.retellSkip), '精听简报应提供跳过');
    await tester.tap(find.text(l10n.retellSkip).last);
    await pumpFor(tester, 800);
    expect(current(), SubStageType.blindListen);

    // 4. 底部「继续学习」进入盲听；它是最后一个未处理步骤 → 完成弹窗显示「完成首次学习」
    final continueButton = find.text(l10n.continueLearning);
    await waitFor(tester, continueButton, '底部按钮应为继续学习');
    await tester.tap(continueButton.last);
    await waitFor(tester, find.text(l10n.startPractice), '应弹出盲听段落选择弹窗');
    await pumpFor(tester, 800);
    await tester.tap(find.text(l10n.startPractice).last);
    await pumpFor(tester, 800);
    await finishBlindListen(tester);

    expect(find.text(l10n.completeFirstStudy), findsOneWidget);
    expect(find.text(l10n.continueButton), findsNothing);
    await tester.tap(find.text(l10n.completeFirstStudy));
    await pumpFor(tester, 1200);

    final progress = progressState(container).progressMap[_audioId]!;
    expect(progress.currentStage, LearningStage.review0);
    expect(progress.firstLearnCompletedAt, isNotNull);

    // 5. 首轮复习未到时间：轮次折叠、只提供「立即解锁」，复习步骤卡不展示也就无法点选；
    // 当前任务停在复习首步。
    expect(find.text(l10n.unlockReviewNow), findsOneWidget);
    expect(
      find.text(l10n.stepBlindListening),
      findsOneWidget,
      reason: '只剩首次学习区的盲听卡',
    );
    expect(
      progressState(container).progressMap[_audioId]!.currentSubStage,
      SubStageType.reviewDifficultPractice,
    );

    final logs = flowLogs();
    expect(
      logs,
      containsAllInOrder([
        allOf(
          startsWith('难句跟读入口无难句'),
          contains('intensiveHandled=false'),
          contains('hint=true'),
        ),
        allOf(
          startsWith('跳过子步骤'),
          contains('source=manual'),
          contains('from=firstLearn:listenAndRepeat'),
          contains('to=firstLearn:intensiveListen'),
        ),
        allOf(
          startsWith('跳过子步骤'),
          contains('from=firstLearn:retell'),
          contains('to=firstLearn:intensiveListen'),
        ),
        allOf(
          startsWith('跳过子步骤'),
          contains('from=firstLearn:intensiveListen'),
          contains('to=firstLearn:blindListen'),
          contains('(advancedToNextStage=false)'),
        ),
        allOf(
          startsWith('completeCurrentSubStage'),
          contains('from=firstLearn:blindListen → to=review0:'),
          contains('(advancedToNextStage=true)'),
        ),
      ]),
    );
    // 未解锁复习的步骤卡没有点击入口，不应产生选择日志
    expect(logs.where((m) => m.contains('target=review0')), isEmpty);
  });
}
