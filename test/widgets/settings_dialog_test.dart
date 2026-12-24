/// LoopSettingsContent 组件测试
///
/// 测试循环设置浮层的渲染与交互：两组独立循环（整篇 / 单句）各有主开关，
/// 开启后展开「标签 + 滑条 + 值」单行滑块。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echo_loop/widgets/settings_dialog.dart';
import 'package:echo_loop/models/playback_settings.dart';
import 'package:echo_loop/models/repeat_count_options.dart';
import 'package:echo_loop/providers/settings_provider.dart';

import '../helpers/mock_providers.dart';
import '../helpers/test_app.dart';

/// 承载循环设置内容，把每次变更写回自身状态，模拟播放页的受控用法。
class _LoopSettingsHost extends StatefulWidget {
  const _LoopSettingsHost({required this.initial, required this.hasSentences});

  final PlaybackSettings initial;
  final bool hasSentences;

  @override
  State<_LoopSettingsHost> createState() => _LoopSettingsHostState();
}

class _LoopSettingsHostState extends State<_LoopSettingsHost> {
  late PlaybackSettings settings = widget.initial;

  @override
  Widget build(BuildContext context) => LoopSettingsContent(
    settings: settings,
    hasSentences: widget.hasSentences,
    onChanged: (value) => setState(() => settings = value),
  );
}

/// 渲染循环设置内容；单句循环依赖字幕分句，默认按「有字幕」渲染。
Widget _buildLoopSettings({
  PlaybackSettings settings = const PlaybackSettings(),
  bool hasSentences = true,
}) => createTestApp(
  Align(
    child: _LoopSettingsHost(initial: settings, hasSentences: hasSentences),
  ),
  overrides: dedupeOverrides([
    appSettingsProvider.overrideWith(() => TestAppSettings()),
  ]),
);

void main() {
  group('LoopSettingsContent', () {
    group('渲染', () {
      testWidgets('显示两组循环主开关（无标题）', (tester) async {
        await tester.pumpWidget(_buildLoopSettings());
        await tester.pumpAndSettle();

        // 浮层不再显示「循环设置」标题
        expect(find.text('Loop Settings'), findsNothing);
        expect(find.text('loop entire media'), findsOneWidget);
        expect(find.text('Single-sentence loop'), findsOneWidget);
        expect(find.byType(Switch), findsNWidgets(2));
      });

      testWidgets('两个循环都关时不显示子滑块', (tester) async {
        await tester.pumpWidget(_buildLoopSettings());
        await tester.pumpAndSettle();

        expect(find.byType(Slider), findsNothing);
        expect(find.text('Repeat Count'), findsNothing);
      });

      testWidgets('整篇循环开启时展开重复次数 + 间隔滑块', (tester) async {
        await tester.pumpWidget(
          _buildLoopSettings(
            settings: const PlaybackSettings(loopWhole: true),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(Slider), findsNWidgets(2));
        expect(find.text('Repeat Count'), findsOneWidget);
        // 间隔 label 不带单位；值列英文用「Ns」、次数用「Nx」
        expect(find.text('Interval Duration'), findsOneWidget);
        expect(find.text('3s'), findsWidgets);
        expect(find.text('3x'), findsWidgets);
      });

      testWidgets('循环次数滑块包含 20/30/40/50 和无限位置', (tester) async {
        await tester.pumpWidget(
          _buildLoopSettings(
            settings: const PlaybackSettings(loopWhole: true),
          ),
        );
        await tester.pumpAndSettle();

        final slider = tester.widget<Slider>(find.byType(Slider).first);
        expect(slider.min, 0);
        expect(slider.max, kRepeatCountOptions.length - 1);
        expect(slider.divisions, kRepeatCountOptions.length - 1);
      });

      testWidgets('两组循环同时开启时展开 4 个滑块', (tester) async {
        await tester.pumpWidget(
          _buildLoopSettings(
            settings: const PlaybackSettings(loopWhole: true, loopSentence: true),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(Slider), findsNWidgets(4));
      });

      testWidgets('无限次数显示 ∞ 文案', (tester) async {
        await tester.pumpWidget(
          _buildLoopSettings(
            settings: const PlaybackSettings(loopWhole: true, wholeLoopCount: 0),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('∞'), findsOneWidget);
      });

      testWidgets('收藏 tab 默认展开单句循环 1 次 + 1 秒', (tester) async {
        await tester.pumpWidget(
          _buildLoopSettings(settings: kDefaultBookmarkPlaybackSettings),
        );
        await tester.pumpAndSettle();

        expect(find.byType(Slider), findsNWidgets(2));
        expect(find.text('1x'), findsOneWidget);
        expect(find.text('1s'), findsOneWidget);
      });

      testWidgets('无字幕只显示整篇循环，隐藏单句循环', (tester) async {
        await tester.pumpWidget(
          _buildLoopSettings(hasSentences: false),
        );
        await tester.pumpAndSettle();

        expect(find.text('loop entire media'), findsOneWidget);
        expect(find.text('Single-sentence loop'), findsNothing);
        expect(find.byType(Switch), findsOneWidget);
      });
    });

    group('交互', () {
      testWidgets('切换主开关回传新设置并展开子滑块', (tester) async {
        await tester.pumpWidget(_buildLoopSettings());
        await tester.pumpAndSettle();

        // 点击「整篇循环」主开关
        await tester.tap(find.byType(Switch).first);
        await tester.pumpAndSettle();

        final host = tester.state<_LoopSettingsHostState>(
          find.byType(_LoopSettingsHost),
        );
        expect(host.settings.loopWhole, isTrue);
        expect(host.settings.loopSentence, isFalse);
        expect(find.byType(Slider), findsNWidgets(2));
      });
    });
  });
}
