/// 遮盖句子 Tile
///
/// 段落内单个句子的显示组件，支持多种渲染模式：
/// - 按 displayMode 显示关键词/全部显示/全部隐藏（listening 和 retelling 通用）
/// - listening 阶段当前播放句高亮
///
/// 每个词独立渲染（Wrap 子元素数量恒定，切换模式时布局不跳动），
/// 连续遮盖词通过溢出绘制桥接色块实现视觉连续。
///
/// 已收藏的单词/词组/意群在**可见**词上渲染橙色点状下划线（与
/// [SelectableSentenceText] 同一套匹配逻辑与视觉语言）；遮盖词不渲染
/// 下划线，避免给遮盖块泄漏词长之外的额外信息。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../models/retell_settings.dart';
import '../../models/sentence.dart';
import '../../models/word_highlight_binding.dart';
import '../../providers/subtitle_text_prefs_provider.dart';
import '../../providers/saved_word_provider.dart';
import '../../theme/app_theme.dart';
import '../../utils/keyword_extraction.dart';
import '../../utils/text_normalize.dart';
import '../guide_flow.dart';
import '../practice/sentence_word_selection.dart';
import '../practice/transcript_visibility_mask.dart';
import 'word_highlight_builder.dart';
import 'sentence_action_icons.dart';

/// 句子讲解按钮 key 前缀（供 widget test 精准点击，避免点到文本本身）。
@visibleForTesting
const String kMaskedSentenceExplanationHitAreaKeyPrefix =
    'masked-sentence-explanation-hit-area';

/// 句子主体点击区 key 前缀（供 widget test 精准点击，避免受内部文本布局影响）。
@visibleForTesting
const String kMaskedSentenceBodyHitAreaKeyPrefix =
    'masked-sentence-body-hit-area';

/// 句子收藏按钮 key 前缀（供 widget test 精准点击右侧收藏热区）。
@visibleForTesting
const String kMaskedSentenceBookmarkHitAreaKeyPrefix =
    'masked-sentence-bookmark-hit-area';

/// Wrap 子元素间距（px）— 模拟自然空格宽度
const _wordSpacing = 4.0;

/// 遮盖句子 Tile
///
/// 三个独立点击区：
/// - **讲解区**（左侧 32dp 宽，撑满 tile 全高）：`onDetailTap`，点击进入句子讲解页。
/// - **主体区**（中间 Expanded）：`onPlayFromTap`，点击从该句开始播放。
/// - **收藏区**（右侧独立按钮）：`onBookmarkTap`，直接收藏/取消收藏。
class MaskedSentenceTile extends ConsumerWidget {
  /// 句子数据
  final Sentence sentence;

  /// 文本显示模式
  final RetellDisplayMode displayMode;

  /// 该句的关键词词索引集合
  final Set<int> keywordIndices;

  /// 是否为当前播放中的句子
  final bool isPlayingSentence;

  /// 当前句子的原音时间轴；遮盖模式仍不会透露被遮住的词。
  final WordHighlightBinding? wordHighlightBinding;

  /// 是否已收藏
  final bool isBookmarked;

  /// 点击句子主体回调：从该句开始播放
  final VoidCallback? onPlayFromTap;

  /// 长按或右键主体区时请求整句菜单，参数为触发点的全局坐标。
  final ValueChanged<Offset>? onContextMenuRequested;

  /// 点击左侧讲解按钮回调：进入句子讲解页
  final VoidCallback? onDetailTap;

  /// 点击右侧收藏按钮回调：直接切换收藏状态
  final VoidCallback? onBookmarkTap;

  /// 新手引导：讲解按钮 GuideStep（非空时包 GuideTarget 高亮左侧讲解按钮）
  final GuideStep? explanationAreaGuideStep;

  /// 新手引导：主体区 GuideStep（非空时包 GuideTarget 高亮可播放文本区）
  final GuideStep? bodyAreaGuideStep;

  /// 替换原文正文的构建器（如复述「看译文」时的译文），参数为正文样式。
  ///
  /// 非空时不渲染原文、遮盖与逐词高亮，点击/收藏/讲解等交互保持不变。
  final Widget Function(TextStyle textStyle)? replacementTextBuilder;

  /// 正文下方的附加文本构建器（如复述「看译文」原文档时的弱化译文），参数为正文样式。
  ///
  /// 与正文同在主体点击区内，点击仍从该句播放；附加文本自身可拦截点击（如订阅入口）。
  /// 返回 null 时不显示附加文本（如仅收藏句显示译文）。
  final Widget? Function(TextStyle textStyle)? secondaryTextBuilder;

