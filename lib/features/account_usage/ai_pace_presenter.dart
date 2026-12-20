import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../analytics/analytics_providers.dart';
import '../../analytics/models/event_names.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/learning_settings_provider.dart';
import '../../providers/media_playback/media_playback_provider.dart';
import '../../router/app_router.dart';
import 'providers/ai_pace_provider.dart';

/// 只在回到学习或收藏首页时检查，避免在练习过程中抢占焦点。
class AiPacePresenter extends ConsumerStatefulWidget {
  const AiPacePresenter({super.key, required this.router, required this.child});
  final GoRouter router;
  final Widget child;
  @override
  ConsumerState<AiPacePresenter> createState() => _AiPacePresenterState();
}

class _AiPacePresenterState extends ConsumerState<AiPacePresenter> {
  late final AppLifecycleListener _listener;
  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onResume: _schedule);
    widget.router.routerDelegate.addListener(_schedule);
    _schedule();
  }

  @override
  void didUpdateWidget(AiPacePresenter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.router != widget.router) {
      oldWidget.router.routerDelegate.removeListener(_schedule);
      widget.router.routerDelegate.addListener(_schedule);
      _schedule();
    }
  }

  @override
  void dispose() {
    _listener.dispose();
    widget.router.routerDelegate.removeListener(_schedule);
    super.dispose();
  }

  bool get _atHome =>
      mounted &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      !widget.router.canPop() &&
      const {
        AppRoutes.study,
        AppRoutes.favorites,
      }.contains(widget.router.state.uri.path);
  void _schedule() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_atHome) unawaited(ref.read(aiPaceProvider).check(_showIfIdle));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _showIfIdle() {
    if (!_atHome ||
        (ref.exists(mediaPlaybackProvider) &&
            ref.read(mediaPlaybackProvider).isPlaying)) {
      return false;
    }
    final navigator = widget.router.routerDelegate.navigatorKey.currentState;
    if (navigator == null || navigator.canPop()) return false;
    unawaited(
      showDialog<void>(
        context: navigator.context,
        builder: (_) => const AiPaceDialog(),
      ),
    );
    final analytics = ref.read(analyticsServiceProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(analytics.track(Events.aiPaceReminderShown));
    });
    return true;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(paidPaceUserProvider, (_, next) {
      if (next != null) _schedule();
    });
    return widget.child;
  }
}

class AiPaceDialog extends ConsumerWidget {
  const AiPaceDialog();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final learning = ref.watch(learningSettingsProvider);
    final controller = ref.read(learningSettingsProvider.notifier);
    final enabled = learning.autoShowAiExplanation;
    return AlertDialog(
      constraints: const BoxConstraints(maxWidth: 420),
      scrollable: true,
      title: Text(l10n.aiQuotaPaceTitle),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(enabled ? l10n.aiQuotaPaceBody : l10n.aiQuotaPaceHint),
          const SizedBox(height: 16),
          Text(
            l10n.autoShowAiExplanationToggle,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          for (final (label, value, update) in [
            (
              l10n.annotationBtnTranslation,
              learning.autoShowAiTranslation,
              controller.setAutoShowAiTranslation,
            ),
            (
              l10n.annotationBtnAnalysis,
              learning.autoShowAiAnalysis,
              controller.setAutoShowAiAnalysis,
            ),
            (
              l10n.annotationBtnSenseGroup,
              learning.autoShowAiSenseGroups,
              controller.setAutoShowAiSenseGroups,
            ),
          ])
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(label),
              value: enabled && value,
              onChanged: enabled ? update : null,
            ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.aiQuotaExceededDismiss),
        ),
      ],
    );
  }
}
