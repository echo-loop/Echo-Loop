import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/sentence_ai_result.dart';
import '../../providers/subtitle_text_prefs_provider.dart';

/// 解析内容结构化展示
///
/// 直接读取结构化 [SentenceAnalysis]（grammar / vocabulary / listening 三组要点
/// 对象），无 `label: value` 文本解析。每段带 icon 标题与彩色 IconBox，段间以极浅
/// 分割线区隔；每条要点为「标签加粗 + 详解」，详解中的反引号引用以主色文字高亮。
/// 支持流式渐显：字段随帧到达逐条出现。
class SentenceAnalysisContent extends StatelessWidget {
  final SentenceAnalysis analysis;

  /// 学习内容字号偏好（作用于解析正文）
  final SubtitleTextPrefs textPrefs;

  const SentenceAnalysisContent({
    super.key,
    required this.analysis,
    required this.textPrefs,
  });

  /// 匹配文本中的反引号引用 `xxx`（group(1)，不含反引号），用来标注被强调的词、
  /// 短语或例子。长度 ≤ 80，不跨行。
  ///
  /// IPA 音标（如 /tə/）不再单独识别、不加 chip：与正文同样式渲染，避免 monospace
  /// 与中文正文混排时突兀。
  static final _backtickRegex = RegExp(r'`([^`\n]{1,80})`');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;

    // 展示顺序：重点词汇 → 听力提示 → 语法
    final sections = <_Section>[
      _Section(l10n.aiVocabulary, Icons.translate_outlined, [
        for (final v in analysis.vocabulary) (v.term, v.note),
      ]),
      _Section(l10n.aiListening, Icons.hearing_outlined, [
        for (final p in analysis.listening) (p.phrase, p.note),
      ]),
      _Section(l10n.aiGrammar, Icons.menu_book_outlined, [
        for (final g in analysis.grammar) (g.point, g.note),
      ]),
    ];

