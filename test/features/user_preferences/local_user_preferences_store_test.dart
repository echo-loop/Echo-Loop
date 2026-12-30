import 'dart:convert';

import 'package:echo_loop/features/guided_lesson/data/guided_lesson_store.dart';
import 'package:echo_loop/features/user_preferences/data/local_user_preferences_store.dart';
import 'package:echo_loop/features/user_preferences/domain/user_preferences_document.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'captures the user preference whitelist and excludes device state',
    () async {
      SharedPreferences.setMockInitialValues({
        'theme_mode': 'dark',
        'locale': 'zh-CN',
        'native_language': 'zh-TW',
        'learning_auto_skip_retell': true,
        'learning_retell_auto_playback_prompt_shown': true,
        'demo_mode': true,
        'developer_time_machine_at_ms': 123,
        'audio_list_sort_type': 'nameAsc',
      });
      final prefs = await SharedPreferences.getInstance();
      final store = LocalUserPreferencesStore(prefs);

      final document = store.capture();
      final json = document.toJson();

      expect(document.preferences['appearance'], {
        'themeMode': 'dark',
        'locale': 'zh-CN',
        'nativeLanguage': 'zh-TW',
        'subtitleFontSizePercent': 100,
        'subtitleFontWeightPercent': 100,
      });
      expect(
        (document.preferences['learning'] as Map)['autoSkipRetell'],
        isTrue,
      );
      expect(
        (document.preferences['learning'] as Map)['autoExpandCachedAnnotation'],
        isTrue,
      );
      expect(
        (document.preferences['lists'] as Map)['audioSortType'],
        'nameAsc',
      );
      expect(jsonEncode(json), isNot(contains('demo_mode')));
      expect(jsonEncode(json), isNot(contains('developer_time_machine')));
      expect(
        (document.preferences['learning']
            as Map)['retellAutoPlaybackPromptShown'],
        isTrue,
      );
    },
  );

  test('captures one-time prompt markers only, never guide state', () async {
    SharedPreferences.setMockInitialValues({
      'learning_pdf_export_reminder_shown': true,
      'learning_unclear_auto_save_reminder_shown': true,
      'guide_enabled': false,
      'guide_v1_library_create_collection_seen': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final store = LocalUserPreferencesStore(prefs);

    final learning =
        store.capture().preferences['learning'] as Map<String, Object?>;

    expect(learning['pdfExportReminderShown'], isTrue);
    expect(learning['unclearAutoSaveReminderShown'], isTrue);
    expect(learning['retellAutoPlaybackPromptShown'], isFalse);
    // 新手引导的开关与已看状态只保存在本机，不进入云端快照。
    expect(learning.containsKey('guideEnabled'), isFalse);
    expect(learning.containsKey('guideSeen'), isFalse);
  });

  test('syncs the daily share auto-show toggle both ways', () async {
    SharedPreferences.setMockInitialValues({
      'learning_auto_show_daily_share': false,
    });
    final prefs = await SharedPreferences.getInstance();
    final store = LocalUserPreferencesStore(prefs);

    final learning =
        store.capture().preferences['learning'] as Map<String, Object?>;
    expect(learning['autoShowDailyShare'], isFalse);

    await store.apply(
      UserPreferencesDocument({
        'learning': {'autoShowDailyShare': true},
      }),
    );
    expect(prefs.getBool('learning_auto_show_daily_share'), isTrue);
  });

  test('applies cloud prompt markers and ignores guide state', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = LocalUserPreferencesStore(prefs);

    await store.apply(
      UserPreferencesDocument({
        'learning': {
          'retellAutoPlaybackPromptShown': true,
          'pdfExportReminderShown': true,
          'unclearAutoSaveReminderShown': true,
          'guideEnabled': false,
        },
      }),
    );

    expect(prefs.getBool('learning_retell_auto_playback_prompt_shown'), isTrue);
    expect(prefs.getBool('learning_pdf_export_reminder_shown'), isTrue);
    expect(prefs.getBool('learning_unclear_auto_save_reminder_shown'), isTrue);
    // 云端的引导开关不写入本机，新手引导状态只属于本机。
    expect(prefs.getBool('guide_enabled'), isNull);
  });

  test(
    'keeps local prompt markers when the cloud snapshot omits them',
    () async {
      SharedPreferences.setMockInitialValues({
        'learning_pdf_export_reminder_shown': true,
        'learning_unclear_auto_save_reminder_shown': true,
        'guide_enabled': false,
        'guide_v1_library_create_collection_seen': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final store = LocalUserPreferencesStore(prefs);

      // 旧客户端写入的快照不含这些字段，不能把本地已展示状态清回默认值。
      await store.apply(
        UserPreferencesDocument({
          'learning': {'autoSkipRetell': true},
        }),
      );

      expect(prefs.getBool('learning_pdf_export_reminder_shown'), isTrue);
      expect(
        prefs.getBool('learning_unclear_auto_save_reminder_shown'),
        isTrue,
      );
      expect(prefs.getBool('guide_enabled'), isFalse);
    },
  );

  test(
    'never clears a locally shown marker when the cloud says not shown',
    () async {
      SharedPreferences.setMockInitialValues({
        'learning_pdf_export_reminder_shown': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final store = LocalUserPreferencesStore(prefs);

      // 新设备首次登录时云端可能是未展示的快照，已看过的提示不能因此重新出现。
      await store.apply(
        UserPreferencesDocument({
          'learning': {'pdfExportReminderShown': false},
        }),
      );

      expect(prefs.getBool('learning_pdf_export_reminder_shown'), isTrue);
    },
  );

  test('跟读自动回听未设置过时不写入快照，设置后双向同步', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = LocalUserPreferencesStore(prefs);
    Map<String, Object?> capturedLearning() =>
        store.capture().preferences['learning'] as Map<String, Object?>;

    expect(
      capturedLearning().containsKey('autoPlayListenAndRepeatRecording'),
      isFalse,
    );

    await store.apply(
      UserPreferencesDocument({
        'learning': {
          'autoPlayListenAndRepeatRecording': true,
          'listenAndRepeatAutoPlaybackPromptShown': true,
        },
      }),
    );
    expect(capturedLearning()['autoPlayListenAndRepeatRecording'], isTrue);
    expect(
      capturedLearning()['listenAndRepeatAutoPlaybackPromptShown'],
      isTrue,
    );
  });

  test('精听引导的体验状态跨设备同步，没有记录的设备不覆盖云端', () async {
    Future<LocalUserPreferencesStore> device(Map<String, Object> values) async {
      SharedPreferences.setMockInitialValues(values);
      return LocalUserPreferencesStore(await SharedPreferences.getInstance());
    }

    const field = 'guidedLessonCompleted';
    Object? captured(LocalUserPreferencesStore store) =>
        (store.capture().preferences['learning'] as Map)[field];
    UserPreferencesDocument cloud(Object? value) => UserPreferencesDocument({
      'learning': {field: ?value},
    });

    // 新设备没有记录：快照不含该字段，应用云端后视为已体验。
    var store = await device({});
    expect(
      (store.capture().preferences['learning'] as Map).containsKey(field),
      isFalse,
    );
    await store.apply(cloud(true));
    expect(captured(store), isTrue);

    // 登录前体验过：云端没有记录时保留本机状态并上传。
    store = await device({GuidedLessonStore.completedKey: true});
    await store.apply(cloud(null));
    expect(captured(store), isTrue);

    // 开发者重置会同步到其他设备。
    await store.apply(cloud(false));
    expect(captured(store), isFalse);
  });

  test('syncs the study recommendation visibility preference', () async {
    SharedPreferences.setMockInitialValues({
      'learning_show_study_recommendation': false,
    });
    final prefs = await SharedPreferences.getInstance();
    final store = LocalUserPreferencesStore(prefs);

    final captured = store.capture();
    expect(
      (captured.preferences['learning'] as Map)['showStudyRecommendation'],
      isFalse,
    );

    await store.apply(
      UserPreferencesDocument({
        'learning': {'showStudyRecommendation': true},
      }),
    );
    expect(prefs.getBool('learning_show_study_recommendation'), isTrue);
  });

  test('syncs the weekly study chart visibility preference', () async {
    SharedPreferences.setMockInitialValues({
      'learning_show_weekly_study_chart': false,
    });
    final prefs = await SharedPreferences.getInstance();
    final store = LocalUserPreferencesStore(prefs);

    final captured = store.capture();
    expect(
      (captured.preferences['learning'] as Map)['showWeeklyStudyChart'],
      isFalse,
    );

    await store.apply(
      UserPreferencesDocument({
        'learning': {'showWeeklyStudyChart': true},
      }),
    );
    expect(prefs.getBool('learning_show_weekly_study_chart'), isTrue);
  });

  test('applies cloud settings without touching developer state', () async {
    SharedPreferences.setMockInitialValues({
      'demo_mode': true,
      'developer_time_machine_at_ms': 987,
      'learning_retell_auto_playback_prompt_shown': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final store = LocalUserPreferencesStore(prefs);

    await store.apply(
      UserPreferencesDocument({
        'appearance': {
          'themeMode': 'light',
          'locale': 'en',
          'nativeLanguage': 'zh-CN',
        },
        'learning': {'autoSkipRetell': true},
        'playback': {'skipSilenceEnabled': false},
      }),
    );

    expect(prefs.getString('theme_mode'), 'light');
    expect(prefs.getBool('learning_auto_skip_retell'), isTrue);
    expect(prefs.getBool('skip_silence_enabled'), isFalse);
    expect(prefs.getBool('demo_mode'), isTrue);
    expect(prefs.getInt('developer_time_machine_at_ms'), 987);
    expect(prefs.getBool('learning_retell_auto_playback_prompt_shown'), isTrue);
  });

  test('收藏复习提前学习时长与插队开关随 review.favorites 双向同步', () async {
    SharedPreferences.setMockInitialValues({
      'favorite_review_settings_v1': jsonEncode({
        'learnAheadMinutes': 5,
        'prioritizeDueRetries': false,
      }),
    });
    final prefs = await SharedPreferences.getInstance();
    final store = LocalUserPreferencesStore(prefs);

    final favorites =
        (store.capture().preferences['review'] as Map)['favorites'] as Map;
    expect(favorites['learnAheadMinutes'], 5);
    expect(favorites['prioritizeDueRetries'], isFalse);

    await store.apply(
      UserPreferencesDocument({
        'review': {
          'favorites': {'learnAheadMinutes': 30, 'prioritizeDueRetries': true},
        },
      }),
    );
    final applied = jsonDecode(prefs.getString('favorite_review_settings_v1')!);
    expect(applied['learnAheadMinutes'], 30);
    expect(applied['prioritizeDueRetries'], isTrue);
  });

  test('暂停后从句首继续开关随 playback 分组双向同步', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = LocalUserPreferencesStore(prefs);

    await store.apply(
      UserPreferencesDocument({
        'playback': {'resumeFromSentenceStartEnabled': true},
      }),
    );
    expect(prefs.getBool('resume_from_sentence_start_enabled'), isTrue);

    final document = store.capture();
    expect(
      (document.preferences['playback']
          as Map)['resumeFromSentenceStartEnabled'],
      isTrue,
    );
  });

  test('未设置暂停后从句首继续时云端快照默认为关闭', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = LocalUserPreferencesStore(prefs);

    final document = store.capture();

    expect(
      (document.preferences['playback']
          as Map)['resumeFromSentenceStartEnabled'],
      isFalse,
    );
  });

  test('每日学习目标随 learning 分组双向同步', () async {
    SharedPreferences.setMockInitialValues({'learning_daily_goal_minutes': 30});
    final prefs = await SharedPreferences.getInstance();
    final store = LocalUserPreferencesStore(prefs);

    expect(
      (store.capture().preferences['learning'] as Map)['dailyGoalMinutes'],
      30,
    );

    await store.apply(
      UserPreferencesDocument({
        'learning': {'dailyGoalMinutes': 60},
      }),
    );
    expect(prefs.getInt('learning_daily_goal_minutes'), 60);
  });

  test('云端缺失每日学习目标时保留本地解析值，不覆盖引导页答案', () async {
    SharedPreferences.setMockInitialValues({'onboarding_daily_minutes': '20'});
    final prefs = await SharedPreferences.getInstance();
    final store = LocalUserPreferencesStore(prefs);

    await store.apply(
      UserPreferencesDocument({
        'learning': {'autoSkipRetell': true},
      }),
    );

    expect(prefs.getInt('learning_daily_goal_minutes'), 20);
  });

  test('云端每日学习目标越界时钳制到合法范围', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = LocalUserPreferencesStore(prefs);

    await store.apply(
      UserPreferencesDocument({
        'learning': {'dailyGoalMinutes': 100000},
      }),
    );

    expect(prefs.getInt('learning_daily_goal_minutes'), 720);
  });

  test('字号与粗细随 appearance 分组双向同步，并吸附到档位', () async {
    SharedPreferences.setMockInitialValues({
      'subtitle_font_size_percent': 131,
      'subtitle_font_weight_percent': 120,
    });
    final prefs = await SharedPreferences.getInstance();
    final store = LocalUserPreferencesStore(prefs);

    final appearance =
        store.capture().preferences['appearance'] as Map<String, Object?>;
    expect(appearance['subtitleFontSizePercent'], 130);
    expect(appearance['subtitleFontWeightPercent'], 120);

    await store.apply(
      UserPreferencesDocument({
        'appearance': {
          'subtitleFontSizePercent': 90,
          'subtitleFontWeightPercent': 147, // 吸附到 145%
        },
      }),
    );
    expect(prefs.getInt('subtitle_font_size_percent'), 90);
    expect(prefs.getInt('subtitle_font_weight_percent'), 145);
  });

  test('未设置字号与粗细时快照为默认值 100%', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = LocalUserPreferencesStore(prefs);

    final appearance =
        store.capture().preferences['appearance'] as Map<String, Object?>;

    expect(appearance['subtitleFontSizePercent'], 100);
    expect(appearance['subtitleFontWeightPercent'], 100);
  });

  test('云端缺失或非法的字号与粗细保留本地值，不重置为默认', () async {
    SharedPreferences.setMockInitialValues({
      'subtitle_font_size_percent': 120,
      'subtitle_font_weight_percent': 130,
    });
    final prefs = await SharedPreferences.getInstance();
    final store = LocalUserPreferencesStore(prefs);

    // 老版本客户端的快照不含这两个字段
    await store.apply(
      UserPreferencesDocument({
        'appearance': {'themeMode': 'dark'},
      }),
    );
    expect(prefs.getInt('subtitle_font_size_percent'), 120);
    expect(prefs.getInt('subtitle_font_weight_percent'), 130);

    // 非数字的脏值同样不覆盖本地
    await store.apply(
      UserPreferencesDocument({
        'appearance': {
          'subtitleFontSizePercent': 'big',
          'subtitleFontWeightPercent': 'bold',
        },
      }),
    );
    expect(prefs.getInt('subtitle_font_size_percent'), 120);
    expect(prefs.getInt('subtitle_font_weight_percent'), 130);
  });

  test('意群试听速度跨设备同步，未设置时不写入快照', () async {
    SharedPreferences.setMockInitialValues({'sense_group_playback_speed': 0.6});
    final documentA = LocalUserPreferencesStore(
      await SharedPreferences.getInstance(),
    ).capture();

    SharedPreferences.setMockInitialValues({});
    final prefsB = await SharedPreferences.getInstance();
    final storeB = LocalUserPreferencesStore(prefsB);
    final baseB = storeB.capture();
    expect(
      (baseB.preferences['playback'] as Map).containsKey(
        'senseGroupPlaybackSpeed',
      ),
      isFalse,
    );
    await storeB.apply(
      UserPreferencesDocument.mergeLocalChanges(
        base: baseB,
        local: baseB,
        remote: documentA,
      ),
    );
    expect(prefsB.getDouble('sense_group_playback_speed'), 0.6);

    // JSON 会把 1.0 解码为整数；非法值回到默认。
    await storeB.apply(
      UserPreferencesDocument({
        'playback': {'senseGroupPlaybackSpeed': 1},
      }),
    );
    expect(prefsB.getDouble('sense_group_playback_speed'), 1.0);
    await storeB.apply(
      UserPreferencesDocument({
        'playback': {'senseGroupPlaybackSpeed': 'slow'},
      }),
    );
    expect(prefsB.containsKey('sense_group_playback_speed'), isFalse);
  });

  group('默认值可远程调整的设置同步', () {
    const fields = {
      'learning_auto_show_ai_explanation': 'autoShowAiExplanation',
      'learning_auto_show_ai_analysis': 'autoShowAiAnalysis',
      'learning_auto_show_ai_translation': 'autoShowAiTranslation',
      'learning_auto_show_ai_sense_groups': 'autoShowAiSenseGroups',
      'learning_auto_favorite_on_cant_understand':
          'autoFavoriteOnCantUnderstand',
      'learning_show_study_recommendation': 'showStudyRecommendation',
      'learning_auto_show_daily_share': 'autoShowDailyShare',
    };

    test('没有设置过时不写入快照，避免把默认值当成用户的选择', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final groups = LocalUserPreferencesStore(prefs).capture().preferences;

      final learning = groups['learning'] as Map;
      for (final field in fields.values) {
        expect(learning.containsKey(field), isFalse, reason: field);
      }
      expect((groups['review'] as Map).containsKey('bookmark'), isFalse);
    });

    test('设置过的值双向同步，与默认值相同也保留', () async {
      for (final value in [true, false]) {
        SharedPreferences.setMockInitialValues({
          for (final key in fields.keys) key: value,
        });
        final source = LocalUserPreferencesStore(
          await SharedPreferences.getInstance(),
        ).capture();

        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        await LocalUserPreferencesStore(prefs).apply(source);

        for (final key in fields.keys) {
          expect(prefs.getBool(key), value, reason: key);
        }
      }
    });

    test('云端缺失时清除本机值，回到默认值', () async {
      SharedPreferences.setMockInitialValues({
        for (final key in fields.keys) key: false,
        'bookmark_review_settings_v1': jsonEncode({'autoShowAiAnalysis': true}),
      });
      final prefs = await SharedPreferences.getInstance();

      await LocalUserPreferencesStore(prefs)
          .apply(UserPreferencesDocument.empty);

      for (final key in fields.keys) {
        expect(prefs.containsKey(key), isFalse, reason: key);
      }
      expect(prefs.containsKey('bookmark_review_settings_v1'), isFalse);
    });

    test('未设置过的设备不会用默认值覆盖另一台设备的选择', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = LocalUserPreferencesStore(prefs);
      final cloud = UserPreferencesDocument({
        'learning': {'autoShowAiTranslation': false},
        'review': {
          'bookmark': {'autoShowAiAnalysis': true},
        },
      });

      final merged = UserPreferencesDocument.mergeLocalChanges(
        base: UserPreferencesDocument.empty,
        local: store.capture(),
        remote: cloud,
      );

      expect(
        (merged.preferences['learning'] as Map)['autoShowAiTranslation'],
        isFalse,
      );
      expect((merged.preferences['review'] as Map)['bookmark'], {
        'autoShowAiAnalysis': true,
      });
    });
  });

  group('播放间隔设置同步', () {
    const gapFields = [
      'playGapEnabled',
      'playGapVideoEnabled',
      'playGapAudioEnabled',
    ];

    test('本机未显式设置时快照不包含播放间隔字段，避免把默认值当作本机修改', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = LocalUserPreferencesStore(prefs);

      final playback = store.capture().preferences['playback'] as Map;

      for (final field in gapFields) {
        expect(playback.containsKey(field), isFalse, reason: field);
      }
    });

    test('本机设置过的播放间隔字段会进入快照', () async {
      SharedPreferences.setMockInitialValues({
        'play_gap_enabled': false,
        'play_gap_video_enabled': true,
        'play_gap_audio_enabled': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final store = LocalUserPreferencesStore(prefs);

      final playback = store.capture().preferences['playback'] as Map;

      expect(playback['playGapEnabled'], isFalse);
      expect(playback['playGapVideoEnabled'], isTrue);
      expect(playback['playGapAudioEnabled'], isTrue);
    });

    test('云端的播放间隔布尔值写入本机', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = LocalUserPreferencesStore(prefs);

      await store.apply(
        UserPreferencesDocument({
          'playback': {
            'playGapEnabled': false,
            'playGapVideoEnabled': false,
            'playGapAudioEnabled': true,
          },
        }),
      );

      expect(prefs.getBool('play_gap_enabled'), isFalse);
      expect(prefs.getBool('play_gap_video_enabled'), isFalse);
      expect(prefs.getBool('play_gap_audio_enabled'), isTrue);
    });

    test('云端缺失或非法的播放间隔字段会删除本机键，回到默认值', () async {
      SharedPreferences.setMockInitialValues({
        'play_gap_audio_enabled': true,
        'play_gap_video_enabled': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final store = LocalUserPreferencesStore(prefs);

      await store.apply(
        UserPreferencesDocument({
          'playback': {'playGapVideoEnabled': 'yes'},
        }),
      );

      expect(prefs.containsKey('play_gap_audio_enabled'), isFalse);
      expect(prefs.containsKey('play_gap_video_enabled'), isFalse);
      expect(prefs.containsKey('play_gap_enabled'), isFalse);
    });

    test('旧版本文档（无播放间隔字段）不改动 skipSilenceEnabled 的同步行为', () async {
      SharedPreferences.setMockInitialValues({'skip_silence_enabled': false});
      final prefs = await SharedPreferences.getInstance();
      final store = LocalUserPreferencesStore(prefs);

      await store.apply(
        UserPreferencesDocument({
          'playback': {'skipSilenceEnabled': false},
        }),
      );

      expect(prefs.getBool('skip_silence_enabled'), isFalse);
      final playback = store.capture().preferences['playback'] as Map;
      expect(playback['skipSilenceEnabled'], isFalse);
    });

    test('设备 A 设置后，未设置过的设备 B 合并云端快照得到同一取值', () async {
      // 设备 A：本机设置视频素材关闭播放间隔，快照写出该字段。
      SharedPreferences.setMockInitialValues({'play_gap_video_enabled': false});
      final prefsA = await SharedPreferences.getInstance();
      final documentA = LocalUserPreferencesStore(prefsA).capture();

      // 设备 B：未设置过（基线与本地都没有该字段）。
      SharedPreferences.setMockInitialValues({});
      final prefsB = await SharedPreferences.getInstance();
      final storeB = LocalUserPreferencesStore(prefsB);
      final baseB = storeB.capture();
      final merged = UserPreferencesDocument.mergeLocalChanges(
        base: baseB,
        local: baseB,
        remote: documentA,
      );
      await storeB.apply(merged);

      expect(prefsB.getBool('play_gap_video_enabled'), isFalse);
      expect(prefsB.containsKey('play_gap_enabled'), isFalse);
    });
  });
}
