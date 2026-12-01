/// [ParagraphSentenceListCard] 自动跟随滚动行为测试
///
/// 重点验证到头/尾时不再自动越界回弹（用 ClampingScrollPhysics 硬停）：
/// - 末句贴底、首句贴顶，无大片留白（非居中）；
/// - 自动滚动过程中滚动位置始终落在 [min, max] 区间内（不越界）；
/// - 远距离切句连续滚动，末尾不启动无效动画。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import 'package:echo_loop/models/retell_settings.dart';
import 'package:echo_loop/models/sentence_focus_reason.dart';
import 'package:echo_loop/providers/saved_word_provider.dart';
import 'package:echo_loop/utils/saved_text_index.dart';
import 'package:echo_loop/widgets/common/masked_sentence_tile.dart';
import 'package:echo_loop/widgets/common/paragraph_sentence_list_card.dart';

import '../../helpers/shared/test_fixtures.dart';
import '../../helpers/mock_providers.dart';

void main() {
  group('ParagraphSentenceListCard 自动跟随', () {
    const sentenceCount = 24;

    // 在固定高度容器内构建列表，强制内容溢出以产生滚动空间。
    Widget buildHost({
      required int playingIndex,
      bool directInitialPositioning = false,
      bool multiline = false,
      bool focusActive = true,
      int? focusRequestRevision,
      SentenceFocusReason? focusReason,
      int focusRestoreRevision = 0,
      bool isPlaying = true,
      Duration autoFocusResumeDelay = const Duration(milliseconds: 300),
    }) {
      // MaskedSentenceTile 监听收藏索引 provider，需要 ProviderScope；
      // 收藏标记与滚动行为无关，固定为空索引。
      return ProviderScope(
        overrides: dedupeOverrides([
          savedTextIndexProvider.overrideWithValue(
            const SavedTextIndex.empty(),
          ),
        ]),
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                height: 220,
                child: ParagraphSentenceListCard(
                  sentences: createTestSentences(count: sentenceCount)
                      .map(
                        (sentence) => multiline && sentence.index.isEven
                            ? sentence.copyWith(
                                text: List.filled(
                                  35,
                                  'long sentence',
                                ).join(' '),
                              )
                            : sentence,
                      )
                      .toList(),
                  displayMode: RetellDisplayMode.showAll,
                  keywordMap: const {},
                  playingSentenceIndex: playingIndex,
                  autoFocusEnabled: true,
                  focusActive: focusActive,
                  focusRequestRevision: focusRequestRevision,
                  focusReason: focusReason,
                  focusRestoreRevision: focusRestoreRevision,
                  directInitialPositioning: directInitialPositioning,
                  isPlaying: isPlaying,
                  autoFocusResumeDelay: autoFocusResumeDelay,
                ),
              ),
            ),
          ),
        ),
      );
    }

    // 列表视口矩形。
    Rect viewportRect(WidgetTester tester) =>
        tester.getRect(find.byType(ScrollablePositionedList));

    // 指定句子对应的 tile 矩形（须在屏内已构建）。
    Rect tileRect(WidgetTester tester, int sentenceIndex) {
      final finder = find.byWidgetPredicate(
        (w) => w is MaskedSentenceTile && w.sentence.index == sentenceIndex,
      );
      expect(finder, findsOneWidget, reason: '第 $sentenceIndex 句应已渲染在屏内');
      return tester.getRect(finder);
    }

    // 边界容差：内边距(8) + 分隔线 + 行高取整。
    const edgeTol = 24.0;

    testWidgets('远距离切句沿原位置滚动，首帧不跳到目标顶部', (tester) async {
      await tester.pumpWidget(
        buildHost(
          playingIndex: 5,
          directInitialPositioning: true,
          focusRequestRevision: 1,
        ),
      );
      await tester.pumpAndSettle();
      final before = tileRect(tester, 5);
      await tester.pumpWidget(
        buildHost(
          playingIndex: 18,
          directInitialPositioning: true,
          focusRequestRevision: 2,
          focusReason: SentenceFocusReason.navigation,
        ),
      );
      await tester.pump();
      expect(
        tileRect(tester, 5).top,
        closeTo(before.top, 1),
        reason: '动画开始前必须保留原位置，不能先跳到目标句',
      );
      await tester.pump(const Duration(milliseconds: 16));
      expect(tileRect(tester, 5).top, greaterThan(before.top - 100));
      await tester.pumpAndSettle();
      final list = viewportRect(tester);
      expect(
        tileRect(tester, 18).top,
        closeTo(list.top + list.height * 0.4, 3),
      );
    });

    testWidgets('不同高度句子向上远距离定位也连续滚动', (tester) async {
      await tester.pumpWidget(
        buildHost(
          playingIndex: 18,
          multiline: true,
          directInitialPositioning: true,
          focusRequestRevision: 1,
        ),
      );
      await tester.pumpAndSettle();
      final before = tileRect(tester, 18).top;
      await tester.pumpWidget(
        buildHost(
          playingIndex: 5,
          multiline: true,
          directInitialPositioning: true,
          focusRequestRevision: 2,
          focusReason: SentenceFocusReason.navigation,
        ),
      );
      await tester.pump();
      expect(tileRect(tester, 18).top, closeTo(before, 1));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tileRect(tester, 18).top, lessThan(before + 100));
      await tester.pumpAndSettle();
      final list = viewportRect(tester);
      expect(tileRect(tester, 5).top, closeTo(list.top + list.height * 0.4, 3));
    });

    testWidgets('直接定位后播放到末尾，最后两句切换不再推动列表', (tester) async {
      await tester.pumpWidget(
        buildHost(
          playingIndex: 5,
          directInitialPositioning: true,
          focusRequestRevision: 1,
        ),
      );
      await tester.pumpAndSettle();
      for (var index = 6; index < sentenceCount - 1; index++) {
        await tester.pumpWidget(
          buildHost(
            playingIndex: index,
            directInitialPositioning: true,
            focusRequestRevision: index,
            focusReason: SentenceFocusReason.playback,
          ),
        );
        await tester.pumpAndSettle();
      }
      final before = tileRect(tester, sentenceCount - 1);
      await tester.pumpWidget(
        buildHost(
          playingIndex: sentenceCount - 1,
          directInitialPositioning: true,
          focusRequestRevision: 2,
          focusReason: SentenceFocusReason.playback,
        ),
      );
      expect(
        tester
            .stateList<ScrollableState>(find.byType(Scrollable))
            .every((state) => !state.position.isScrollingNotifier.value),
        isTrue,
        reason: '已经到达底部时不应再启动滚动动画',
      );
      for (var frame = 0; frame < 24; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          tileRect(tester, sentenceCount - 1).bottom,
          closeTo(before.bottom, 1),
          reason: '已经贴底时不得继续滚动',
        );
      }
      await tester.pumpAndSettle();
    });

    testWidgets('末句：贴底停住，不居中留白', (tester) async {
      await tester.pumpWidget(buildHost(playingIndex: sentenceCount - 1));
      await tester.pumpAndSettle();

      final list = viewportRect(tester);
      final last = tileRect(tester, sentenceCount - 1);
      // 末句底边贴近视口底边（而非居中：居中时底边会落在视口中部）。
      expect(
        last.bottom,
        closeTo(list.bottom, edgeTol),
        reason: '最后一句应贴底，下方无大片留白',
      );
      expect(last.bottom, lessThanOrEqualTo(list.bottom + 1));
    });

    testWidgets('首句：贴顶停住', (tester) async {
      // 先定位到末句，再切回首句，制造一次向上的自动跟随。
      await tester.pumpWidget(buildHost(playingIndex: sentenceCount - 1));
      await tester.pumpAndSettle();
      await tester.pumpWidget(buildHost(playingIndex: 0));
      await tester.pumpAndSettle();

      final list = viewportRect(tester);
      final first = tileRect(tester, 0);
      expect(first.top, closeTo(list.top, edgeTol), reason: '第一句应贴顶，上方无留白');
      expect(first.top, greaterThanOrEqualTo(list.top - 1));
    });

    testWidgets('首次进入恢复进度：中部句居中，不卡在顶部', (tester) async {
      // 直接以中部句进入（模拟恢复进度），目标句首帧未渲染。
      const restored = sentenceCount ~/ 2;
      await tester.pumpWidget(buildHost(playingIndex: restored));
      await tester.pumpAndSettle();

      final list = viewportRect(tester);
      final tile = tileRect(tester, restored);
      final viewportCenter = list.center.dy;
      final tileCenter = tile.center.dy;
      // 中部句应落在视口中段，而非贴顶。
      expect(tile.top, greaterThan(list.top + 24), reason: '恢复进度的中部句不应贴在顶部');
      expect(
        (tileCenter - viewportCenter).abs(),
        lessThan(list.height / 2),
        reason: '中部句中心应靠近视口中心',
      );
    });

    testWidgets('初次定位：居中完成前隐藏、完成后淡入且已居中（无可见滚动）', (tester) async {
      // 初次定位（首次进入 / 切 Tab）应在「列表不可见」时把目标句滚到中部，
      // 用户看不到从顶部到中部的滚动；完成后才淡入显示，等同「直接显示在中间」。
      const restored = sentenceCount ~/ 2;
      await tester.pumpWidget(buildHost(playingIndex: restored));

      double opacity() => tester
          .widget<AnimatedOpacity>(find.byKey(kParagraphListInitialFocusKey))
          .opacity;

      // 居中完成前列表隐藏（滚动过程不可见）。
      await tester.pump();
      expect(opacity(), 0, reason: '居中完成前列表应隐藏，滚动过程不可见');

      // 完成并淡入后：可见且目标句紧贴视口中心、不贴顶。
      await tester.pumpAndSettle();
      expect(opacity(), 1, reason: '居中完成后列表应淡入可见');
      final list = viewportRect(tester);
      final tile = tileRect(tester, restored);
      expect(tile.top, greaterThan(list.top + 24), reason: '中部句应居中而非贴顶');
      expect(
        (tile.center.dy - list.center.dy).abs(),
        lessThan(24),
        reason: '中部句中心应紧贴视口中心',
      );
    });

    testWidgets('直接初始定位：首帧已按 0.4 顶边锚点显示中间句', (tester) async {
      const selectedIndex = sentenceCount ~/ 2;
      await tester.pumpWidget(
        buildHost(playingIndex: selectedIndex, directInitialPositioning: true),
      );
      expect(
        tester
            .widget<Opacity>(find.byKey(kParagraphListInitialFocusKey))
            .opacity,
        0,
        reason: '定位完成前列表应保持不可见',
      );
      await tester.pumpAndSettle();

      final list = viewportRect(tester);
      final selected = tileRect(tester, selectedIndex);
      expect(
        selected.top,
        closeTo(list.top + list.height * 0.4, 3),
        reason: '直接定位应在首次绘制时将目标句顶边放在视口约 40% 处',
      );
      expect(
        tester
            .widget<Opacity>(find.byKey(kParagraphListInitialFocusKey))
            .opacity,
        1,
        reason: '定位完成后应瞬时显示，不经过淡入动画',
      );
    });

    testWidgets('直接初始定位：靠近开头时自然贴顶', (tester) async {
      await tester.pumpWidget(
        buildHost(playingIndex: 1, directInitialPositioning: true),
      );
      await tester.pumpAndSettle();

      final list = viewportRect(tester);
      final first = tileRect(tester, 0);
      expect(first.top, closeTo(list.top, edgeTol));
      expect(first.top, greaterThanOrEqualTo(list.top - 1));
    });

    testWidgets('直接初始定位：靠近结尾时自然贴底', (tester) async {
      await tester.pumpWidget(
        buildHost(
          playingIndex: sentenceCount - 2,
          directInitialPositioning: true,
        ),
      );
      await tester.pumpAndSettle();

      final list = viewportRect(tester);
      final last = tileRect(tester, sentenceCount - 1);
      expect(last.bottom, closeTo(list.bottom, edgeTol));
      expect(last.bottom, lessThanOrEqualTo(list.bottom + 1));
    });

    testWidgets('播放中自动跟随：目标句移动到 0.4 锚点', (tester) async {
      const initialIndex = 5;
      const selectedIndex = 6;
      await tester.pumpWidget(
        buildHost(
          playingIndex: initialIndex,
          directInitialPositioning: true,
          focusRequestRevision: 1,
          focusReason: SentenceFocusReason.immediate,
        ),
      );
      await tester.pumpAndSettle();

      // 自然播放推进时使用短动画，随后落在与首次定位相同的 0.4 锚点。
      await tester.pumpWidget(
        buildHost(
          playingIndex: selectedIndex,
          directInitialPositioning: true,
          focusRequestRevision: 2,
          focusReason: SentenceFocusReason.playback,
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      final listDuringAnimation = viewportRect(tester);
      final selectedDuringAnimation = tileRect(tester, selectedIndex);
      expect(
        selectedDuringAnimation.top,
        isNot(
          closeTo(
            listDuringAnimation.top + listDuringAnimation.height * 0.4,
            3,
          ),
        ),
        reason: '播放中自动聚焦应保留短动画过程',
      );
      await tester.pumpAndSettle();

      final list = viewportRect(tester);
      final selected = tileRect(tester, selectedIndex);
      expect(
        selected.top,
        closeTo(list.top + list.height * 0.4, 3),
        reason: '播放中自动跟随应与首次定位使用相同的 0.4 顶边锚点',
      );
    });

    testWidgets('列表不活动时忽略播放变化，重新活动后立即定位最新句', (tester) async {
      await tester.pumpWidget(
        buildHost(
          playingIndex: 5,
          directInitialPositioning: true,
          focusRequestRevision: 1,
          focusReason: SentenceFocusReason.immediate,
        ),
      );
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        buildHost(
          playingIndex: 9,
          directInitialPositioning: true,
          focusActive: false,
          focusRequestRevision: 2,
          focusReason: SentenceFocusReason.playback,
        ),
      );
      final list = viewportRect(tester);
      final oldTile = tileRect(tester, 5);
      expect(oldTile.top, closeTo(list.top + list.height * 0.4, 3));

      await tester.pumpWidget(
        buildHost(
          playingIndex: 9,
          directInitialPositioning: true,
          focusActive: true,
          focusRequestRevision: 2,
          focusReason: SentenceFocusReason.playback,
          focusRestoreRevision: 1,
        ),
      );
      expect(
        tester
            .widget<Opacity>(find.byKey(kParagraphListInitialFocusKey))
            .opacity,
        1,
        reason: '列表恢复定位时保持可见',
      );
      await tester.pumpAndSettle();

      final restoredList = viewportRect(tester);
      final latestTile = tileRect(tester, 9);
      expect(
        latestTile.top,
        closeTo(restoredList.top + restoredList.height * 0.4, 3),
      );
    });

    testWidgets('显式切句时列表保持可见并平滑聚焦', (tester) async {
      await tester.pumpWidget(
        buildHost(
          playingIndex: 5,
          directInitialPositioning: true,
          focusRequestRevision: 1,
          focusReason: SentenceFocusReason.immediate,
        ),
      );
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        buildHost(
          playingIndex: 6,
          directInitialPositioning: true,
          focusRequestRevision: 2,
          focusReason: SentenceFocusReason.navigation,
        ),
      );
      expect(
        tester
            .widget<Opacity>(find.byKey(kParagraphListInitialFocusKey))
            .opacity,
        1,
        reason: '切句时不应先隐藏字幕列表',
      );
      await tester.pump(const Duration(milliseconds: 100));
      final list = viewportRect(tester);
      final selected = tileRect(tester, 6);
      expect(selected.top, isNot(closeTo(list.top + list.height * 0.4, 3)));

      await tester.pumpAndSettle();
      final settledList = viewportRect(tester);
      expect(
        tileRect(tester, 6).top,
        closeTo(settledList.top + settledList.height * 0.4, 3),
      );
    });

    testWidgets('进度 seek 平滑定位且列表保持可见', (tester) async {
      await tester.pumpWidget(
        buildHost(
          playingIndex: 5,
          directInitialPositioning: true,
          focusRequestRevision: 1,
          focusReason: SentenceFocusReason.immediate,
        ),
      );
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        buildHost(
          playingIndex: 14,
          directInitialPositioning: true,
          focusRequestRevision: 2,
          focusReason: SentenceFocusReason.navigation,
        ),
      );
      expect(
        tester
            .widget<Opacity>(find.byKey(kParagraphListInitialFocusKey))
            .opacity,
        1,
        reason: 'seek 后保持列表可见，平滑滚动到目标句',
      );
      await tester.pumpAndSettle();

      final list = viewportRect(tester);
      expect(
        tileRect(tester, 14).top,
        closeTo(list.top + list.height * 0.4, 3),
      );
    });

    testWidgets('播放焦点远距离滚动到末句时自然贴底', (tester) async {
      await tester.pumpWidget(
        buildHost(
          playingIndex: 0,
          directInitialPositioning: true,
          focusRequestRevision: 1,
          focusReason: SentenceFocusReason.immediate,
        ),
      );
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        buildHost(
          playingIndex: sentenceCount - 1,
          directInitialPositioning: true,
          focusRequestRevision: 2,
          focusReason: SentenceFocusReason.playback,
        ),
      );
      await tester.pumpAndSettle();
      final list = viewportRect(tester);
      final last = tileRect(tester, sentenceCount - 1);
      expect(
        last.bottom,
        closeTo(list.bottom, edgeTol),
        reason: '远距离滚动到末句后应自然贴底',
      );
    });

    testWidgets('自动跟随到末句过程中：滚动位置始终不越界（防回弹回归）', (tester) async {
      await tester.pumpWidget(buildHost(playingIndex: 0));
      await tester.pumpAndSettle();

      // 触发到末句的自动跟随，逐帧推进动画。ClampingScrollPhysics 下任一可滚动
      // 列表的位置都不应越过自身 [min, max]；越界即说明发生了回弹。
      await tester.pumpWidget(buildHost(playingIndex: sentenceCount - 1));
      const eps = 0.5;
      var checkedFrames = 0;
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final positions = tester
            .stateList<ScrollableState>(find.byType(Scrollable))
            .map((s) => s.position)
            .where((p) => p.hasContentDimensions);
        for (final pos in positions) {
          expect(
            pos.pixels,
            greaterThanOrEqualTo(pos.minScrollExtent - eps),
            reason: '第 $i 帧越过了顶部边界（出现回弹）',
          );
          expect(
            pos.pixels,
            lessThanOrEqualTo(pos.maxScrollExtent + eps),
            reason: '第 $i 帧越过了底部边界（出现回弹）',
          );
          checkedFrames++;
        }
      }
      expect(checkedFrames, greaterThan(0), reason: '应至少检查到若干帧的滚动位置');
      await tester.pumpAndSettle();
    });

    group('播放状态门控', () {
      // 初始定位到第 12 句（远离边界，留出可滚动空间），随后手动上滑一小段。
      const dragOffset = Offset(0, -60);

      Future<void> pumpPausedAtSentence12(WidgetTester tester) async {
        await tester.pumpWidget(
          buildHost(
            playingIndex: 12,
            directInitialPositioning: true,
            focusRequestRevision: 1,
            focusReason: SentenceFocusReason.immediate,
            isPlaying: false,
          ),
        );
        await tester.pumpAndSettle();
      }

      testWidgets('暂停时手动滚动松手后，恢复计时器不把列表拉回当前句', (tester) async {
        await pumpPausedAtSentence12(tester);
        await tester.drag(find.byType(ScrollablePositionedList), dragOffset);
        await tester.pump();
        final draggedTop = tileRect(tester, 12).top;
        // DEBUG

        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(
          tileRect(tester, 12).top,
          closeTo(draggedTop, 1),
          reason: '暂停时用户滚动后的恢复计时器不应移动列表',
        );
      });

      testWidgets('播放中手动滚动松手后，恢复计时器仍拉回当前句', (tester) async {
        await tester.pumpWidget(
          buildHost(
            playingIndex: 12,
            directInitialPositioning: true,
            focusRequestRevision: 1,
            focusReason: SentenceFocusReason.immediate,
          ),
        );
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ScrollablePositionedList), dragOffset);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        final list = viewportRect(tester);
        expect(
          tileRect(tester, 12).top,
          closeTo(list.top + list.height * 0.4, 3),
          reason: '播放中保留原有的滚动后恢复跟随',
        );
      });

      testWidgets('暂停时点击句子仍平滑定位到新句', (tester) async {
        await pumpPausedAtSentence12(tester);
        await tester.pumpWidget(
          buildHost(
            playingIndex: 18,
            directInitialPositioning: true,
            focusRequestRevision: 2,
            focusReason: SentenceFocusReason.navigation,
            isPlaying: false,
          ),
        );
        await tester.pumpAndSettle();

        final list = viewportRect(tester);
        expect(
          tileRect(tester, 18).top,
          closeTo(list.top + list.height * 0.4, 3),
          reason: '显式切句不受播放门控影响',
        );
      });

      testWidgets('暂停时滚动后开始播放，列表回到当前句', (tester) async {
        await pumpPausedAtSentence12(tester);
        await tester.drag(find.byType(ScrollablePositionedList), dragOffset);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(
          tileRect(tester, 12).top,
          isNot(
            closeTo(
              viewportRect(tester).top + viewportRect(tester).height * 0.4,
              3,
            ),
          ),
        );

        await tester.pumpWidget(
          buildHost(
            playingIndex: 12,
            directInitialPositioning: true,
            focusRequestRevision: 1,
            focusReason: SentenceFocusReason.immediate,
            isPlaying: true,
          ),
        );
        await tester.pumpAndSettle();

        final list = viewportRect(tester);
        expect(
          tileRect(tester, 12).top,
          closeTo(list.top + list.height * 0.4, 3),
          reason: '开始播放后应恢复自动跟随',
        );
      });

      // 列表项到 0.4 锚点的距离（像素）。平滑定位时距离只会单调变小；瞬时跳动会让它先变大。
      double anchorDistance(WidgetTester tester, int sentenceIndex) {
        final list = viewportRect(tester);
        return (tileRect(tester, sentenceIndex).top -
                (list.top + list.height * 0.4))
            .abs();
      }

      // 平滑定位的每帧位移远小于总距离（easeOutCubic 首帧约占 17%）；瞬时跳动会一帧走完全程。
      void expectSmoothApproach(List<double> distances, double totalDistance) {
        expect(totalDistance, greaterThan(20), reason: '测试前提：列表起始位置应明显偏离锚点');
        for (var i = 1; i < distances.length; i += 1) {
          final step = distances[i - 1] - distances[i];
          expect(
            step,
            lessThanOrEqualTo(totalDistance * 0.4 + 1),
            reason: '第 $i 帧一次性移动了 ' + step.toStringAsFixed(1) + 'px，列表发生了跳动',
          );
          expect(
            distances[i],
            lessThanOrEqualTo(distances[i - 1] + 1),
            reason: '第 $i 帧距锚点变远，列表发生了回弹',
          );
        }
      }

      testWidgets('开始播放后平滑回到当前句，不经过顶边中间帧', (tester) async {
        await pumpPausedAtSentence12(tester);
        await tester.drag(find.byType(ScrollablePositionedList), dragOffset);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        final totalDistance = anchorDistance(tester, 12);
        final distances = <double>[totalDistance];
        await tester.pumpWidget(
          buildHost(
            playingIndex: 12,
            directInitialPositioning: true,
            focusRequestRevision: 1,
            focusReason: SentenceFocusReason.immediate,
            isPlaying: true,
          ),
        );
        for (var frame = 0; frame < 20; frame += 1) {
          await tester.pump(const Duration(milliseconds: 16));
          distances.add(anchorDistance(tester, 12));
        }
        expectSmoothApproach(distances, totalDistance);

        await tester.pumpAndSettle();
        final list = viewportRect(tester);
        expect(
          tileRect(tester, 12).top,
          closeTo(list.top + list.height * 0.4, 3),
          reason: '动画结束后应停在 0.4 锚点',
        );
      });

      testWidgets('点击可见句后恢复播放：选句的平滑滚动不被暂停恢复打断', (tester) async {
        await tester.pumpWidget(
          buildHost(
            playingIndex: 12,
            directInitialPositioning: true,
            focusRequestRevision: 1,
            focusReason: SentenceFocusReason.immediate,
          ),
        );
        await tester.pumpAndSettle();

        final totalDistance = anchorDistance(tester, 13);

        // 复现一次点击：选句（播放中）→ 对齐时暂停 → 后端恢复播放。
        await tester.pumpWidget(
          buildHost(
            playingIndex: 13,
            directInitialPositioning: true,
            focusRequestRevision: 2,
            focusReason: SentenceFocusReason.navigation,
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pumpWidget(
          buildHost(
            playingIndex: 13,
            directInitialPositioning: true,
            focusRequestRevision: 2,
            focusReason: SentenceFocusReason.navigation,
            isPlaying: false,
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));

        final distances = <double>[anchorDistance(tester, 13)];
        await tester.pumpWidget(
          buildHost(
            playingIndex: 13,
            directInitialPositioning: true,
            focusRequestRevision: 2,
            focusReason: SentenceFocusReason.navigation,
          ),
        );
        for (var frame = 0; frame < 20; frame += 1) {
          await tester.pump(const Duration(milliseconds: 16));
          distances.add(anchorDistance(tester, 13));
        }
        expectSmoothApproach(distances, totalDistance);

        await tester.pumpAndSettle();
        final list = viewportRect(tester);
        expect(
          tileRect(tester, 13).top,
          closeTo(list.top + list.height * 0.4, 3),
          reason: '动画结束后应停在 0.4 锚点',
        );
      });
    });
  });
}