  const MaskedSentenceTile({
    super.key,
    required this.sentence,
    required this.displayMode,
    required this.keywordIndices,
    required this.isPlayingSentence,
    this.wordHighlightBinding,
    this.isBookmarked = false,
    this.onPlayFromTap,
    this.onContextMenuRequested,
    this.onDetailTap,
    this.onBookmarkTap,
    this.explanationAreaGuideStep,
    this.bodyAreaGuideStep,
    this.replacementTextBuilder,
    this.secondaryTextBuilder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    // 收藏索引流式监听：加载中/降级（测试环境无 DB）时为空索引 = 无标记
    final savedSegments = savedWordSegments(
      sentence.text,
      ref.watch(savedTextIndexProvider),
    );
    // 字幕正文样式：主题正文 + 用户的学习内容字号/字体偏好（每句只算一次）
    final textStyle = ref
        .watch(subtitleTextPrefsProvider)
        .applyTo(
          theme.textTheme.bodyLarge?.copyWith(
                height: subtitleBodyLineHeight,
                letterSpacing: 0,
              ) ??
              const TextStyle(),
        );
    final words = tokenize(sentence.text);
    final binding = wordHighlightBinding;
    final replacementTextBuilder = this.replacementTextBuilder;
    final Widget primaryText = replacementTextBuilder != null
        ? replacementTextBuilder(textStyle)
        : binding == null
        ? _buildMaskedText(theme, textStyle, words, savedSegments, null)
        : WordHighlightBuilder(
            text: sentence.text,
            binding: binding,
            builder: (context, activeWordIndex) => _buildMaskedText(
              theme,
              textStyle,
              words,
              savedSegments,
              activeWordIndex,
            ),
          );
    // 原文未完整显示时译文一起遮蔽而不是移除，切换时列表高度不变。
    final secondary = secondaryTextBuilder?.call(textStyle);
    final isSecondaryVisible = displayMode == RetellDisplayMode.showAll;
    final secondaryText = secondary == null
        ? null
        : TranscriptVisibilityMask(
            showTranscript: isSecondaryVisible,
            child: IgnorePointer(
              ignoring: !isSecondaryVisible,
              child: secondary,
            ),
          );
    final Widget sentenceText = secondaryText == null
        ? primaryText
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [primaryText, const SizedBox(height: 4), secondaryText],
          );

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      decoration: BoxDecoration(
        color: isPlayingSentence
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.3)
            : null,
        border: Border(
          left: BorderSide(
            color: isPlayingSentence
                ? theme.colorScheme.primary
                : Colors.transparent,
            width: 3,
          ),
        ),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _wrapWithGuide(
              explanationAreaGuideStep,
              _SentenceExplanationHitArea(
                key: ValueKey(
                  '$kMaskedSentenceExplanationHitAreaKeyPrefix-${sentence.index}',
                ),
                theme: theme,
                label:
                    AppLocalizations.of(context)?.viewSentenceExplanation ??
                    'View sentence explanation',
                onTap: onDetailTap,
              ),
            ),
            Expanded(
              child: _wrapWithGuide(
                bodyAreaGuideStep,
                Semantics(
                  identifier: 'sentence-body-${sentence.index}',
                  child: _SentenceBodyHitArea(
                    key: ValueKey(
                      '$kMaskedSentenceBodyHitAreaKeyPrefix-${sentence.index}',
                    ),
                    theme: theme,
                    onTap: onPlayFromTap,
                    onContextMenuRequested: onContextMenuRequested,
                    child: sentenceText,
                  ),
                ),
              ),
            ),
            _SentenceBookmarkHitArea(
              key: ValueKey(
                '$kMaskedSentenceBookmarkHitAreaKeyPrefix-${sentence.index}',
              ),
              theme: theme,
              isBookmarked: isBookmarked,
              onTap: onBookmarkTap,
            ),
          ],
        ),
      ),
    );
  }

  Widget _wrapWithGuide(GuideStep? step, Widget child) =>
      step == null ? child : GuideTarget(step: step, child: child);

  /// 构建遮盖文本
  Widget _buildMaskedText(
    ThemeData theme,
    TextStyle textStyle,
    List<String> words,
    Map<int, List<(int, int, bool)>> savedSegments,
    int? activeWordIndex,
  ) {
    if (words.isEmpty) return const SizedBox.shrink();

    // 按显示模式渲染（listening 和 retelling 阶段统一逻辑）
    final shouldMask = switch (displayMode) {
      RetellDisplayMode.keywordsOnly => (int idx) => !keywordIndices.contains(
        idx,
      ),
      RetellDisplayMode.showAll => (int idx) => false,
      RetellDisplayMode.hideAll => (int idx) => true,
    };

    return Wrap(
      spacing: _wordSpacing,
      runSpacing: 2,
      children: _buildWordWidgets(
        words,
        shouldMask,
        theme,
        textStyle,
        savedSegments,
        activeWordIndex,
      ),
    );
  }

  /// 构建独立词组件列表
  ///
  /// 每个词独立渲染，保证所有模式下 Wrap children 数量一致。
  /// 连续遮盖词通过溢出绘制桥接色块实现视觉连续。
  List<Widget> _buildWordWidgets(
    List<String> words,
    bool Function(int index) shouldMask,
    ThemeData theme,
    TextStyle textStyle,
    Map<int, List<(int, int, bool)>> savedSegments,
    int? activeWordIndex,
  ) {
    var playbackWordIndex = 0;
    final blocks = <Widget>[];
    for (var i = 0; i < words.length; i++) {
      final isWord = normalizeWord(words[i]).isNotEmpty;
      blocks.add(
        _WordBlock(
          text: words[i],
          isMasked: shouldMask(i),
          isActiveWord: isWord && playbackWordIndex == activeWordIndex,
          isPrevMasked: i > 0 && shouldMask(i) && shouldMask(i - 1),
          isNextMasked:
              i < words.length - 1 && shouldMask(i) && shouldMask(i + 1),
          savedSegments: savedSegments[i],
          theme: theme,
          textStyle: textStyle,
        ),
      );
      if (isWord) playbackWordIndex++;
    }
    return blocks;
  }
}

