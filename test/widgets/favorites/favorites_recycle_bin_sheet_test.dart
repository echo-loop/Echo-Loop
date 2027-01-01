// 收藏回收站弹窗测试：混合展示、分类筛选，以及清空只作用于当前筛选范围。
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/database/daos/bookmark_dao.dart';
import 'package:echo_loop/database/daos/saved_sense_group_dao.dart';
import 'package:echo_loop/database/daos/saved_word_dao.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/widgets/favorites/favorites_recycle_bin_sheet.dart';

import '../../helpers/toast_helpers.dart';

class _MockBookmarkDao extends Mock implements BookmarkDao {}

class _MockSavedWordDao extends Mock implements SavedWordDao {}

class _MockSenseGroupDao extends Mock implements SavedSenseGroupDao {}

void main() {
  late _MockBookmarkDao bookmarkDao;
  late _MockSavedWordDao wordDao;
  late _MockSenseGroupDao senseGroupDao;

  setUpAll(() => registerFallbackValue(RecycleBinSortMode.timeDesc));

  setUp(() {
    bookmarkDao = _MockBookmarkDao();
    wordDao = _MockSavedWordDao();
    senseGroupDao = _MockSenseGroupDao();

    when(
      () => bookmarkDao.getDeletedBookmarks(sortMode: any(named: 'sortMode')),
    ).thenAnswer(
      (_) async => [
        BookmarkWithAudio(
          bookmark: Bookmark(
            id: 1,
            audioItemId: 'audio-1',
            sentenceText: 'A removed sentence.',
            startTime: 0,
            endTime: 3,
            createdAt: DateTime(2026, 1, 1),
            updatedAt: DateTime(2026, 1, 1),
            deletedAt: DateTime(2026, 1, 2),
            syncStatus: 0,
          ),
          audioName: 'Audio One',
        ),
      ],
    );
    when(() => wordDao.getDeletedWords(sortMode: any(named: 'sortMode')))
        .thenAnswer(
          (_) async => [
            SavedWord(
              id: 1,
              word: 'apple',
              practiceCount: 0,
              totalStudyMs: 0,
              viewedBack: false,
              createdAt: DateTime(2026, 1, 1),
              updatedAt: DateTime(2026, 1, 1),
              deletedAt: DateTime(2026, 1, 3),
              syncStatus: 0,
            ),
          ],
        );
    when(
      () =>
          senseGroupDao.getDeletedSenseGroups(sortMode: any(named: 'sortMode')),
    ).thenAnswer((_) async => []);
    when(bookmarkDao.permanentlyDeleteAllDeleted).thenAnswer((_) async {});
    when(wordDao.permanentlyDeleteAllDeleted).thenAnswer((_) async {
      when(() => wordDao.getDeletedWords(sortMode: any(named: 'sortMode')))
          .thenAnswer((_) async => []);
    });
    when(senseGroupDao.permanentlyDeleteAllDeleted).thenAnswer((_) async {});
  });

  Future<void> openSheet(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bookmarkDaoProvider.overrideWithValue(bookmarkDao),
          savedWordDaoProvider.overrideWithValue(wordDao),
          savedSenseGroupDaoProvider.overrideWithValue(senseGroupDao),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showFavoritesRecycleBinSheet(context: context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder filterChip(String id) =>
      find.byKey(ValueKey('recycle-bin-filter-$id'));

  testWidgets('默认混合展示，可按句子或词汇筛选', (tester) async {
    await openSheet(tester);
    expect(find.text('A removed sentence.'), findsOneWidget);
    expect(find.text('apple'), findsOneWidget);

    await tester.tap(filterChip('sentences'));
    await tester.pumpAndSettle();
    expect(find.text('A removed sentence.'), findsOneWidget);
    expect(find.text('apple'), findsNothing);

    await tester.tap(filterChip('vocabulary'));
    await tester.pumpAndSettle();
    expect(find.text('A removed sentence.'), findsNothing);
    expect(find.text('apple'), findsOneWidget);
  });

  testWidgets('永久删除失败时提示，条目回到列表', (tester) async {
    when(() => wordDao.permanentlyDeleteWord(any()))
        .thenAnswer((_) async => throw StateError('写入失败'));
    await openSheet(tester);

    await tester.drag(find.text('apple'), const Offset(-600, 0));
    await tester.pumpAndSettle();

    expect(find.text('apple'), findsOneWidget);
    await dismissToasts(tester);
  });

  testWidgets('筛选后清空只永久删除当前分类', (tester) async {
    await openSheet(tester);
    await tester.tap(filterChip('vocabulary'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.delete_sweep_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear All').last);
    await tester.pumpAndSettle();

    verify(wordDao.permanentlyDeleteAllDeleted).called(1);
    verify(senseGroupDao.permanentlyDeleteAllDeleted).called(1);
    verifyNever(bookmarkDao.permanentlyDeleteAllDeleted);

    await tester.tap(filterChip('all'));
    await tester.pumpAndSettle();
    expect(find.text('A removed sentence.'), findsOneWidget);
    expect(find.text('apple'), findsNothing);
  });
}
