/// 开发者选项中的「体验测评结果与精听引导」入口。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../services/app_logger.dart';
import '../../../widgets/app_toast.dart';
import '../../english_level/domain/english_level.dart';
import '../../guided_lesson/data/sample_guided_lesson.dart';
import '../../guided_lesson/domain/guided_lesson_offer.dart';
import '../../guided_lesson/providers/guided_lesson_offer_provider.dart';
import '../domain/assessment_state.dart';
import '../providers/assessment_controller.dart';
import '../providers/assessment_providers.dart';
import '../screens/level_assessment_screen.dart';

/// 示例句音频在本机的路径，首次使用时下载。
///
/// 正式流程播放的是答题时下载好的文件，直接播放网络地址会让每次点击都等待加载。
final sampleLessonAudioProvider = FutureProvider.autoDispose<String>((
  ref,
) async {
  final downloader = ref.watch(assessmentAudioDownloaderProvider);
  final directory = await getTemporaryDirectory();
  final path = p.join(directory.path, 'guided_lesson_sample.m4a');
  if (!await File(path).exists()) {
    await downloader.download(
      uri: sampleLessonAudioUrl,
      savePath: path,
      allowResume: false,
    );
  }
  return path;
}, retry: (_, _) => null);

/// 跳过答题，从测评结果页开始走完精听引导，可反复打开。
///
/// 页面与正式流程相同，只把答题结果和错题换成固定示例，不保存也不上报。
/// 开发者调试用，文案不做国际化。
class AssessmentResultPreviewTile extends ConsumerStatefulWidget {
  const AssessmentResultPreviewTile({super.key, required this.leading});

  /// 与设置页其他行一致的前置图标。
  final Widget leading;

  @override
  ConsumerState<AssessmentResultPreviewTile> createState() =>
      _AssessmentResultPreviewTileState();
}

class _AssessmentResultPreviewTileState
    extends ConsumerState<AssessmentResultPreviewTile> {
  bool _isPreparing = false;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: widget.leading,
    title: const Text('体验测评结果与精听引导'),
    subtitle: const Text('从测评结束开始，示例数据不保存；「再测几题」不可用'),
    trailing: _isPreparing
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.chevron_right),
    enabled: !_isPreparing,
    onTap: () => unawaited(_open()),
  );

  Future<void> _open() async {
    setState(() => _isPreparing = true);
    String? audioPath;
    try {
      audioPath = await ref.read(sampleLessonAudioProvider.future);
    } on Object catch (error, stackTrace) {
      AppLogger.log('GuidedLesson', '示例音频下载失败: $error\n$stackTrace');
    }
    if (!mounted) return;
    setState(() => _isPreparing = false);
    if (audioPath == null) {
      showMessageToast(context, '示例音频下载失败，请检查网络后重试');
      return;
    }
    final session = sampleGuidedLessonSession(audioPath);
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'assessment_result_preview'),
        builder: (_) => ProviderScope(
          overrides: [
            assessmentControllerProvider.overrideWith(
              _SampleResultController.new,
            ),
            guidedLessonOfferProvider.overrideWith(
              () => _SampleOfferNotifier(session),
            ),
          ],
          child: const LevelAssessmentScreen(),
        ),
      ),
    );
  }
}

/// 直接处于「已得出结果」的状态；没有答题引擎，不会保存水平。
class _SampleResultController extends AssessmentController {
  @override
  AssessmentState build() => const ResultState(
    low: EnglishLevel.b2,
    high: EnglishLevel.b2,
    canContinue: true,
  );
}

class _SampleOfferNotifier extends GuidedLessonOfferNotifier {
  _SampleOfferNotifier(this._session);

  final GuidedLessonSession _session;

  @override
  GuidedLessonOffer build() => GuidedLessonReady(_session);
}

// 临时调试入口：验收全部答对的结果页后，连同设置页中的引用一起删除。
class AllCorrectResultPreviewTile extends StatelessWidget {
  const AllCorrectResultPreviewTile({super.key, required this.leading});

  final Widget leading;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: leading,
    title: const Text('体验全对结果页（临时）'),
    subtitle: const Text('示例 C1+，不保存；「再测几题」不可用'),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => unawaited(
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (_) => ProviderScope(
            overrides: [
              assessmentControllerProvider.overrideWith(
                _AllCorrectResultController.new,
              ),
              guidedLessonOfferProvider.overrideWith(_NoOfferNotifier.new),
            ],
            child: const LevelAssessmentScreen(),
          ),
        ),
      ),
    ),
  );
}

class _AllCorrectResultController extends AssessmentController {
  @override
  AssessmentState build() => const ResultState(
    low: EnglishLevel.c1Plus,
    high: EnglishLevel.c1Plus,
    canContinue: true,
  );
}

class _NoOfferNotifier extends GuidedLessonOfferNotifier {
  @override
  GuidedLessonOffer build() => const NoGuidedLesson();
}