/// 左侧讲解按钮。
///
/// 固定 32dp 宽，给正文释放更多横向空间；热区随 tile 全高撑开。
class _SentenceExplanationHitArea extends StatelessWidget {
  final VoidCallback? onTap;
  final ThemeData theme;
  final String label;

  const _SentenceExplanationHitArea({
    super.key,
    required this.theme,
    required this.label,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final inner = SizedBox(
      width: 32,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s),
        child: Center(child: const SentenceExplanationIcon()),
      ),
    );

    return Semantics(
      button: onTap != null,
      label: label,
      child: Tooltip(
        message: label,
        child: onTap == null
            ? inner
            : Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onTap,
                  // 背景在外层 AnimatedContainer 上，splash 会被遮挡，仅用 highlight 反馈
                  splashColor: Colors.transparent,
                  highlightColor: theme.colorScheme.primary.withValues(
                    alpha: 0.12,
                  ),
                  child: inner,
                ),
              ),
      ),
    );
  }
}

/// 主体点击区（文本）
///
/// 撑满剩余宽度，撑满 tile 全高。点击从该句开始播放。
class _SentenceBodyHitArea extends StatelessWidget {
  final ThemeData theme;
  final VoidCallback? onTap;
  final ValueChanged<Offset>? onContextMenuRequested;
  final Widget child;

  const _SentenceBodyHitArea({
    super.key,
    required this.theme,
    required this.child,
    this.onTap,
    this.onContextMenuRequested,
  });

  @override
  Widget build(BuildContext context) {
    final inner = Padding(
      padding: const EdgeInsets.only(
        left: AppSpacing.xs,
        right: AppSpacing.s,
        top: AppSpacing.s,
        bottom: AppSpacing.s,
      ),
      child: child,
    );

    final requestMenu = onContextMenuRequested;
    if (onTap == null && requestMenu == null) return inner;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPressStart: requestMenu == null
          ? null
          : (details) => requestMenu(details.globalPosition),
      onSecondaryTapDown: requestMenu == null
          ? null
          : (details) => requestMenu(details.globalPosition),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          splashColor: Colors.transparent,
          highlightColor: theme.colorScheme.primary.withValues(alpha: 0.08),
          child: inner,
        ),
      ),
    );
  }
}

/// 收藏按钮点击区
///
/// 视觉上收窄为句子右侧的轻量标记，不与句子文本竞争注意力；
/// 交互上仍保持独立热区，避免和中间文本进讲解混在一起。
class _SentenceBookmarkHitArea extends StatelessWidget {
  final ThemeData theme;
  final bool isBookmarked;
  final VoidCallback? onTap;

