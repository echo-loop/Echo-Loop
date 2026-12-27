// 商店截图数据集生成器（以 flutter test 运行，不属于常规测试）。
//
// 在电脑上生成一份完整的演示数据目录，由 shoot.py 复制进各台模拟器，保证所有
// 设备和语言的截图数据一致。用法见同目录 README.md。
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:echo_loop/data/demo_content.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/models/dictionary/dictionary_entry.dart';
import 'package:echo_loop/database/tables/study_time_owner_records.dart';
import 'package:echo_loop/models/sense_group_result.dart';
import 'package:echo_loop/services/demo_data_seeder.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:echo_loop/utils/sense_group_validate.dart';
import 'package:echo_loop/utils/text_normalize.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _targetLanguage = 'zh-CN';

/// 共享合集和播客的封面只能按网址加载，截图时由 shoot.py 在本机提供。
const _coverServer = 'http://127.0.0.1:8910';

/// 与 simulator.py 写入的每日目标一致。
const _goalMinutes = 40;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('生成商店截图数据集', () async {
    final env = Platform.environment;
    final output = Directory(_requiredEnv(env, 'FIXTURE_OUT'));
    final media = Directory(_requiredEnv(env, 'FIXTURE_MEDIA'));
    final locale = _requiredEnv(env, 'FIXTURE_LOCALE');
    final content = jsonDecode(
      await File('tool/store_screenshots/content.json').readAsString(),
    ) as Map<String, dynamic>;

    if (output.existsSync()) output.deleteSync(recursive: true);
    output.createSync(recursive: true);
    appDataDirectoryOverride = output;
    addTearDown(() => appDataDirectoryOverride = null);

    final db = AppDatabase(
      NativeDatabase(File(p.join(output.path, 'echo_loop_demo.db'))),
    );
    await DemoDataSeeder(db).seed();
    await _Fixture(db, output, media, content, locale).apply();
    // 合并 WAL，保证只复制主库文件也完整。
    await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
    await db.close();
  }, timeout: const Timeout(Duration(minutes: 5)));
}

String _requiredEnv(Map<String, String> env, String name) {
  final value = env[name];
  if (value == null || value.isEmpty) throw StateError('缺少环境变量 $name');
  return value;
}

class _Fixture {
  _Fixture(this.db, this.output, this.media, this.content, this.locale);

  final AppDatabase db;
  final Directory output;
  final Directory media;
  final Map<String, dynamic> content;
  final String locale;
  final DateTime now = DateTime.now();

  Future<void> apply() async {
    // 用真实语音替换种子写入的静音 WAV，文件名不变。
    for (var i = 0; i < demoAudios.length; i++) {
      final name = 'audio_${i + 1}.wav';
      await File(p.join(media.path, name))
          .copy(p.join(output.path, 'demo', name));
      await _writeWordTimestamps(demoAudios[i].id, [
        for (final s in demoAudios[i].sentences)
          (s.startTime, s.endTime, s.text),
      ]);
    }
    await _seedCollections();
    await _seedVideo();
    await _moveDemoAudios();
    await _seedTodayNewWords();
    await _seedAiCache();
  }