    // 仅渲染有非空要点的段落（流式渐显：空段先不出现）
    final visible = [
      for (final s in sections)
        if (s.visibleItems.isNotEmpty) s,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var idx = 0; idx < visible.length; idx++) ...[
          if (idx > 0) const SizedBox(height: 12),
          _buildSectionHeader(theme, visible[idx]),
          const SizedBox(height: 6),
          _buildSectionBody(theme, visible[idx].visibleItems),
        ],
      ],
    );
  }

  /// 段落标题：IconBox + 中文标签
  Widget _buildSectionHeader(ThemeData theme, _Section s) {
    final cs = theme.colorScheme;
    return Semantics(
      header: true,
      label: s.label,
      child: Row(
        children: [
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Icon(s.icon, size: 12, color: cs.primary),
          ),
          const SizedBox(width: 6),
          // 标题与解析正文同一字号偏好，否则调整字号时标题不跟随
          Text(
            s.label,
            style: textPrefs.applyTo(
              theme.textTheme.titleMedium?.copyWith(
                    color: cs.onSurface,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0,
                  ) ??
                  const TextStyle(),
            ),
          ),
        ],
      ),
    );
  }

  /// 段落正文：把结构化要点逐条渲染为 bullet（标签加粗 + 详解）。
  Widget _buildSectionBody(ThemeData theme, List<(String, String)> items) {
    final cs = theme.colorScheme;
    // 解析正文：14pt、字间距 0；行高 1.6，中英混排需要比译文更宽的行距
    final rawBody = theme.textTheme.bodyMedium?.copyWith(
      color: cs.onSurfaceVariant,
      height: 1.6,
      letterSpacing: 0,
    );
    final body = rawBody == null ? null : textPrefs.applyTo(rawBody);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: 5),
          _buildBulletItem(theme, items[i].$1, items[i].$2, body),
        ],
      ],
    );
  }

  /// 删除标签中的反引号并规范化空格。
  ///
  /// 后端已约束标签为纯文本；客户端再清洗一次是防御旧缓存/异常数据。
  /// 标签在 UI 中已通过加粗高亮，再加反引号既冗余、又不会被渲染成 chip。
  static String _cleanBulletKey(String key) {
    return key.replaceAll('`', '').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// 标签与详解之间的分隔符：英文标签用半角 `: `（全角 `：` 紧跟英文单词显得松散），
  /// 中文标签保留全角 `：`。
  static String _labelSeparator(String key) =>
      RegExp(r'[A-Za-z]$').hasMatch(key) ? ': ' : '：';

  /// 统一 bullet 条目：• + 可选加粗标签 + 分隔符 + 详解（详解含反引号高亮）。
  /// 流式渐显时详解可能暂为空，此时只显示标签。
  Widget _buildBulletItem(
    ThemeData theme,
    String rawKey,
    String rawValue,
    TextStyle? body,
  ) {
    final cs = theme.colorScheme;
    final trimmedKey = rawKey.trim();
    final key = trimmedKey.isEmpty ? null : _cleanBulletKey(trimmedKey);
    final value = rawValue.trim();

    // 圆点与正文使用同一字号和行高，首行基线才能对齐；字号不能与正文不同，
    // 否则两者行框高度不一致，圆点会偏离首行文字的中线。
    final bullet = Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Text(
        '•',
        style: (body ?? const TextStyle()).copyWith(
          fontWeight: FontWeight.w700,
          color: cs.primary,
        ),
      ),
    );

    final Widget content;
    if (key == null) {
      // 无标签，整条作为详解
      content = _richText(theme, value, body);
    } else {
      final keyStyle = body?.copyWith(
        color: cs.onSurface,
        fontWeight: FontWeight.w500,
      );
      content = Text.rich(
        TextSpan(
          style: body,
          children: [
            TextSpan(text: key, style: keyStyle),
            // 详解暂未到达（流式中）时不加冒号，只显示标签
            if (value.isNotEmpty) ...[
              TextSpan(text: _labelSeparator(key)),
              ..._inlineSpans(theme, value),
            ],
          ],
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        bullet,
        Expanded(child: content),
      ],
    );
  }

  /// 将文本中的 `xxx` 反引号引用拆分为普通 TextSpan + 主色文字 TextSpan。
  ///
  /// 高亮只改文字颜色、不加背景：色块面积大会抢标签的视觉权重；且 TextStyle.background
  /// 无法做圆角，WidgetSpan 盒子又会强制断行，所以都不用。字重沿用正文，以保留用户的
  /// 字重偏好。
  List<InlineSpan> _inlineSpans(ThemeData theme, String text) {
    final cs = theme.colorScheme;
    final spans = <InlineSpan>[];
    var last = 0;
    for (final m in _backtickRegex.allMatches(text)) {
      if (m.start > last) {
        spans.add(TextSpan(text: text.substring(last, m.start)));
      }
      spans.add(
        TextSpan(
          text: m.group(1),
          style: TextStyle(color: cs.primary),
        ),
      );
      last = m.end;
    }
    if (last < text.length) {
      spans.add(TextSpan(text: text.substring(last)));
    }
    return spans;
  }

  /// 整段文本（含反引号高亮）渲染为 Text.rich
  Widget _richText(ThemeData theme, String text, TextStyle? body) {
    return Text.rich(
      TextSpan(style: body, children: _inlineSpans(theme, text)),
    );
  }
}

/// 解析卡片段落定义：标题 + icon + 要点列表（(标签, 详解) 对）。
class _Section {
  /// 段落标题（如"语法"）
  final String label;

  /// 段落 icon
  final IconData icon;

  /// 该段全部要点（(标签, 详解)）；渐显时可能含尚未到齐的空条目。
  final List<(String, String)> items;

  const _Section(this.label, this.icon, this.items);

  /// 至少有标签或详解非空的要点（过滤掉流式中尚全空的占位条目）。
  List<(String, String)> get visibleItems => [
    for (final it in items)
      if (it.$1.trim().isNotEmpty || it.$2.trim().isNotEmpty) it,
  ];
}
