import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../models/dictionary/dictionary_entry.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/dictionary/ai_multi_word_result_view.dart';
import '../../../widgets/dictionary/subtitle_text_scale.dart';
import '../domain/guided_lesson.dart';

/// 意群解析面板，外观和内容排版与正式的词典面板一致。
///
/// 内容已预先生成，不走词典查询，因此不需要登录，也没有收藏和切换词典。
class SenseGroupNoteSheet extends StatelessWidget {
  const SenseGroupNoteSheet({
    super.key,
    required this.group,
    required this.onPlay,
  });

  final LessonSenseGroup group;
  final VoidCallback onPlay;

  /// 用户关闭面板后返回。
  static Future<void> show(
    BuildContext context, {
    required LessonSenseGroup group,
    required VoidCallback onPlay,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => SenseGroupNoteSheet(group: group, onPlay: onPlay),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.6,
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: AppSpacing.m),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.l),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildTitle(theme, l10n),
                      const SizedBox(height: AppSpacing.s),
                      SubtitleTextScale(
                        child: AiMultiWordResultView(entry: _entry),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.m),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.guidedLessonGroupNoteUnderstood),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTitle(ThemeData theme, AppLocalizations l10n) => Row(
    children: [
      Expanded(
        child: SubtitleTextScale(
          child: Text(
            group.text,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      IconButton(
        tooltip: l10n.guidedLessonPlayGroup,
        icon: const Icon(Icons.volume_up),
        onPressed: onPlay,
      ),
    ],
  );

  MultiWordDictionaryEntry get _entry => MultiWordDictionaryEntry(
    originalExpression: group.text,
    naturalness: '',
    category: '',
    pronunciationTips: const [],
    keyPoints: [
      // 反引号只用于标出英文，这个视图按纯文本显示。
      KeyPoint(
        point: group.note.replaceAll('`', ''),
        sentence: '',
        translation: '',
      ),
    ],
    meanings: [
      MultiWordMeaning(
        translation: [group.meaning],
        examples: [
          ExampleSentence(
            sentence: group.example,
            translation: group.exampleTranslation,
          ),
        ],
      ),
    ],
    similarExpressions: const [],
    background: '',
  );
}
