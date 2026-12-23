/// 收藏句 FSRS 复习设置状态管理。
library;

import 'dart:convert';

import '../utils/provider_override_error.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/bookmark_review_settings.dart';
import '../features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import '../features/remote_config/remote_config_providers.dart'
    show remoteSentenceReviewDefaultsProvider;
import '../features/user_preferences/domain/user_preferences_sync_events.dart';

const _bookmarkReviewSettingsKey = 'bookmark_review_settings_v1';

final bookmarkReviewSettingsProvider =
    NotifierProvider<BookmarkReviewSettingsNotifier, BookmarkReviewSettings>(
      BookmarkReviewSettingsNotifier.new,
    );

class BookmarkReviewSettingsNotifier extends Notifier<BookmarkReviewSettings> {
  int _loadGeneration = 0;

  @override
  BookmarkReviewSettings build() {
    // 远程默认值变化时从偏好重建：用户设置过的选项不变，其余采用新默认值。
    ref.watch(remoteSentenceReviewDefaultsProvider);
    final generation = ++_loadGeneration;
    try {
      return _readFromPrefs(ref.read(sharedPreferencesProvider));
    } catch (error) {
      if (!isProviderNotOverriddenError(error)) rethrow;
      _loadFromPreferences(generation);
      return _defaults();
    }
  }

  BookmarkReviewSettings _defaults() {
    final remote = ref.read(remoteSentenceReviewDefaultsProvider);
    return BookmarkReviewSettings(
      autoShowAiExplanation: remote.autoShowAiExplanation,
      autoShowAiAnalysis: remote.autoShowAiAnalysis,
      autoShowAiTranslation: remote.autoShowAiTranslation,
      autoShowAiSenseGroups: remote.autoShowAiSenseGroups,
    );
  }

  BookmarkReviewSettings _readFromPrefs(SharedPreferences prefs) {
    return BookmarkReviewSettings.fromJson(
      _readStoredJson(prefs),
      defaults: _defaults(),
    );
  }

  /// 读取已存储的字段；没有存储或内容损坏时视为没有设置过。
  Map<String, dynamic> _readStoredJson(SharedPreferences prefs) {
    final raw = prefs.getString(_bookmarkReviewSettingsKey);
    if (raw == null) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (error) {
      debugPrint('BookmarkReviewSettings: load failed: $error');
    }
    return const {};
  }

  /// 只保留用户设置过的 AI 展示选项，避免修改其他选项时把远程默认值固化。
  Map<String, dynamic> _toStoredJson(
    BookmarkReviewSettings settings, {
    required BookmarkReviewSettings previous,
    required Map<String, dynamic> stored,
  }) {
    final previousJson = previous.toJson();
    return settings.toJson()..removeWhere(
      (field, value) =>
          BookmarkReviewSettings.aiDisplayFields.contains(field) &&
          !stored.containsKey(field) &&
          previousJson[field] == value,
    );
  }

  void reloadFromPrefs() {
    final generation = ++_loadGeneration;
    try {
      state = _readFromPrefs(ref.read(sharedPreferencesProvider));
    } catch (error) {
      if (!isProviderNotOverriddenError(error)) rethrow;
      _loadFromPreferences(generation);
    }
  }

  Future<void> _loadFromPreferences(int generation) async {
    final prefs = await SharedPreferences.getInstance();
    if (generation != _loadGeneration) return;
    state = _readFromPrefs(prefs);
  }

  Future<void> update(BookmarkReviewSettings settings) async {
    _loadGeneration++;
    final previous = state;
    state = settings;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _bookmarkReviewSettingsKey,
        jsonEncode(
          _toStoredJson(
            settings,
            previous: previous,
            stored: _readStoredJson(prefs),
          ),
        ),
      );
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (error) {
      debugPrint('BookmarkReviewSettings: save failed: $error');
    }
  }
}
