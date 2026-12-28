/// 开发者选项中的「重置英语水平测评」入口。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/app_logger.dart';
import '../../../widgets/app_toast.dart';
import '../../english_level/providers/english_level_provider.dart';
import '../providers/assessment_providers.dart';

/// 清除本机与服务端的英语水平以及测评提醒记录，便于重新验证首页提醒。
///
/// 开发者调试用，文案不做国际化。
class AssessmentResetTile extends ConsumerStatefulWidget {
  const AssessmentResetTile({super.key, required this.leading});

  /// 与设置页其他行一致的前置图标。
  final Widget leading;

  @override
  ConsumerState<AssessmentResetTile> createState() =>
      _AssessmentResetTileState();
}

class _AssessmentResetTileState extends ConsumerState<AssessmentResetTile> {
  bool _isResetting = false;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: widget.leading,
      title: const Text('重置英语水平测评'),
      subtitle: const Text('清除本机和云端的水平，以及提醒记录'),
      trailing: _isResetting
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
      enabled: !_isResetting,
      onTap: _confirmAndReset,
    );
  }

  Future<void> _confirmAndReset() async {
    final isConfirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('重置英语水平测评？'),
        content: const Text('当前账号在云端的英语水平会一并删除，无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('重置'),
          ),
        ],
      ),
    );
    if (!(isConfirmed ?? false) || !mounted) return;

    setState(() => _isResetting = true);
    final reminderStore = ref.read(assessmentReminderStoreProvider);
    String message;
    try {
      await ref.read(englishLevelProvider.notifier).reset();
      await reminderStore.clear();
      message = '已重置，回到学习页会重新提醒';
    } on Object catch (error, stackTrace) {
      AppLogger.log('LevelAssessment', '重置测评失败: $error\n$stackTrace');
      message = '重置失败：$error';
    }
    if (!mounted) return;
    setState(() => _isResetting = false);
    showMessageToast(context, message);
  }
}
