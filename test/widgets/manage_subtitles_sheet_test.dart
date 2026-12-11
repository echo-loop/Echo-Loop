import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/podcast/podcast_transcript_downloader.dart';
import 'package:echo_loop/features/remote_config/remote_config.dart';
import 'package:echo_loop/features/remote_config/remote_config_providers.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/providers/audio_library_provider.dart';
import 'package:echo_loop/providers/collection_provider.dart';
import 'package:echo_loop/providers/tag_provider.dart';
import 'package:echo_loop/providers/listening_practice/listening_practice_provider.dart';
import 'package:echo_loop/providers/audio_engine/audio_engine_provider.dart';
import 'package:echo_loop/providers/learning_progress_provider.dart';
import 'package:echo_loop/providers/learning_settings_provider.dart';
import 'package:echo_loop/providers/learning_session/learning_session_provider.dart';
import 'package:echo_loop/providers/learning_session/blind_listen_player_provider.dart';
import 'package:echo_loop/providers/settings_provider.dart';
import 'package:echo_loop/providers/transcription_task_provider.dart';
import 'package:echo_loop/features/subscription/models/ai_quota_rejection.dart';
import 'package:echo_loop/features/subscription/providers/subscription_availability.dart';
import 'package:echo_loop/services/app_logger.dart';
import 'package:echo_loop/services/transcription_api_client.dart';
import 'package:echo_loop/utils/transcript_picker.dart';
import 'package:echo_loop/widgets/manage_subtitles_sheet.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_riverpod/misc.dart';

import '../helpers/svg_icon_finder.dart';

import '../helpers/mock_providers.dart';
import '../helpers/test_app.dart';

/// 可在字幕管理面板已打开后推送转录任务状态的测试 controller。
class _ManualTranscriptionTaskManager extends TestTranscriptionTaskManager {
  void emit(String audioId, TranscriptionTaskState taskState) {
    state = Map.of(state)..[audioId] = taskState;
  }
}

/// 播客 RSS 字幕内容（合法 SRT，可通过解析入库）。
const _podcastSrt = '1\n00:00:00,000 --> 00:00:01,000\nHello podcast\n';

/// 可预设返回内容或抛错、并记录请求地址的播客字幕下载器。
class _FakePodcastTranscriptDownloader extends PodcastTranscriptDownloader {
  _FakePodcastTranscriptDownloader({this.text = _podcastSrt, this.error});

  final String text;
  final Object? error;
  final List<String> requestedUrls = [];

  @override
  Future<String> download(
    String url, {
    required String format,
    CancelToken? cancelToken,
  }) async {
    requestedUrls.add(url);
    if (error case final e?) throw e;
    return text;
  }
}

/// 字幕选项卡片是否处于选中态（卡片为 InkWell，内含 radio 指示器图标）。
bool _isOptionSelected(String title) {
  final tile = find
      .ancestor(of: find.text(title), matching: find.byType(InkWell))
      .first;
  return find
      .descendant(of: tile, matching: find.byIcon(Icons.radio_button_checked))
      .evaluate()
      .isNotEmpty;
}

