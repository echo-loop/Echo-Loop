import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:echo_loop/services/app_update_migration.dart';

void main() {
  group('AppUpdateMigrationRunner', () {
    test('移除离线 ASR 模型文件和相关偏好', () async {
      SharedPreferences.setMockInitialValues({
        'offline_asr_backend': 'offline',
        'offline_asr_selected_model_id': 'whisper-base-en-int8',
        'offline_asr_downloaded_whisper-base-en-int8': true,
        'local_transcription_model_id': 'whisper-small-en-int8',
        'cloud_asr_enabled': false,
        'unrelated_preference': 'keep',
      });
      final prefs = await SharedPreferences.getInstance();
      final root = await Directory.systemTemp.createTemp('offline-asr-test-');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });
      final modelDir = Directory('${root.path}/whisper-base-en-int8');
      await modelDir.create();
      await File('${modelDir.path}/encoder.onnx').writeAsString('model');

      await removeOfflineAsrModels(prefs, modelsDirectory: root);

      expect(await root.exists(), isFalse);
      expect(
        prefs.getKeys().where((key) => key.startsWith('offline_asr_')),
        isEmpty,
      );
      expect(prefs.containsKey('local_transcription_model_id'), isFalse);
      expect(prefs.containsKey('cloud_asr_enabled'), isFalse);
      expect(prefs.getString('unrelated_preference'), 'keep');
    });

    test('删除本地 TTS 模型、缓存与设置偏好', () async {
      SharedPreferences.setMockInitialValues({
        'tts_engine': 'kokoro',
        'tts_accent': 'uk',
        'tts_kokoro_voice_us': 'am_adam',
        'tts_piper_voice': 'amy',
        'tts_edge_voice_us': 'en-US-AvaNeural',
        'kokoro_model_downloaded_fp32': true,
        'piper_model_downloaded_en_US-amy-medium': true,
        'offline_asr_selected_model_id': 'whisper-base-en-int8',
        'unrelated_preference': 'keep',
      });
      final prefs = await SharedPreferences.getInstance();
      final root = await Directory.systemTemp.createTemp('offline-tts-test-');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });
      final support = Directory('${root.path}/support');
      final documents = Directory('${root.path}/documents');
      final cache = Directory('${root.path}/cache');
      for (final directory in [support, documents, cache]) {
        await directory.create(recursive: true);
      }
      for (final directory in [
        Directory('${support.path}/tts-models'),
        Directory('${documents.path}/tts-models'),
        Directory('${cache.path}/tts_cache'),
      ]) {
        await directory.create(recursive: true);
        await File('${directory.path}/model.bin').writeAsString('model');
      }

      await removeOfflineTtsModels(
        prefs,
        supportDirectory: support,
        documentsDirectory: documents,
        cacheDirectory: cache,
      );

      expect(await Directory('${support.path}/tts-models').exists(), isFalse);
      expect(await Directory('${documents.path}/tts-models').exists(), isFalse);
      expect(await Directory('${cache.path}/tts_cache').exists(), isFalse);
      expect(prefs.getKeys().where((key) => key.startsWith('tts_')), isEmpty);
      expect(prefs.containsKey('kokoro_model_downloaded_fp32'), isFalse);
      expect(
        prefs.containsKey('piper_model_downloaded_en_US-amy-medium'),
        isFalse,
      );
      expect(
        prefs.getString('offline_asr_selected_model_id'),
        'whisper-base-en-int8',
      );
      expect(prefs.getString('unrelated_preference'), 'keep');
    });

    test('按顺序执行未完成迁移并记录最新版本', () async {
      SharedPreferences.setMockInitialValues({appUpdateMigrationVersionKey: 1});
      final prefs = await SharedPreferences.getInstance();
      final applied = <int>[];
      final runner = AppUpdateMigrationRunner(
        prefs: prefs,
        migrations: [
          AppUpdateMigration(
            version: 1,
            name: 'one',
            action: () async => applied.add(1),
          ),
          AppUpdateMigration(
            version: 2,
            name: 'two',
            action: () async => applied.add(2),
          ),
          AppUpdateMigration(
            version: 3,
            name: 'three',
            action: () async => applied.add(3),
          ),
        ],
      );

      final version = await runner.migrate();

      expect(applied, [2, 3]);
      expect(version, 3);
      expect(prefs.getInt(appUpdateMigrationVersionKey), 3);
    });

    test('已完成迁移不会重复执行', () async {
      SharedPreferences.setMockInitialValues({appUpdateMigrationVersionKey: 2});
      final prefs = await SharedPreferences.getInstance();
      var executions = 0;
      final runner = AppUpdateMigrationRunner(
        prefs: prefs,
        migrations: [
          AppUpdateMigration(
            version: 1,
            name: 'one',
            action: () async => executions++,
          ),
          AppUpdateMigration(
            version: 2,
            name: 'two',
            action: () async => executions++,
          ),
        ],
      );

      await runner.migrate();

      expect(executions, 0);
    });

    test('迁移失败时不推进版本，下一次可从失败步骤重试', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var shouldFail = true;
      var executions = 0;
      final migrations = [
        AppUpdateMigration(
          version: 1,
          name: 'one',
          action: () async => executions++,
        ),
        AppUpdateMigration(
          version: 2,
          name: 'two',
          action: () async {
            if (shouldFail) throw StateError('temporary failure');
            executions++;
          },
        ),
      ];

      await expectLater(
        AppUpdateMigrationRunner(
          prefs: prefs,
          migrations: migrations,
        ).migrate(),
        throwsStateError,
      );
      expect(prefs.getInt(appUpdateMigrationVersionKey), 1);
      expect(executions, 1);

      shouldFail = false;
      await AppUpdateMigrationRunner(
        prefs: prefs,
        migrations: migrations,
      ).migrate();
      expect(prefs.getInt(appUpdateMigrationVersionKey), 2);
      expect(executions, 2);
    });

    test('拒绝不连续的迁移版本', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final runner = AppUpdateMigrationRunner(
        prefs: prefs,
        migrations: [
          AppUpdateMigration(version: 1, name: 'one', action: () async {}),
          AppUpdateMigration(version: 3, name: 'three', action: () async {}),
        ],
      );

      await expectLater(runner.migrate(), throwsStateError);
    });
  });

  group('currentAppUpdateMigrationVersion', () {
    // 备份会记录迁移链真实完成的版本，常量必须与迁移链末尾保持一致，
    // 否则应用会拒绝恢复自己生成的备份（见 docs/troubleshooting.md）。
    test('与已注册迁移链的最后一个版本一致', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final migrations = buildAppUpdateMigrations(prefs);

      expect(migrations.last.version, currentAppUpdateMigrationVersion);
    });

    test('新版本会清理旧 TTS 设置、模型与缓存', () async {
      SharedPreferences.setMockInitialValues({
        appUpdateMigrationVersionKey: 14,
        'tts_engine': 'piper',
        'tts_accent': 'uk',
        'tts_kokoro_voice_us': 'am_adam',
        'unrelated_preference': 'keep',
      });
      final prefs = await SharedPreferences.getInstance();
      final root = await Directory.systemTemp.createTemp('tts-migration-test-');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });
      final support = Directory('${root.path}/support')..createSync();
      final documents = Directory('${root.path}/documents')..createSync();
      final cache = Directory('${root.path}/cache')..createSync();
      final runner = AppUpdateMigrationRunner(
        prefs: prefs,
        migrations: buildAppUpdateMigrations(
          prefs,
          ttsSupportDirectory: support,
          ttsDocumentsDirectory: documents,
          ttsCacheDirectory: cache,
        ),
      );

      await runner.migrate();

      expect(prefs.getKeys().where((key) => key.startsWith('tts_')), isEmpty);
      expect(prefs.getString('unrelated_preference'), 'keep');
      expect(
        prefs.getInt(appUpdateMigrationVersionKey),
        currentAppUpdateMigrationVersion,
      );
    });
  });
}
