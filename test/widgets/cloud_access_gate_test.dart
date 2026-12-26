import 'dart:async';

import 'package:echo_loop/features/cloud_drive/cloud_failure.dart';
import 'package:echo_loop/features/cloud_drive/cloud_source.dart';
import 'package:echo_loop/features/media_readiness/media_provisioner.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/widgets/cloud_access_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

class _Drive extends Fake implements CloudSource {
  Completer<void>? gate;
  CloudFailure? failure;
  final checked = <String>[];

  @override
  Future<void> authorize(String accountId) async {
    checked.add(accountId);
    await gate?.future;
    final failure = this.failure;
    if (failure != null) throw failure;
  }
}

class _Ensurer extends Fake implements MediaEnsurer {
  final requested = <String>[];

  @override
  Future<void> ensure(String audioItemId) async => requested.add(audioItemId);
}

void main() {
  late _Drive drive;
  late _Ensurer ensurer;
  late List<bool> results;

  final cloudItem = AudioItem(
    id: 'item',
    name: '第一课.mp3',
    addedDate: DateTime(2026),
    podcastEpisodeGuid: 'cloud://baidu/1/2.mp3',
    podcastEnclosureUrl: 'cloud://baidu/1/2.mp3',
  );

  setUp(() {
    drive = _Drive();
    ensurer = _Ensurer();
    results = [];
  });

  Future<void> pumpGate(WidgetTester tester, AudioItem item) async {
    await tester.pumpWidget(
      createTestApp(
        Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () async =>
                results.add(await ensureCloudAccess(context, ref, item)),
            child: const Text('open'),
          ),
        ),
        overrides: [
          cloudSourcesProvider.overrideWithValue({'baidu': drive}),
          mediaEnsurerProvider.overrideWithValue(ensurer),
        ],
      ),
    );
  }

  testWidgets('非网盘素材与已下载的网盘素材直接放行，不检查授权', (tester) async {
    drive.failure = CloudFailure.authorization;
    for (final item in [
      cloudItem.copyWith(audioPath: 'audios/item.mp3'),
      cloudItem.copyWith(podcastEnclosureUrl: 'https://example.org/1.mp3'),
    ]) {
      await pumpGate(tester, item);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }
    expect(results, [true, true]);
    expect(drive.checked, isEmpty);
    expect(find.byType(BottomSheet), findsNothing);
  });

  for (final failure in [
    CloudFailure.authorization,
    CloudFailure.accountChanged,
  ]) {
    testWidgets('${failure.name} 时引导连接：取消不放行，连接成功后放行并下载', (tester) async {
      drive.failure = failure;
      await pumpGate(tester, cloudItem);

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(results, [false]);
      expect(ensurer.requested, isEmpty);

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      Navigator.pop(tester.element(find.byType(BottomSheet)), true);
      await tester.pumpAndSettle();
      expect(results, [false, true]);
      expect(ensurer.requested, ['item']);
      expect(drive.checked, ['1', '1']);
    });
  }

  testWidgets('网络失败不弹授权，放行后由目标页面展示下载失败', (tester) async {
    drive.failure = CloudFailure.network;
    await pumpGate(tester, cloudItem);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(results, [true]);
    expect(find.byType(BottomSheet), findsNothing);
    expect(ensurer.requested, ['item']);
  });

  testWidgets('检查期间重复点击只打开一次，长时间无响应按网络失败放行', (tester) async {
    drive.gate = Completer<void>();
    await pumpGate(tester, cloudItem);
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.tap(find.text('open'), warnIfMissed: false);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(drive.checked, ['1']);

    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(results, [true]);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