void main() {
  Session signedInSession() {
    final user = User(
      id: 'user-1',
      appMetadata: const {'provider': 'email'},
      userMetadata: const {},
      aud: 'authenticated',
      email: 'learner@example.com',
      createdAt: '2026-06-12T00:00:00.000Z',
    );
    return Session(
      accessToken: 'token',
      tokenType: 'bearer',
      user: user,
      refreshToken: 'refresh',
    );
  }

  group('ManageSubtitlesSheet', () {
    /// 构建弹窗测试 App（包含所有必要的 provider override）
    Widget buildSheet(
      AudioItem audioItem, {
      LearningProgressState? progressState,
      Session? session,
      AppSettingsState appSettingsState = const AppSettingsState(
        locale: Locale('en'),
      ),
      bool subscriptionPro = true,
      Future<TranscriptDecodeResult?> Function()? transcriptContentPicker,
      // 默认视为已提醒过「播客字幕可能不准确」，避免提醒弹窗打断无关用例；
      // 提醒相关用例显式传 false 并注入 prefs 以验证持久化。
      bool podcastTranscriptReminderShown = true,
      SharedPreferences? prefs,
      List<Override> extraOverrides = const [],
    }) {
      final libraryState = AudioLibraryState(audioItems: [audioItem]);
      return createTestApp(
        Builder(
          builder: (context) => ElevatedButton(
            onPressed: () {
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                builder: (_) => ManageSubtitlesSheet(
                  audioItem: audioItem,
                  transcriptContentPicker: transcriptContentPicker,
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
        overrides: dedupeOverrides([
          analyticsOverride(),
          appSettingsProvider.overrideWith(
            () => TestAppSettings(appSettingsState),
          ),
          audioLibraryProvider.overrideWith(
            () => TestAudioLibrary(libraryState),
          ),
          collectionListProvider.overrideWith(() => TestCollectionList()),
          tagListProvider.overrideWith(() => TestTagList()),
          listeningPracticeProvider.overrideWith(() => TestListeningPractice()),
          audioEngineProvider.overrideWith(() => TestAudioEngine()),
          learningProgressProvider.overrideWith(
            () => TestLearningProgressNotifier(
              progressState ?? const LearningProgressState(),
            ),
          ),
          learningSessionProvider.overrideWith(() => TestLearningSession()),
          blindListenPlayerProvider.overrideWith(() => TestBlindListenPlayer()),
          transcriptionTaskManagerProvider.overrideWith(
            () => TestTranscriptionTaskManager(),
          ),
          transcriptionApiClientProvider.overrideWith(
            (ref) => createTestTranscriptionApiClient(),
          ),
          supabaseSessionProvider.overrideWithValue(
            AsyncData<Session?>(session),
          ),
          // 已登录用户视为已解锁（Pro），使转录机制测试不被额度闸拦截。
          subscriptionEntitlementOverride(pro: subscriptionPro),
          ...learningSettingsOverrides(
            podcastTranscriptReminderShown: podcastTranscriptReminderShown,
            prefs: prefs,
          ),
          ...extraOverrides,
        ]),
      );
    }

    setUp(() {
      AppLogger.instance.clear();
    });

    group('初始状态', () {
      testWidgets('无字幕音频：显示两个 Radio 选项，无删除按钮', (tester) async {
        final item = createTestAudioItem(transcriptPath: null);
        await tester.pumpWidget(buildSheet(item));
        await tester.pumpAndSettle();

        // 打开弹窗
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        // 两个 Radio 选项
        expect(find.text('Local Upload'), findsOneWidget);
        expect(find.text('Cloud Transcription'), findsOneWidget);

        // 无删除按钮
        expect(find.byTooltip('Delete Subtitles'), findsNothing);
      });

      testWidgets('有本地字幕音频：显示编辑和中性色删除按钮', (tester) async {
        final item = createTestAudioItem().copyWith(
          transcriptSource: TranscriptSource.local,
        );
        await tester.pumpWidget(buildSheet(item));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        // 标题栏右侧依次显示编辑和删除按钮。
        expect(
          find.widgetWithText(TextButton, 'Edit subtitles'),
          findsOneWidget,
        );
        expect(svgIcon('assets/icon/edit.svg'), findsOneWidget);
        expect(find.byTooltip('Delete Subtitles'), findsOneWidget);

        final deleteButton = tester.widget<IconButton>(
          find.descendant(
            of: find.byTooltip('Delete Subtitles'),
            matching: find.byType(IconButton),
          ),
        );
        final theme = Theme.of(
          tester.element(find.byType(ManageSubtitlesSheet)),
        );
        expect(deleteButton.color, theme.colorScheme.onSurfaceVariant);
      });

      testWidgets('有 AI(en) 字幕音频：AI 同语言禁用', (tester) async {
        final item = createTestAudioItem().copyWith(
          transcriptSource: TranscriptSource.ai,
          transcriptLanguage: 'en',
        );
        await tester.pumpWidget(buildSheet(item));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        // 切换到 AI 选项
        await tester.tap(find.text('Cloud Transcription'));
        await tester.pumpAndSettle();

        // 切换语言到 English（与现有字幕语言相同）
        await tester.tap(find.text('English'));
        await tester.pumpAndSettle();

        // AI 选中 + en 选中 → 按钮显示"已使用该选项转录"
        expect(
          find.text('Already transcribed with this option'),
          findsAtLeast(1),
        );
      });
    });

    group('交互', () {
      testWidgets('切换 Radio 选项：按钮文字正确切换', (tester) async {
        final item = createTestAudioItem(transcriptPath: null);
        await tester.pumpWidget(buildSheet(item));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        // 无字幕时默认 AI → FilledButton 显示"开始转录"
        expect(
          find.widgetWithText(FilledButton, 'Start Transcription'),
          findsOneWidget,
        );

        // 切换到本地上传
        await tester.tap(find.text('Local Upload'));
        await tester.pumpAndSettle();

        // FilledButton 显示"上传字幕"
        expect(
          find.widgetWithText(FilledButton, 'Upload Subtitles'),
          findsOneWidget,
        );
      });

      testWidgets('删除按钮弹出确认对话框', (tester) async {
        final item = createTestAudioItem().copyWith(
          transcriptSource: TranscriptSource.local,
        );
        await tester.pumpWidget(buildSheet(item));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        // 点击删除图标按钮
        await tester.tap(find.byTooltip('Delete Subtitles'));
        await tester.pumpAndSettle();

        // 确认对话框出现
        expect(
          find.text('Are you sure you want to delete the subtitles?'),
          findsOneWidget,
        );
        expect(find.text('Cancel'), findsOneWidget);
        expect(find.text('Delete'), findsOneWidget);
      });

      testWidgets('取消删除不影响状态', (tester) async {
        final item = createTestAudioItem().copyWith(
          transcriptSource: TranscriptSource.local,
        );
        await tester.pumpWidget(buildSheet(item));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Delete Subtitles'));
        await tester.pumpAndSettle();

        // 点击取消
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // 删除按钮仍在（状态不变）
        expect(find.byTooltip('Delete Subtitles'), findsOneWidget);
      });

      testWidgets('AI(en) 已转录 + 选中 auto → 按钮可点击', (tester) async {
        final item = createTestAudioItem().copyWith(
          transcriptSource: TranscriptSource.ai,
          transcriptLanguage: 'en',
        );
        await tester.pumpWidget(buildSheet(item));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        // 切换到 AI 选项
        await tester.tap(find.text('Cloud Transcription'));
        await tester.pumpAndSettle();

        // 切换到 auto（与已转录的 en 不同）→ 按钮可点击
        await tester.tap(find.text('English'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Auto Detect'));
        await tester.pumpAndSettle();

        final filledButton = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Start Transcription'),
        );
        expect(filledButton.onPressed, isNotNull);
      });

      testWidgets('未登录点击 AI 转录时显示登录弹窗', (tester) async {
        final item = createTestAudioItem(transcriptPath: null);
        await tester.pumpWidget(buildSheet(item));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.widgetWithText(FilledButton, 'Start Transcription'),
        );
        await tester.pumpAndSettle();

        expect(find.text('Sign in to use AI transcription'), findsOneWidget);
        expect(
          find.textContaining(
            'AI transcription uses the cloud transcription service',
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Sign in to use AI transcription'), findsNothing);
      });

      testWidgets('后端转录额度用尽时清状态并显示额度提示', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(480, 844);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final item = createTestAudioItem(transcriptPath: null);
        final manager = _ManualTranscriptionTaskManager();
        await tester.pumpWidget(
          buildSheet(
            item,
            session: signedInSession(),
            subscriptionPro: false,
            extraOverrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              transcriptionTaskManagerProvider.overrideWith(() => manager),
              subscriptionAvailabilityProvider.overrideWithValue(true),
            ],
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        manager.emit(
          item.id,
          const TranscriptionQuotaExceeded(
            reason: AiQuotaRejectionReason.unsupportedForFreePlan,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text("The free plan doesn't support AI subtitle transcription"),
          findsOneWidget,
        );
        expect(manager.getTaskState(item.id), isA<TranscriptionIdle>());

        await tester.tap(find.text('Got it'));
        await tester.pumpAndSettle();
        expect(find.byType(ManageSubtitlesSheet), findsOneWidget);

        final localResetAt = DateTime(2030, 12, 15, 8, 30);
        manager.emit(
          item.id,
          TranscriptionQuotaExceeded(
            rejection: AiQuotaRejection(
              plan: 'free',
              resetAt: localResetAt.toUtc(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Not enough AI credits'), findsOneWidget);
        expect(find.text('Current plan'), findsOneWidget);
        expect(find.text('Free plan'), findsOneWidget);
        expect(find.text('Next reset'), findsOneWidget);
        expect(
          find.textContaining(RegExp(r'Dec 15.*8:30[ \u00a0\u202f]AM')),
          findsOneWidget,
        );
        expect(find.text('Upgrade Now'), findsOneWidget);
        final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
        final usageButton = find.widgetWithText(TextButton, 'View usage');
        expect(
          find.descendant(
            of: find.byWidget(dialog.title!),
            matching: usageButton,
          ),
          findsOneWidget,
        );
        final usageRight = tester.getTopRight(find.text('View usage')).dx;
        final upgradeRight = tester
            .getTopRight(find.widgetWithText(FilledButton, 'Upgrade Now'))
            .dx;
        final contentRight = tester
            .getTopRight(find.byWidget(dialog.content!))
            .dx;
        expect(usageRight, closeTo(upgradeRight, 0.5));
        expect(usageRight, closeTo(contentRight, 0.5));
        await tester.tap(find.text('Got it'));
        await tester.pumpAndSettle();

        manager.emit(
          item.id,
          TranscriptionQuotaExceeded(
            rejection: AiQuotaRejection(
              plan: 'plus',
              resetAt: localResetAt.toUtc(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Plus plan'), findsOneWidget);
        expect(find.text('Next reset'), findsOneWidget);
        expect(
          find.text('You can use AI again after your credits reset.'),
          findsOneWidget,
        );
        expect(find.text('View usage'), findsOneWidget);
        expect(find.text('Upgrade Now'), findsNothing);
        await tester.tap(find.text('Got it'));
        await tester.pumpAndSettle();

        manager.emit(
          item.id,
          TranscriptionQuotaExceeded(
            rejection: AiQuotaRejection(
              reason: AiQuotaRejectionReason.featureDisabled,
              plan: 'plus',
              resetAt: localResetAt.toUtc(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Plus plan'), findsOneWidget);
        expect(find.text('Next reset'), findsNothing);
        expect(find.text('View usage'), findsOneWidget);
        expect(find.text('Upgrade Now'), findsNothing);
        expect(find.widgetWithText(FilledButton, 'Got it'), findsOneWidget);
      });

      testWidgets('服务端文件超限时显示本地化的 25MB 提示', (tester) async {
        final item = createTestAudioItem(transcriptPath: null);
        final manager = _ManualTranscriptionTaskManager();
        await tester.pumpWidget(
          buildSheet(
            item,
            extraOverrides: [
              transcriptionTaskManagerProvider.overrideWith(() => manager),
            ],
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        manager.emit(
          item.id,
          const TranscriptionFailed(message: 'fileTooLarge'),
        );
        await tester.pumpAndSettle();

        expect(find.text('File too large (max 25MB)'), findsOneWidget);
      });

      testWidgets('AI 转录读取远程时长限制并在弹窗内显示错误提示', (tester) async {
        final item = createTestAudioItem(totalDuration: 2 * 60)
            .copyWith(transcriptSource: TranscriptSource.local);
        await tester.pumpWidget(
          buildSheet(
            item,
            session: signedInSession(),
            extraOverrides: [
              remoteTranscriptionLimitsProvider.overrideWithValue(
                const RemoteTranscriptionLimits(maxDurationSeconds: 60),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.pump();

        await tester.tap(find.text('Cloud Transcription'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.widgetWithText(FilledButton, 'Start Transcription'),
        );
        await tester.pump();

        expect(
          find.textContaining('Audio too long (max 1 minutes)'),
          findsOneWidget,
        );
        expect(find.byType(SnackBar), findsNothing);

        await tester.pump(const Duration(seconds: 12));
        await tester.pumpAndSettle();

        expect(find.textContaining('Audio too long'), findsNothing);
      });

      testWidgets('大文件预压缩时显示音频压缩中状态', (tester) async {
        final item = createTestAudioItem();
        await tester.pumpWidget(
          buildSheet(
            item,
            extraOverrides: [
              transcriptionTaskManagerProvider.overrideWith(
                () => TestTranscriptionTaskManager({
                  item.id: const TranscriptionCompressing(),
                }),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        // 压缩态的进度条是不定态动画，不能等待 settle。
        await tester.pump();

        expect(find.text('Compressing audio...'), findsOneWidget);
        expect(find.byIcon(Icons.compress), findsOneWidget);
      });

      testWidgets('本地上传失败时完整显示错误并写入日志', (tester) async {
        const failurePath =
            '/private/var/mobile/Containers/Shared/AppGroup/subtitle.srt';
        final item = createTestAudioItem(transcriptPath: null);
        await tester.pumpWidget(
          buildSheet(
            item,
            transcriptContentPicker: () async =>
                throw const FileSystemException(
                  'Operation not permitted',
                  failurePath,
                  OSError('Permission denied', 1),
                ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Local Upload'));
        await tester.pumpAndSettle();

        await runZoned<Future<void>>(() async {
          await tester.tap(
            find.widgetWithText(FilledButton, 'Upload Subtitles'),
          );
          await tester.pump();
        }, zoneSpecification: ZoneSpecification(print: (_, _, _, _) {}));

        expect(find.textContaining(failurePath), findsOneWidget);
        expect(find.textContaining('Operation not permitted'), findsOneWidget);

        final logLines = AppLogger.instance.entries.map((e) => e.toString());
        expect(
          logLines,
          contains(
            allOf(
              contains('[SubtitleUpload] failed local upload'),
              contains('errorType=FileSystemException'),
              contains(failurePath),
            ),
          ),
        );

        await tester.pump(const Duration(seconds: 12));
        await tester.pumpAndSettle();
      });

      testWidgets('本地上传成功时日志记录解码字符集', (tester) async {
        final item = createTestAudioItem(transcriptPath: null);
        await tester.pumpWidget(
          buildSheet(
            item,
            transcriptContentPicker: () async => const TranscriptDecodeResult(
              text: '1\n00:00:00,000 --> 00:00:01,000\n你好\n',
              charset: 'gb18030',
            ),
            extraOverrides: [
              audioItemDaoProvider.overrideWithValue(TestAudioItemDao()),
            ],
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Local Upload'));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Upload Subtitles'));
        await tester.pumpAndSettle();

        final logLines = AppLogger.instance.entries.map((e) => e.toString());
        expect(
          logLines,
          contains(
            allOf(
              contains('[SubtitleUpload] picked transcript'),
              contains('charset=gb18030'),
            ),
          ),
        );
      });
    });

    group('删除字幕警告', () {
      testWidgets('删除确认显示收藏句子警告', (tester) async {
        final item = createTestAudioItem().copyWith(
          transcriptSource: TranscriptSource.local,
        );
        await tester.pumpWidget(buildSheet(item));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Delete Subtitles'));
        await tester.pumpAndSettle();

        // 显示收藏句子删除警告
        expect(
          find.text(
            'Deleting the subtitles will also clear all saved sentences and learning progress of this audio.',
          ),
          findsOneWidget,
        );
      });
    });

    group('语言选择 UI', () {
      testWidgets('AI 选中时显示语言选择', (tester) async {
        final item = createTestAudioItem(transcriptPath: null);
        await tester.pumpWidget(buildSheet(item));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        // 无字幕时默认选中 AI → 语言选择显示
        expect(find.text('Select Language'), findsOneWidget);

        // 切换到本地上传 → 语言选择隐藏
        await tester.tap(find.text('Local Upload'));
        await tester.pumpAndSettle();

        expect(find.text('Select Language'), findsNothing);
      });

      testWidgets('本地上传选中时隐藏语言选择', (tester) async {
        final item = createTestAudioItem(transcriptPath: null);
        await tester.pumpWidget(buildSheet(item));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        // 切换到 AI
        await tester.tap(find.text('Cloud Transcription'));
        await tester.pumpAndSettle();
        expect(find.text('Select Language'), findsOneWidget);

        // 切换回本地上传
        await tester.tap(find.text('Local Upload'));
        await tester.pumpAndSettle();

        // 语言选择隐藏
        expect(find.text('Select Language'), findsNothing);
      });
    });

    group('自动合并短句开关', () {
      testWidgets('AI 选中时显示开关，默认关闭，仅本地上传时隐藏', (tester) async {
        final item = createTestAudioItem(transcriptPath: null);
        await tester.pumpWidget(buildSheet(item));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        // 无字幕默认 AI → 开关显示且默认关闭
        expect(find.text('Merge short sentences'), findsOneWidget);
        final sw = tester.widget<Switch>(find.byType(Switch));
        expect(sw.value, isFalse);

        // 切换到本地上传 → 开关隐藏
        await tester.tap(find.text('Local Upload'));
        await tester.pumpAndSettle();
        expect(find.text('Merge short sentences'), findsNothing);
      });

      testWidgets('点击开关可切换为开启', (tester) async {
        final item = createTestAudioItem(transcriptPath: null);
        await tester.pumpWidget(buildSheet(item));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();

        expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      });

      testWidgets('已保存开启时，首次打开弹窗显示开启', (tester) async {
        final item = createTestAudioItem(transcriptPath: null);
        await tester.pumpWidget(
          buildSheet(
            item,
            appSettingsState: const AppSettingsState(
              locale: Locale('en'),
              aiTranscriptionAutoMergeEnabled: true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('Merge short sentences'), findsOneWidget);
        expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      });
    });

    group('播客字幕下载', () {
      const podcastUrl = 'https://example.com/episode.srt';

      AudioItem podcastItem({required bool hasTranscript}) {
        return createTestAudioItem(
          transcriptPath: hasTranscript ? 'transcripts/test.srt' : null,
        ).copyWith(
          podcastTranscriptUrl: podcastUrl,
          podcastTranscriptFormat: 'srt',
        );
      }

      testWidgets('无字幕地址：不显示下载播客字幕选项', (tester) async {
        final item = createTestAudioItem(transcriptPath: null);
        await tester.pumpWidget(buildSheet(item));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('Download Podcast Subtitles'), findsNothing);
      });

      testWidgets('有字幕地址：默认选中 AI 转录，播客字幕需用户主动选择', (tester) async {
        final item = podcastItem(hasTranscript: false);
        await tester.pumpWidget(buildSheet(item));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('Download Podcast Subtitles'), findsOneWidget);
        expect(_isOptionSelected('Download Podcast Subtitles'), isFalse);
        expect(_isOptionSelected('Cloud Transcription'), isTrue);
      });

      testWidgets('选择播客字幕后下载入库，成功后关闭弹窗', (tester) async {
        final item = podcastItem(hasTranscript: false);
        final downloader = _FakePodcastTranscriptDownloader();
        final dao = TestAudioItemDao();
        await tester.pumpWidget(
          buildSheet(
            item,
            extraOverrides: [
              podcastTranscriptDownloaderProvider.overrideWithValue(downloader),
              audioItemDaoProvider.overrideWithValue(dao),
            ],
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('Download Podcast Subtitles'), findsOneWidget);
        await tester.tap(find.text('Download Podcast Subtitles'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Download Subtitles'),
        );
        await tester.pumpAndSettle();

        expect(downloader.requestedUrls, [podcastUrl]);
        expect(dao.transcriptSrtStore[item.id], contains('Hello podcast'));
        expect(find.byType(ManageSubtitlesSheet), findsNothing);
      });

      testWidgets('已有字幕：覆盖确认取消后不发起下载', (tester) async {
        final item = podcastItem(hasTranscript: true);
        final downloader = _FakePodcastTranscriptDownloader();
        await tester.pumpWidget(
          buildSheet(
            item,
            extraOverrides: [
              podcastTranscriptDownloaderProvider.overrideWithValue(downloader),
              audioItemDaoProvider.overrideWithValue(TestAudioItemDao()),
            ],
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Download Podcast Subtitles'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Download Subtitles'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Overwrite existing subtitles?'), findsOneWidget);

        await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
        await tester.pumpAndSettle();

        expect(downloader.requestedUrls, isEmpty);
        expect(find.byType(ManageSubtitlesSheet), findsOneWidget);
      });

      testWidgets('已有字幕：确认覆盖后替换为播客字幕', (tester) async {
        final item = podcastItem(hasTranscript: true);
        final downloader = _FakePodcastTranscriptDownloader();
        final dao = TestAudioItemDao();
        await tester.pumpWidget(
          buildSheet(
            item,
            extraOverrides: [
              podcastTranscriptDownloaderProvider.overrideWithValue(downloader),
              audioItemDaoProvider.overrideWithValue(dao),
            ],
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Download Podcast Subtitles'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Download Subtitles'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Overwrite'));
        await tester.pumpAndSettle();

        expect(downloader.requestedUrls, [podcastUrl]);
        expect(dao.transcriptSrtStore[item.id], contains('Hello podcast'));
      });

      testWidgets('下载失败：显示内联错误，弹窗保留且不改动字幕', (tester) async {
        final item = podcastItem(hasTranscript: false);
        final downloader = _FakePodcastTranscriptDownloader(
          error: const PodcastTranscriptException('HTTP 500'),
        );
        final dao = TestAudioItemDao();
        await tester.pumpWidget(
          buildSheet(
            item,
            extraOverrides: [
              podcastTranscriptDownloaderProvider.overrideWithValue(downloader),
              audioItemDaoProvider.overrideWithValue(dao),
            ],
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Download Podcast Subtitles'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Download Subtitles'),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Failed to download subtitles'),
          findsOneWidget,
        );
        expect(find.textContaining('HTTP 500'), findsOneWidget);
        expect(find.byType(ManageSubtitlesSheet), findsOneWidget);
        expect(dao.transcriptSrtStore[item.id], isNull);

        // 内联错误 5 秒后自动消失，等待计时器结束避免残留。
        await tester.pump(const Duration(seconds: 12));
        await tester.pumpAndSettle();
      });

      testWidgets('下载到空字幕：提示为空且不入库', (tester) async {
        final item = podcastItem(hasTranscript: false);
        final dao = TestAudioItemDao();
        await tester.pumpWidget(
          buildSheet(
            item,
            extraOverrides: [
              podcastTranscriptDownloaderProvider.overrideWithValue(
                _FakePodcastTranscriptDownloader(text: ''),
              ),
              audioItemDaoProvider.overrideWithValue(dao),
            ],
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Download Podcast Subtitles'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Download Subtitles'),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('no subtitle entries found'),
          findsOneWidget,
        );
        expect(dao.transcriptSrtStore[item.id], isNull);

        await tester.pump(const Duration(seconds: 12));
        await tester.pumpAndSettle();
      });

      testWidgets('首次下载播客字幕：先弹一次性提醒，点知道了后才下载并记录已提醒', (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final item = podcastItem(hasTranscript: false);
        final downloader = _FakePodcastTranscriptDownloader();
        final dao = TestAudioItemDao();
        await tester.pumpWidget(
          buildSheet(
            item,
            podcastTranscriptReminderShown: false,
            prefs: prefs,
            extraOverrides: [
              podcastTranscriptDownloaderProvider.overrideWithValue(downloader),
              audioItemDaoProvider.overrideWithValue(dao),
            ],
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Download Podcast Subtitles'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Download Subtitles'),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Podcast subtitles may be inaccurate'),
          findsOneWidget,
        );
        expect(downloader.requestedUrls, isEmpty);

        await tester.tap(find.widgetWithText(FilledButton, 'Got it'));
        await tester.pumpAndSettle();

        expect(downloader.requestedUrls, [podcastUrl]);
        expect(dao.transcriptSrtStore[item.id], contains('Hello podcast'));
        expect(
          prefs.getBool(LearningSettingsKeys.podcastTranscriptReminderShown),
          isTrue,
        );
        expect(find.byType(ManageSubtitlesSheet), findsNothing);
      });

      testWidgets('已提醒过：再次下载播客字幕不再弹窗', (tester) async {
        final item = podcastItem(hasTranscript: false);
        final downloader = _FakePodcastTranscriptDownloader();
        final dao = TestAudioItemDao();
        await tester.pumpWidget(
          buildSheet(
            item,
            extraOverrides: [
              podcastTranscriptDownloaderProvider.overrideWithValue(downloader),
              audioItemDaoProvider.overrideWithValue(dao),
            ],
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Download Podcast Subtitles'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Download Subtitles'),
        );
        await tester.pumpAndSettle();

        expect(find.text('Podcast subtitles may be inaccurate'), findsNothing);
        expect(downloader.requestedUrls, [podcastUrl]);
      });
    });
  });
}