  Future<void> _seedCollections() async {
    final covers = Directory(p.join(output.path, 'collection_covers'));
    await covers.create();
    for (final raw in content['collections'] as List<dynamic>) {
      final item = raw as Map<String, dynamic>;
      final id = item['id'] as String;
      final coverName = '${item['cover']}.jpg';
      await File(p.join(media.path, 'covers', coverName))
          .copy(p.join(covers.path, coverName));
      final created = now.subtract(Duration(days: item['daysAgo'] as int));
      final source = item['source'] as String? ?? 'local';
      final name = item[locale] as String;
      final coverUrl = '$_coverServer/$coverName';
      final feedUrl = 'https://example.com/$id.xml';
      await db
          .into(db.collections)
          .insertOnConflictUpdate(
            CollectionsCompanion.insert(
              id: id,
              name: name,
              createdDate: created,
              updatedAt: created,
              source: Value(source),
              // 各来源只填列表展示和跳过后台刷新所需的字段。
              localCoverPath: source == 'local' || source == 'cloudDrive'
                  ? Value('collection_covers/$coverName')
                  : const Value.absent(),
              coverUrl: source == 'community' || source == 'podcast'
                  ? Value(coverUrl)
                  : const Value.absent(),
              remoteId: source == 'community'
                  ? Value(id)
                  : const Value.absent(),
              podcastFeedUrl: source == 'podcast'
                  ? Value(feedUrl)
                  : const Value.absent(),
              podcastMetaJson: source == 'podcast'
                  ? Value(
                      jsonEncode({
                        'title': name,
                        'feedUrl': feedUrl,
                        'imageUrl': coverUrl,
                      }),
                    )
                  : const Value.absent(),
              cloudProvider: source == 'cloudDrive'
                  ? const Value('baidu')
                  : const Value.absent(),
              cloudAccountId: source == 'cloudDrive'
                  ? const Value('demo')
                  : const Value.absent(),
              cloudFolderPath: source == 'cloudDrive'
                  ? Value('/$name')
                  : const Value.absent(),
              podcastLastRefreshedAt:
                  source == 'podcast' || source == 'cloudDrive'
                  ? Value(now)
                  : const Value.absent(),
            ),
          );
      final items = item['items'] as List<dynamic>? ?? const [];
      for (final (index, row) in items.indexed) {
        final fields = row as List<dynamic>;
        await _insertMedia(
          id: '$id-$index',
          title: fields[0] as String,
          path: 'demo/audio_${index % demoAudios.length + 1}.wav',
          duration: fields[1] as int,
          sentenceCount: fields[2] as int,
          wordCount: fields[3] as int,
          difficulty: fields[4] as String,
          srt: demoAudios[index % demoAudios.length].toSrt(),
          collectionId: id,
          sortOrder: index,
          added: created,
        );
        await _copyProgress(demoAudios[fields[5] as int].id, '$id-$index');
      }
    }
  }

  Future<void> _seedVideo() async {
    final video = content['video'] as Map<String, dynamic>;
    final id = video['id'] as String;
    final sentences = [
      for (final raw in video['sentences'] as List<dynamic>)
        if (raw case [final num start, final num end, final String text])
          DemoSentence(start.toDouble(), end.toDouble(), text),
    ];
    final meta = DemoAudioMeta(
      id: id,
      title: video['title'] as String,
      durationSeconds: 35,
      difficulty: 1,
      currentStage: 'firstLearn',
      currentSubStage: 'listenAndRepeat',
      sentences: sentences,
      bookmarkIndices: (video['bookmarks'] as List<dynamic>).cast<int>(),
    );
    await File(p.join(media.path, 'cafe.mp4'))
        .copy(p.join(output.path, 'demo', 'cafe.mp4'));
    await _insertMedia(
      id: id,
      title: meta.title,
      path: 'demo/cafe.mp4',
      duration: meta.durationSeconds,
      sentenceCount: meta.sentenceCount,
      wordCount: meta.wordCount,
      difficulty: 'A2',
      srt: meta.toSrt(),
      collectionId: 'shot-col-travel',
      sortOrder: -1,
      added: now.subtract(const Duration(days: 1)),
    );
    await _writeWordTimestamps(id, [
      for (final s in sentences) (s.startTime, s.endTime, s.text),
    ]);
    // 停在跟读一步：逐句精听可从已完成的步骤重新进入，两屏都能直接到达。
    final started = now.subtract(const Duration(days: 1));
    await db
        .into(db.learningProgresses)
        .insert(
          LearningProgressesCompanion.insert(
            audioItemId: id,
            currentStage: Value(meta.currentStage),
            currentSubStage: Value(meta.currentSubStage),
            currentStageStartedAt: Value(started),
            // 从配了解析的第 4 句继续精听。
            freePlayIntensiveListenSentenceIndex: const Value(3),
            freePlayBreakpointSavedAt: Value(now),
            updatedAt: now,
          ),
        );
    await db
        .into(db.stageCompletions)
        .insert(
          StageCompletionsCompanion.insert(
            audioItemId: id,
            stage: 'firstLearn',
            subStage: 'intensiveListen',
            completedAt: started,
            durationMs: const Value(180000),
          ),
        );
    // 收藏必须预置：未登录时在界面上收藏会弹出登录提示。
    for (final index in meta.bookmarkIndices) {
      final sentence = sentences[index];
      await db
          .into(db.bookmarks)
          .insert(
            BookmarksCompanion.insert(
              audioItemId: id,
              sentenceText: sentence.text,
              startTime: sentence.startTime,
              endTime: sentence.endTime,
              createdAt: started,
              updatedAt: now,
            ),
          );
    }
  }

