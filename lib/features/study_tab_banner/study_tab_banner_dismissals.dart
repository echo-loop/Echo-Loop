import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/learning_settings_provider.dart'
    show sharedPreferencesProvider;

const studyTabBannerDismissedPrefix = 'study_tab_banner_dismissed_';

final studyTabBannerDismissalsProvider =
    NotifierProvider.family<StudyTabBannerDismissal, bool, String>(
      StudyTabBannerDismissal.new,
    );

class StudyTabBannerDismissal extends Notifier<bool> {
  StudyTabBannerDismissal(this.id);
  final String id;
  Future<void>? _pending;

  String get _key => '$studyTabBannerDismissedPrefix$id';

  @override
  bool build() => ref.read(sharedPreferencesProvider).getBool(_key) ?? false;

  Future<void> dismiss() async {
    if (state) return;
    final pending = _pending;
    if (pending != null) return pending;
    final write = _saveDismissal();
    _pending = write;
    try {
      await write;
    } finally {
      _pending = null;
    }
  }

  Future<void> _saveDismissal() async {
    final prefs = ref.read(sharedPreferencesProvider);
    if (!await prefs.setBool(_key, true)) {
      throw StateError('保存学习页横幅关闭记录失败');
    }
    if (ref.mounted) state = true;
  }
}
