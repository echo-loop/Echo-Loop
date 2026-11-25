// 资源库后台刷新测试：已有合集时重新加载应保留列表，只有没有内容时才显示加载占位。
import 'package:echo_loop/providers/collection_provider.dart';
import 'package:echo_loop/screens/collection_screen.dart';
import 'package:echo_loop/screens/library_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/mock_providers.dart';
import '../helpers/test_app.dart';

void main() {
  group('资源库后台刷新', () {
    testWidgets('已有合集时刷新保留列表，不替换为加载占位', (tester) async {
      await tester.pumpWidget(
        createTestScreen(
          const LibraryScreen(),
          overrides: [
            collectionListProvider.overrideWith(
              () => TestCollectionList(
                CollectionState(
                  rawCollections: [
                    createTestCollection(id: 'c1', name: '大英四听力真题'),
                  ],
                  isLoading: true,
                ),
              ),
            ),
          ],
        ),
      );
      await tester.pump();

      expect(find.byType(CollectionListView), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('没有内容时的加载显示加载占位', (tester) async {
      await tester.pumpWidget(
        createTestScreen(
          const LibraryScreen(),
          overrides: [
            collectionListProvider.overrideWith(
              () => TestCollectionList(const CollectionState(isLoading: true)),
            ),
          ],
        ),
      );
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(CollectionListView), findsNothing);
    });
  });
}