  /// 复用演示音频的学习进度和完成历史，让列表呈现不同的完成度。
  Future<void> _copyProgress(String sourceId, String targetId) async {
    final progress = await (db.select(
      db.learningProgresses,
    )..where((t) => t.audioItemId.equals(sourceId))).getSingle();
    await db
        .into(db.learningProgresses)
        .insert(progress.copyWith(audioItemId: targetId));
    final completions = await (db.select(
      db.stageCompletions,
    )..where((t) => t.audioItemId.equals(sourceId))).get();
    for (final completion in completions) {
      await db
          .into(db.stageCompletions)
          .insert(
            completion
                .toCompanion(false)
                .copyWith(
                  id: const Value.absent(),
                  audioItemId: Value(targetId),
                ),
          );
    }
  }

  /// 种子把 5 篇演示音频放在同一合集；分散后学习页的封面不再千篇一律。
  Future<void> _moveDemoAudios() async {
    final targets = content['demoAudioCollections'] as Map<String, dynamic>;
    for (final MapEntry(key: id, value: collectionId) in targets.entries) {
      await (db.update(
        db.collectionAudioItems,
      )..where((t) => t.audioItemId.equals(id))).write(
        CollectionAudioItemsCompanion(
          collectionId: Value(collectionId as String),
        ),
      );
    }
  }

  Future<void> _seedTodayNewWords() async {
    final today = DateTime(now.year, now.month, now.day);
    final updated =
        await (db.update(db.studyTimeOwnerRecords)..where(
              (t) => t.date.equals(today) & t.stage.equals(studyTimeTotalStage),
            ))
            .write(
              StudyTimeOwnerRecordsCompanion(
                newWords: Value(content['todayNewWords'] as int),
              ),
            );
    expect(updated, 1);
    // 达到目标时长的日子记为已打卡，学习日历的打卡天数才不会是 0。
    await (db.update(db.dailyStudyRecords)..where(
          (t) => t.studyTimeMilliseconds.isBiggerOrEqualValue(
            _goalMinutes * 60000,
          ),
        ))
        .write(
          const DailyStudyRecordsCompanion(
            checkedInGoalMinutes: Value(_goalMinutes),
          ),
        );
    await (db.update(
      db.dailyStudyRecords,
    )..where((t) => t.date.equals(today))).write(
      DailyStudyRecordsCompanion(
        newWords: Value(content['todayNewWords'] as int),
      ),
    );
  }

  Future<void> _insertMedia({
    required String id,
    required String title,
    required String path,
    required int duration,
    required int sentenceCount,
    required int wordCount,
    required String difficulty,
    required String srt,
    required String collectionId,
    required int sortOrder,
    required DateTime added,
  }) async {
    await db
        .into(db.audioItems)
        .insert(
          AudioItemsCompanion.insert(
            id: id,
            name: title,
            audioPath: Value(path),
            transcriptSrt: Value(srt),
            transcriptSource: const Value(1),
            transcriptLanguage: const Value('en'),
            addedDate: added,
            totalDuration: Value(duration),
            sentenceCount: Value(sentenceCount),
            wordCount: Value(wordCount),
            difficulty: Value(difficulty),
            updatedAt: added,
          ),
        );
    await db
        .into(db.collectionAudioItems)
        .insert(
          CollectionAudioItemsCompanion.insert(
            collectionId: collectionId,
            audioItemId: id,
            sortOrder: Value(sortOrder),
            addedAt: added,
          ),
        );
  }