  const _SentenceBookmarkHitArea({
    super.key,
    required this.theme,
    required this.isBookmarked,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final semanticLabel = isBookmarked
        ? (l10n?.intensiveListenMarkedDifficult ?? 'Marked difficult')
        : (l10n?.intensiveListenNotDifficult ?? 'Not marked difficult');

    final inner = SizedBox(
      width: 32,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s),
        child: Center(
          child: SentenceBookmarkIcon(
            isBookmarked: isBookmarked,
            size: 14,
            unsavedColor: theme.colorScheme.onSurfaceVariant.withValues(
              alpha: 0.28,
            ),
            semanticLabel: semanticLabel,
          ),
        ),
      ),
    );

    if (onTap == null) return inner;
    return Semantics(
      button: true,
      label: semanticLabel,
      child: Tooltip(
        message: semanticLabel,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            splashColor: Colors.transparent,
            highlightColor: theme.colorScheme.primary.withValues(alpha: 0.03),
            child: inner,
          ),
        ),
      ),
    );
  }
}

/// 统一词块：可见或遮盖，统一 padding 保证等高
///
/// 遮盖样式与 [TranscriptVisibilityMask] 一致（模糊文字 + 浅色底）。这里用字形自身的
/// 模糊而非 BackdropFilter：列表里逐词叠加滤镜图层开销过大。
///
/// 遮盖模式下，通过 [isPrevMasked]/[isNextMasked] 控制：
/// - 连接侧圆角置零
/// - 向后溢出绘制桥接色块，填充 Wrap spacing 间隙
///
/// [savedSegments] 非空且词可见时，按收藏命中子段渲染橙色点状下划线
/// （如 "dog." 只给 "dog" 加下划线、句号不加）；遮盖时忽略。
class _WordBlock extends StatelessWidget {
  final String text;
  final bool isMasked;
  final bool isActiveWord;
  final bool isPrevMasked;
  final bool isNextMasked;

  /// 词内收藏命中子段（相对词首的 (起, 止, 是否命中) 列表；null = 无命中）
  final List<(int, int, bool)>? savedSegments;

  final ThemeData theme;

  /// 正文样式（已叠加学习内容字号/字体偏好）；遮盖词仅改颜色，尺寸不变。
  final TextStyle textStyle;

  const _WordBlock({
    required this.text,
    required this.isMasked,
    required this.isActiveWord,
    required this.theme,
    required this.textStyle,
    this.isPrevMasked = false,
    this.isNextMasked = false,
    this.savedSegments,
  });

  @override
  Widget build(BuildContext context) {
    final maskColor = theme.colorScheme.onSurface.withValues(alpha: 0.05);

    final child = Container(
      padding: const EdgeInsets.symmetric(vertical: 1),
      decoration: isMasked
          ? BoxDecoration(
              color: maskColor,
              borderRadius: BorderRadius.horizontal(
                left: isPrevMasked ? Radius.zero : const Radius.circular(3),
                right: isNextMasked ? Radius.zero : const Radius.circular(3),
              ),
            )
          : isActiveWord
          ? BoxDecoration(
              color: AppTheme.wordHighlightBackgroundColor(theme.colorScheme),
              borderRadius: BorderRadius.circular(3),
            )
          : null,
      child: _buildText(),
    );

    // 连续遮盖词：向右溢出绘制桥接色块填充 Wrap spacing
    if (isMasked && isNextMasked) {
      return Stack(
        clipBehavior: Clip.none,
        children: [
          child,
          Positioned(
            right: -_wordSpacing,
            top: 0,
            bottom: 0,
            width: _wordSpacing,
            child: ColoredBox(color: maskColor),
          ),
        ],
      );
    }

    return child;
  }

  /// 词文本：被遮盖时只绘制模糊字形；无收藏命中时普通 [Text]；否则按子段渲染点状下划线。
  ///
  /// 下划线必须显式设 decorationColor（默认会跟随文字色）。
  Widget _buildText() {
    if (isMasked) {
      return Text(
        text,
        style: textStyle.copyWith(
          foreground: Paint()
            ..color = theme.colorScheme.onSurface
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
        ),
      );
    }
    final segments = savedSegments;
    if (segments == null) return Text(text, style: textStyle);
    final savedColor = AppTheme.savedTextMarkColor(theme.brightness);
    return Text.rich(
      TextSpan(
        style: textStyle,
        children: [
          for (final (start, end, saved) in segments)
            TextSpan(
              text: text.substring(start, end),
              style: saved
                  ? TextStyle(
                      decoration: TextDecoration.underline,
                      decorationStyle: TextDecorationStyle.dotted,
                      decorationColor: savedColor,
                      decorationThickness: 2,
                    )
                  : null,
            ),
        ],
      ),
    );
  }
}
