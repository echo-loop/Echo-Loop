// 取消与恢复收藏后，持续被页面监听的待复习数量应立即更新。
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/models/sentence.dart';
import 'package:echo_loop/providers/favorite_sentence_lifecycle_provider.dart';
import 'package:echo_loop/providers/favorite_vocabulary_lifecycle_provider.dart';
import 'package:echo_loop/providers/learning_session/favorite_review_due_count_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    db = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    // 与收藏页按钮一样持续监听，验证的是失效后自动重算。
    container.listen(favoriteSentenceDueCountProvider, (_, _) {});
    container.listen(favoriteVocabularyDueCountProvider, (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<int> sentenceDue() =>
      container.read(favoriteSentenceDueCountProvider.future);
  Future<int> vocabularyDue() =>
      container.read(favoriteVocabularyDueCountProvider.future);

  test('取消收藏句子后待复习数量立即减少', () async {
    await db.audioItemDao.upsert(
      AudioItemsCompanion.insert(
        id: 'audio-1',
        name: 'Audio',
        audioPath: const Value('audio.mp3'),
        addedDate: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      ),
    );
    await container
        .read(favoriteSentenceLifecycleProvider)
        .save(
          'audio-1',
          Sentence(
            index: 0,
            text: 'Hello.',
            startTime: Duration.zero,
            endTime: const Duration(seconds: 2),
          ),
        );
    expect(await sentenceDue(), 1);

    final bookmark = (await db.bookmarkDao.getByAudioId('audio-1')).single;
    await container
        .read(favoriteSentenceLifecycleProvider)
        .removeBookmark(bookmark);

    expect(await sentenceDue(), 0);
  });

  test('取消收藏单词和意群后待复习数量立即减少，恢复后增加', () async {
    final lifecycle = container.read(favoriteVocabularyLifecycleProvider);
    await lifecycle.saveWord(word: 'stadium');
    await lifecycle.saveSenseGroup(
      phraseText: 'take off',
      displayText: 'take off',
    );
    expect(await vocabularyDue(), 2);

    await lifecycle.removeWord('stadium');
    expect(await vocabularyDue(), 1);

    await lifecycle.removeSenseGroup('take off');
    expect(await vocabularyDue(), 0);

    await lifecycle.restoreWord('stadium');
    expect(await vocabularyDue(), 1);
  });
}