  /// 按字符长度把句子时间分给各个单词，供意群高亮和片段播放定位。
  Future<void> _writeWordTimestamps(
    String id,
    List<(double, double, String)> sentences,
  ) async {
    final words = <Map<String, Object>>[];
    for (final (start, end, text) in sentences) {
      final tokens = text.split(' ');
      final total = tokens.fold<int>(0, (sum, t) => sum + t.length + 1);
      var cursor = start;
      for (final token in tokens) {
        final next = cursor + (end - start) * (token.length + 1) / total;
        words.add({'word': token, 'startTime': cursor, 'endTime': next});
        cursor = next;
      }
    }
    await (db.update(db.audioItems)..where((t) => t.id.equals(id))).write(
      AudioItemsCompanion(
        wordTimestampsJson: Value(jsonEncode(words)),
        transcriptSource: const Value(1),
        transcriptLanguage: const Value('en'),
      ),
    );
  }

  /// 预置 AI 结果，截图时无需登录，也不消耗额度。
  Future<void> _seedAiCache() async {
    final texts = <String, List<String>>{
      for (final audio in demoAudios)
        audio.id: [for (final s in audio.sentences) s.text],
      (content['video'] as Map<String, dynamic>)['id'] as String: [
        for (final s
            in (content['video'] as Map<String, dynamic>)['sentences']
                as List<dynamic>)
          (s as List<dynamic>)[2] as String,
      ],
    };
    final cache = db.sentenceAiCacheDao;
    final translations = content['translations'] as Map<String, dynamic>;
    for (final MapEntry(key: id, value: raw) in translations.entries) {
      final sentences = texts[id]!;
      final translated = raw as List<dynamic>;
      expect(translated.length, sentences.length, reason: id);
      for (var i = 0; i < sentences.length; i++) {
        final translation = translated[i] as String?;
        if (translation == null) continue;
        final result = jsonEncode({'translation': translation});
        final previous = i == 0 ? null : sentences[i - 1];
        final next = i == sentences.length - 1 ? null : sentences[i + 1];
        for (final hash in {
          translationContextHash(sentences[i], previous: previous, next: next),
          translationContextHash(sentences[i]),
        }) {
          await cache.upsert(hash, 'translation_v2:$_targetLanguage', result);
        }
      }
    }
    final allTexts = texts.values.expand((t) => t).toSet();
    final groups = content['senseGroups'] as Map<String, dynamic>;
    for (final MapEntry(key: text, value: raw) in groups.entries) {
      expect(allTexts, contains(text));
      final result = SenseGroupResult.fromJson(raw as Map<String, dynamic>);
      expect(validateSenseGroupChunks(result.medium, text), isTrue);
      expect(validateSenseGroupChunks(result.fine, text), isTrue);
      await cache.upsert(
        hashText(text),
        'sense_groups',
        jsonEncode(result.toJson()),
      );
    }
    final analyses = content['analyses'] as Map<String, dynamic>;
    for (final MapEntry(key: text, value: raw) in analyses.entries) {
      expect(allTexts, contains(text));
      await cache.upsert(
        hashText(text),
        'analysis_v2:$_targetLanguage',
        jsonEncode(raw),
      );
    }
    final dictionary = content['dictionary'] as Map<String, dynamic>;
    for (final MapEntry(key: word, value: raw) in dictionary.entries) {
      final entry = DictionaryEntry.fromJson(raw as Map<String, dynamic>);
      await cache.upsert(
        hashText('$word|$_targetLanguage'),
        'ai_dictionary_v2',
        jsonEncode(entry.toJson()),
      );
    }
  }
}
