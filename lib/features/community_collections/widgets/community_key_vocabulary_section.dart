import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../services/dictionary/ai_dictionary_source.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/dictionary/dictionary_panel_host.dart';
import '../models/key_vocabulary.dart';
import '../providers/community_key_vocabulary_provider.dart';

/// 文件详情页的关键词汇分区，点击词汇打开 AI 查词面板。
///
/// 没有关键词汇时不显示；首次加载期间也不显示，避免标题出现后又消失。
/// 需要放在 [DictionaryPanelHost] 内。
class CommunityKeyVocabularySection extends ConsumerWidget {
  final String audioItemId;

  const CommunityKeyVocabularySection({super.key, required this.audioItemId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vocabulary = ref.watch(communityKeyVocabularyProvider(audioItemId));
    final items = vocabulary.value;
    final isFirstLoad = items == null && !vocabulary.hasError;
    if (isFirstLoad || (items != null && items.isEmpty)) {
      return const SizedBox.shrink();
    }

    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.l),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
          child: Text.rich(
            TextSpan(
              text: l10n.audioDetailKeyVocabulary,
              children: [
                if (items != null)
                  TextSpan(
                    text: '  ${items.length}',
                    style: TextStyle(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
              ],
            ),
            style: AppTextStyles.sectionHeader(context),
          ),
        ),
        const SizedBox(height: AppSpacing.s),
        Card(
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: double.infinity,
            child: items != null
                ? Column(
                    children: [
                      for (final (index, item) in items.indexed) ...[
                        if (index > 0)
                          Divider(
                            height: 1,
                            color: theme.colorScheme.outlineVariant.withValues(
                              alpha: 0.5,
                            ),
                            indent: AppSpacing.m,
                            endIndent: AppSpacing.m,
                          ),
                        _VocabularyRow(audioItemId: audioItemId, item: item),
                      ],
                    ],
                  )
                : vocabulary.isLoading
                ? const Padding(
                    padding: EdgeInsets.all(AppSpacing.m),
                    child: Center(
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  )
                : TextButton(
                    onPressed: () => ref.invalidate(
                      communityKeyVocabularyProvider(audioItemId),
                    ),
                    child: Text(l10n.discoverLoadFailed),
                  ),
          ),
        ),
      ],
    );
  }
}

/// 一条关键词汇；查词面板打开时高亮当前词，并允许直接点其他词切换。
class _VocabularyRow extends StatefulWidget {
  final String audioItemId;
  final KeyVocabulary item;

  const _VocabularyRow({required this.audioItemId, required this.item});

  @override
  State<_VocabularyRow> createState() => _VocabularyRowState();
}

class _VocabularyRowState extends State<_VocabularyRow> {
  DictionaryPanelHostState? _host;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final host = DictionaryPanelHost.of(context);
    if (identical(host, _host)) return;
    _host?.unregisterTapThroughHitTest(_containsGlobalPosition);
    _host = host..registerTapThroughHitTest(_containsGlobalPosition);
  }

  @override
  void dispose() {
    _host?.unregisterTapThroughHitTest(_containsGlobalPosition);
    super.dispose();
  }

  /// 面板打开时点击其他区域会先关闭面板，词汇行除外。
  bool _containsGlobalPosition(Offset globalPosition) {
    final box = context.findRenderObject();
    return box is RenderBox &&
        box.hasSize &&
        box.size.contains(box.globalToLocal(globalPosition));
  }

  void _lookUp() {
    DictionaryPanelHost.of(context).show(
      DictionaryPanelQuery(
        word: widget.item.text,
        preferredSourceId: AiDictionarySource.sourceId,
        audioItemId: widget.audioItemId,
      ),
      owner: this,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final definition = widget.item.definitionFor(
      Localizations.localeOf(context).toLanguageTag(),
    );
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
      shape: const RoundedRectangleBorder(),
      selected: identical(DictionaryPanelHost.activeOwnerOf(context), this),
      selectedTileColor: theme.colorScheme.primary.withValues(alpha: 0.08),
      title: Text(
        widget.item.text,
        style: theme.textTheme.titleMedium?.copyWith(
          fontSize: 15,
          letterSpacing: 0,
        ),
      ),
      subtitle: definition == null
          ? null
          : Text(
              definition,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                letterSpacing: 0,
              ),
            ),
      trailing: Icon(
        Icons.chevron_right_rounded,
        size: 20,
        color: theme.colorScheme.outline,
      ),
      onTap: _lookUp,
    );
  }
}
