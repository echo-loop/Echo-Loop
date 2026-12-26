/// 标注模式内容视图（共享组件）
///
/// 将工具栏、句子文本和翻译/解析放入同一个滚动容器。
/// 内部管理意群全部逻辑：词级时间戳加载、AI 拆分请求、时间范围计算、播放。
///
/// 用于精听、难句补练、难句跟读和收藏复习页面。
library;

import 'dart:async';
import 'dart:ui';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/providers/auth_providers.dart';
import '../../features/auth/sign_in_required_dialog.dart';
import '../../features/chatbot/chatbot_flags.dart';
import '../../features/chatbot/sentence_passage.dart';
import '../../features/chatbot/widgets/sentence_chat_button.dart';
import '../../features/remote_config/remote_config.dart';
import '../../features/remote_config/remote_config_providers.dart';
import '../../features/subscription/widgets/ai_quota_exceeded_dialog.dart';
import '../../features/usage/usage_event.dart';
import '../../features/usage/usage_providers.dart';
import '../../database/providers.dart';
import '../../l10n/app_localizations.dart';
import '../../models/audio_item.dart' as app_model;
import '../../models/sense_group_result.dart';
import '../../models/sense_group_range_playback.dart';
import '../../models/sentence.dart';
import '../../models/speech_practice_models.dart';
import '../../models/word_timestamp.dart';
import '../../models/word_highlight_binding.dart';
import '../../providers/audio_sentences_provider.dart';
import '../../providers/learning_settings_provider.dart';
import '../../providers/sentence_ai_prewarm.dart';
import '../../providers/sentence_ai_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/word_highlight_provider.dart';
import '../../providers/saved_sense_group_provider.dart';
import '../../providers/sense_group_playback_speed_provider.dart';
import '../../providers/sense_group_range_playback_provider.dart';
import '../../services/app_logger.dart';
import '../app_toast.dart';
import '../../services/dictionary/ai_dictionary_source.dart';
import '../../theme/app_theme.dart';
import '../../utils/playback_speed.dart';
import '../../utils/sense_group_service.dart';
import '../../utils/text_normalize.dart';
import '../../utils/sense_group_timing.dart';
import '../dictionary/dictionary_panel_host.dart';
import '../../providers/new_user_guide_provider.dart';
import '../guide_flow.dart';
import '../media_readiness_toast.dart';
import 'sentence_annotation_card.dart';
import 'sense_group_action_bar.dart';
import '../selection/selection_toolbar.dart';
import 'sense_group_text.dart';

/// 用于 AI 自动预加载诊断的页面上下文。
class SentenceExplanationContext {
  const SentenceExplanationContext({required this.source, this.flowPhase});

  final String source;
  final String? flowPhase;
}

/// 完整的单句讲解视图。
///
/// 管理讲解正文、AI 翻译/解析、意群、缓存、认证与词典交互；不管理任务流程、
/// 播放会话、录音、句子进度或元信息行。
class SentenceExplanationView extends ConsumerStatefulWidget {
  /// 句子文本
  final String? text;

  /// AI 翻译/解析服务
  final SentenceAiNotifier? aiNotifier;

  /// 来源音频 ID（用于加载词级时间戳 + 词典弹窗）
  final String? audioItemId;

  /// 当前任务使用的原音播放位置来源；为空时只显示普通句子文本。
  final WordHighlightSource? wordHighlightSource;

  /// 当前句子索引
  final int? sentenceIndex;

  /// 调用方是否仍在异步解析当前句的 [sentenceIndex]。
  ///
  /// 收藏不存句子编号，需按收藏区间现算；解析完成前 [sentenceIndex] 为 null，
  /// 但这不代表"没有上下文"。翻译缓存 key 含前后句，此时自动与手动翻译都等编号
  /// 就绪再请求、预热也暂停，否则会先发一次无上下文请求、再发一次带上下文请求。
  /// 解析完成且定位不到来源句时传 false + null，按无上下文翻译。
  /// 预热目标的编号由调用方自行保证已就绪。
  final bool isSentenceIndexPending;

  /// 当前句子起始时间（毫秒）
  final int? sentenceStartMs;

  /// 当前句子结束时间（毫秒）
  final int? sentenceEndMs;

  /// 语音评估高亮片段（逐词绿/红标色）
  final List<SpeechTranscriptSegment>? highlightedSegments;

  /// 播放意群前停止主播放回调
  final VoidCallback? onStopMainPlayer;

  /// 当前会话注入的意群区间播放器；为空时保持原音频播放链路。
  final SenseGroupRangePlayback? senseGroupRangePlayback;

  /// 意群时间范围变化回调（精听播放按钮需要知道 timings）
  final void Function(List<SenseGroupTiming>? timings)? onTimingsChanged;

  /// 用户点击工具栏按钮（意群/翻译/解析）时触发，通知外部切换到手动模式
  final VoidCallback? onToolbarButtonTapped;

  /// 桌面端右键时请求句子菜单。
  final ValueChanged<Offset>? onContextMenuRequested;

  /// 是否启用新手引导（句子→意群→翻译→解析 showcase）。
  ///
  /// 默认 true。Free Player 单句模式用 PageView 预建相邻页时，必须仅对**当前页**
  /// 置 true：showcaseview 的 [Showcase] 一挂载即向全局注册，离屏页随 PageView
  /// 回收销毁时其注册回调会落在已 unmount 的 State 上而崩溃。
  final bool enableGuide;

  /// 工具栏与句子正文的横向内边距；解析内容面板仍保持满宽，由自身处理内边距。
  final double contentHorizontalPadding;

  /// 自动预加载的页面来源，仅用于诊断日志。
  final String? diagnosticSource;

  /// 调用方流程阶段，仅用于诊断日志，不参与调度。
  final String? diagnosticFlowPhase;

  final SentenceExplanationContext? explanationContext;
  final bool showTranscript;

  /// 当前页面是否是用户正在查看的句子。
  ///
  /// 分页器会保活相邻页面；从离屏页重新进入时，讲解滚动区必须回到顶部，
  /// 不能让上一轮阅读位置裁切工具栏。
  final bool isActiveSentence;

  /// AI 自动展示总开关覆盖；未传入时沿用全局学习任务设置。
  final bool? autoShowAiExplanation;

  /// AI 句子解析自动展示覆盖；未传入时沿用全局学习任务设置。
  final bool? autoShowAiAnalysis;

  /// AI 句子翻译自动展示覆盖；未传入时沿用全局学习任务设置。
  final bool? autoShowAiTranslation;

  /// AI 意群自动展示覆盖；未传入时沿用全局学习任务设置。
  final bool? autoShowAiSenseGroups;

  /// 当前卡片之后即将展示的卡片（按展示顺序）。
  ///
  /// 当前句为激活页且开启了 AI 自动展示时，后台预热这些卡片的翻译/解析/意群，
  /// 用户切换过去即可直接显示缓存结果。
  ///
  /// 只用于用户会按顺序逐张浏览、且每张卡片都直接展示 AI 结果的页面（难句跟读、
  /// 随心听精听模式、收藏句子复习）。逐句精听、难句复习先盲听，用户点「听不懂」才进入
  /// 讲解；句子讲解页是为查看某一句而打开，很少顺序往后滑。这些页面预热的大多是用户
  /// 不会看的句子，浪费额度，不应传入。
  final List<SentenceAiPrewarmTarget> prewarmTargets;

  const SentenceExplanationView({
    super.key,
    this.text,
    this.aiNotifier,
    this.audioItemId,
    this.wordHighlightSource,
    this.sentenceIndex,
    this.isSentenceIndexPending = false,
    this.sentenceStartMs,
    this.sentenceEndMs,
    this.highlightedSegments,
    this.onStopMainPlayer,
    this.senseGroupRangePlayback,
    this.onTimingsChanged,
    this.onToolbarButtonTapped,
    this.onContextMenuRequested,
    this.enableGuide = true,
    this.contentHorizontalPadding = 0,
    this.diagnosticSource,
    this.diagnosticFlowPhase,
    this.explanationContext,
    this.showTranscript = true,
    this.isActiveSentence = true,
    this.autoShowAiExplanation,
    this.autoShowAiAnalysis,
    this.autoShowAiTranslation,
    this.autoShowAiSenseGroups,
    this.prewarmTargets = const [],
  });

  @override
  ConsumerState<SentenceExplanationView> createState() =>
      _SentenceExplanationViewState();
}

class _SentenceExplanationViewState
    extends ConsumerState<SentenceExplanationView> {
  String get _text => widget.text ?? '';
  int? get _sentenceIndex => widget.sentenceIndex;
  int? get _sentenceStartMs => widget.sentenceStartMs;
  int? get _sentenceEndMs => widget.sentenceEndMs;
  String? get _diagnosticSource =>
      widget.explanationContext?.source ?? widget.diagnosticSource;
  String? get _diagnosticFlowPhase =>
      widget.explanationContext?.flowPhase ?? widget.diagnosticFlowPhase;

  WordHighlightBinding? get _wordHighlightBinding {
    final source = widget.wordHighlightSource;
    final startMs = _sentenceStartMs;
    final endMs = _sentenceEndMs;
    if (source == null || startMs == null || endMs == null) return null;
    final playingGroupIndex = _playingSenseGroupIndex;
    final timings = _senseGroupTimings;
    final activeRangeStartMs =
        playingGroupIndex != null &&
            timings != null &&
            playingGroupIndex < timings.length
        ? timings[playingGroupIndex].start.inMilliseconds
        : null;
    return WordHighlightBinding(
      source: source,
      sentenceStartMs: startMs,
      sentenceEndMs: endMs,
      activeRangeStartMs: activeRangeStartMs,
    );
  }

  /// 用于访问卡片 State 以构建外部工具栏
  GlobalKey<SentenceAnnotationCardState> _cardKey =
      GlobalKey<SentenceAnnotationCardState>();

  // 新手引导步骤 key —— 解析卡片三步巡览（句子 → 意群 → 解析）
  final GlobalKey _guideSentenceKey = GlobalKey();
  final GlobalKey _guideSenseGroupKey = GlobalKey();
  final GlobalKey _guideAnalysisKey = GlobalKey();

  /// 工具栏刷新通知器
  final _toolbarNotifier = RebuildNotifier();

  /// 讲解滚动位置由视图自身拥有，避免受 PageView / PageStorage 隐式恢复影响。
  final ScrollController _scrollController = ScrollController(
    keepScrollOffset: false,
  );

  int _scrollResetGeneration = 0;

  /// 意群数据服务
  final _sgService = SenseGroupService();

  // --- 意群数据状态 ---
  /// 与正文高亮组件共用同一份词级时间戳加载结果。
  List<WordTimestamp>? get _wordTimestamps {
    final audioItemId = widget.audioItemId;
    if (audioItemId == null) return null;
    return ref.read(wordTimestampsProvider(audioItemId)).value;
  }

  SenseGroupResult? _senseGroupResult;
  List<SenseGroupTiming>? _senseGroupTimings;

  /// 当前显示模式对应的 chunks（medium 或 fine）
  List<String>? _activeChunks;

  // --- 意群播放 UI 状态 ---
  int? _playingSenseGroupIndex;
  final Set<int> _playedSenseGroupIndices = {};

  /// 意群播放 generation（用于丢弃取消或重复点击后的迟到完成）。
  int _sgPlaybackGeneration = 0;

  /// 词典面板打开期间锁定意群快捷 lookup，避免同一快捷条重复触发查词。
  bool _senseGroupLookupLocked = false;
  DictionaryPanelHostState? _lookupLockHost;
  VoidCallback? _lookupLockListener;

  /// 缺少词级时间戳的提示时长。
  static const _wordTimestampsToastDuration = Duration(seconds: 4);

  /// 上次提示缺少词级时间戳的时间，防止连续点击叠多个 toast。
  DateTime? _wordTimestampsToastShownAt;

  /// quota 提醒弹窗是否正在展示，防止翻译/解析并发失败时叠多个弹窗。
  bool _isShowingAiQuotaDialog = false;

  // --- 意群快捷菜单 Overlay ---
  OverlayEntry? _actionBarOverlay;

  /// 快捷菜单当前指向的意群；菜单打开期间对应 badge 保持高亮。
  int? _selectedSenseGroupIndex;

  /// 快捷菜单是否正在显示速度选项（而非主操作）。
  bool _isChoosingSpeed = false;

  /// 本次按下的位置，用于识别拖动并关闭快捷菜单。
  Offset? _pointerDownPosition;

  /// 缓存预加载 generation counter（防竞态）
  int _preloadGeneration = 0;

  /// 句子编号待定期间发起的翻译请求在此等待，编号就绪时完成。
  Completer<void>? _sentenceIndexResolved;

  /// 自动预加载诊断去重键，避免 rebuild 重复记录同一判定。
  String? _autoLoadDiagnosticKey;

  // --- 意群流式状态 ---
  /// 当前意群流订阅（逐帧渐显 medium）
  StreamSubscription<(SenseGroupResult, List<SenseGroupTiming>)>? _sgSub;

  /// 意群流 Dio 取消令牌（切句/dispose 时中断底层请求）
  CancelToken? _sgCancel;

  /// medium 就绪信号：medium 流完（fine 开始或流结束）即完成 → 早释放拆意群按钮
  Completer<void>? _sgMediumReady;

  /// 全部就绪信号：流结束（含 final）或出错完成 → fine 已完整，供 medium→fine 切换 await
  Completer<void>? _sgAllDone;

  @override
  void initState() {
    super.initState();
    if (widget.isSentenceIndexPending) {
      _sentenceIndexResolved = Completer<void>();
    }
    _preloadCache();
    _schedulePrewarm();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _deferSenseGroupPlaybackCancellation();
    _sgSub?.cancel();
    _sgCancel?.cancel();
    _detachSenseGroupLookupLock(unlock: false);
    _removeActionBarOverlay();
    _toolbarNotifier.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(SentenceExplanationView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 自动展示设置变化时重建内部卡片，收起旧结果并取消旧卡片的 AI 流。
    if (widget.autoShowAiExplanation != oldWidget.autoShowAiExplanation ||
        widget.autoShowAiAnalysis != oldWidget.autoShowAiAnalysis ||
        widget.autoShowAiTranslation != oldWidget.autoShowAiTranslation ||
        widget.autoShowAiSenseGroups != oldWidget.autoShowAiSenseGroups) {
      _cardKey = GlobalKey<SentenceAnnotationCardState>();
      _resetSenseGroups();
      _dismissActionBar();
    }
    // 切句时重建 GlobalKey + 重置意群数据 + 关闭工具条
    if (_text != (oldWidget.text ?? '')) {
      _cardKey = GlobalKey<SentenceAnnotationCardState>();
      _resetSenseGroups();
      _dismissActionBar();
      _preloadCache();
    }
    // 音频切换时重新加载词级时间戳
    if (widget.audioItemId != oldWidget.audioItemId) {
      _resetSenseGroups();
    }
    if (!oldWidget.isSentenceIndexPending && widget.isSentenceIndexPending) {
      _sentenceIndexResolved ??= Completer<void>();
    }
    // 句子编号就绪：放行等待中的翻译请求，并按带上下文的缓存 key 重读本地翻译缓存。
    if (oldWidget.isSentenceIndexPending && !widget.isSentenceIndexPending) {
      _sentenceIndexResolved?.complete();
      _sentenceIndexResolved = null;
      _preloadCache();
    }
    if (_shouldResetScrollPosition(oldWidget)) {
      _resetScrollPosition();
    }
    if (_shouldRestartPrewarm(oldWidget)) {
      _schedulePrewarm();
    }
  }

  /// 按用户 AI 自动展示设置解析各功能是否自动加载；宿主覆盖优先于全局学习设置。
  SentenceAiPrewarmFeatures _autoShowFeatures(LearningSettings settings) {
    final explanation =
        widget.autoShowAiExplanation ?? settings.autoShowAiExplanation;
    return SentenceAiPrewarmFeatures(
      translation:
          explanation &&
          (widget.autoShowAiTranslation ?? settings.autoShowAiTranslation),
      analysis:
          explanation &&
          (widget.autoShowAiAnalysis ?? settings.autoShowAiAnalysis),
      senseGroups:
          explanation &&
          (widget.autoShowAiSenseGroups ?? settings.autoShowAiSenseGroups),
    );
  }

  /// 切句、重新激活、后续卡片或自动展示设置变化时重新调度预热。
  bool _shouldRestartPrewarm(SentenceExplanationView oldWidget) {
    if (!widget.isActiveSentence) return false;
    return !oldWidget.isActiveSentence ||
        _text != (oldWidget.text ?? '') ||
        widget.audioItemId != oldWidget.audioItemId ||
        widget.sentenceIndex != oldWidget.sentenceIndex ||
        widget.isSentenceIndexPending != oldWidget.isSentenceIndexPending ||
        widget.autoShowAiExplanation != oldWidget.autoShowAiExplanation ||
        widget.autoShowAiAnalysis != oldWidget.autoShowAiAnalysis ||
        widget.autoShowAiTranslation != oldWidget.autoShowAiTranslation ||
        widget.autoShowAiSenseGroups != oldWidget.autoShowAiSenseGroups ||
        !listEquals(widget.prewarmTargets, oldWidget.prewarmTargets);
  }

  /// 帧后启动后台预热：先等当前句（与卡片自动请求共享同一条流），再依次预热后续卡片。
  ///
  /// 仅激活页触发，离屏保活页不重复调度；未登录或未开启任何自动展示时不预热。
  /// 句子编号解析中时不预热，等编号就绪后由 [didUpdateWidget] 重新调度。
  void _schedulePrewarm() {
    if (!widget.isActiveSentence ||
        widget.isSentenceIndexPending ||
        widget.prewarmTargets.isEmpty) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !widget.isActiveSentence ||
          widget.isSentenceIndexPending) {
        return;
      }
      final features = _autoShowFeatures(ref.read(learningSettingsProvider));
      final accessToken = ref.read(supabaseSessionProvider).value?.accessToken;
      final skipReason = features.isEmpty
          ? 'allSettingsDisabled'
          : (accessToken == null || accessToken.isEmpty)
          ? 'missingAuth'
          : null;
      if (skipReason != null || accessToken == null) {
        AppLogger.log(
          'SentenceAiPrewarm',
          '跳过预热 source=${_diagnosticSource ?? 'unknown'} '
              'sentence=${_sentenceIndex ?? -1} reason=$skipReason',
        );
        return;
      }
      final nativeLanguage = ref.read(
        appSettingsProvider.select((s) => s.nativeLanguage),
      );
      unawaited(
        ref
            .read(sentenceAiPrewarmerProvider)
            .prewarm(
              [
                SentenceAiPrewarmTarget(
                  text: _text,
                  audioItemId: widget.audioItemId,
                  sentenceIndex: _sentenceIndex,
                ),
                ...widget.prewarmTargets,
              ],
              features: features,
              targetLanguage: nativeLanguage,
              accessToken: accessToken,
              source: _diagnosticSource ?? 'unknown',
            ),
      );
    });
  }

  /// 判断是否进入了新的讲解阅读会话。
  ///
  /// 仅切句或离屏页重新激活时归零；翻译、解析和意群的流式 rebuild 不应打断
  /// 用户正在阅读同一句时的滚动位置。
  bool _shouldResetScrollPosition(SentenceExplanationView oldWidget) {
    final sentenceChanged =
        widget.audioItemId != oldWidget.audioItemId ||
        _sentenceIndex != oldWidget.sentenceIndex ||
        _text != (oldWidget.text ?? '');
    final becameActive = widget.isActiveSentence && !oldWidget.isActiveSentence;
    return widget.isActiveSentence && (sentenceChanged || becameActive);
  }

  /// 将新激活句的工具栏和正文同步带回滚动区顶部。
  ///
  /// PageView 的子页可能尚未挂载 [ScrollPosition]。因此同步归零后保留一次
  /// 帧后兜底，并用 generation 与当前激活态隔离已过期的切句回调。
  void _resetScrollPosition() {
    final generation = ++_scrollResetGeneration;
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          generation != _scrollResetGeneration ||
          !widget.isActiveSentence ||
          !_scrollController.hasClients) {
        return;
      }
      _scrollController.jumpTo(0);
    });
  }

  /// 从共享字幕投影取当前句的前/后句文本（做翻译上下文）。
  ///
  /// 无来源音频 / 无句索引 / 越界（首、末句）均返回 null。仅取不可变的
  /// [Sentence.text]，前后句上下文进翻译缓存键（见 `getTranslationStream`）。
  (String?, String?) _neighborTexts(List<Sentence>? sentences) {
    final idx = _sentenceIndex;
    if (sentences == null || idx == null) return (null, null);
    String? at(int i) =>
        (i >= 0 && i < sentences.length) ? sentences[i].text : null;
    return (at(idx - 1), at(idx + 1));
  }

  /// 取翻译请求的前后句上下文；自动与手动翻译共用。
  ///
  /// 句子编号待定时先等其就绪，再按就绪后的编号取前后句，保证每句只按一个缓存 key 请求。
  Future<(String?, String?)> _resolveTranslationContext() async {
    final indexResolved = _sentenceIndexResolved;
    if (indexResolved != null) await indexResolved.future;
    final audioItemId = widget.audioItemId;
    if (audioItemId == null || audioItemId.isEmpty || _sentenceIndex == null) {
      return (null, null);
    }
    final sentences = await ref.read(
      audioSentencesProvider(audioItemId).future,
    );
    return _neighborTexts(sentences);
  }

  /// 从本地缓存预加载翻译/解析/意群数据
  ///
  /// 只查 L2 SQLite 并写入 L1 内存，不调用 L3 API。
  /// 始终执行预加载（开销可忽略），由 [LearningSettings.autoExpandCachedAnnotation]
  /// 在 build() 中控制是否将缓存数据透传给 card。
  Future<void> _preloadCache() async {
    final generation = ++_preloadGeneration;
    final ai = widget.aiNotifier ?? ref.read(sentenceAiNotifierProvider);
    if (ai == null) return;

    final nativeLanguage = ref.read(
      appSettingsProvider.select((s) => s.nativeLanguage),
    );

    // 取前后句上下文（翻译缓存键含上下文，须与 build/请求处一致）
    final audioItemId = widget.audioItemId;
    final sentences = (audioItemId != null && audioItemId.isNotEmpty)
        ? await ref.read(audioSentencesProvider(audioItemId).future)
        : null;
    if (!mounted || generation != _preloadGeneration) return;
    final (previousText, nextText) = _neighborTexts(sentences);

    // 预加载翻译和解析（结果通过 getCachedTranslation/getCachedAnalysis 透给 card）。
    // 编号解析中时上下文未定，跳过翻译，编号就绪后再预加载。
    final translationLoaded =
        !widget.isSentenceIndexPending &&
        await ai.preloadTranslationFromDb(
          _text,
          targetLanguage: nativeLanguage,
          previous: previousText,
          next: nextText,
        );
    final analysisLoaded = await ai.preloadAnalysisFromDb(
      _text,
      targetLanguage: nativeLanguage,
    );

    // 预加载意群并计算时间范围
    final sgLoaded = await ai.preloadSenseGroupsFromDb(_text);

    if (!mounted || generation != _preloadGeneration) return;
    // 进入卡片时缓存是否已就绪：开启自动展示却 miss，说明预热未完成或未命中同一缓存键，
    // 可结合 SentenceAiPrewarm / SentenceAI 日志中的 key 排查。
    AppLogger.log(
      'SentenceAiPrewarm',
      '进入卡片缓存状态 source=${_diagnosticSource ?? 'unknown'} '
          'sentence=${_sentenceIndex ?? -1} active=${widget.isActiveSentence} '
          'translationKey=${aiCacheLogKey(translationContextHash(_text, previous: previousText, next: nextText))} '
          'translation=${translationLoaded ? 'hit' : 'miss'} '
          'analysis=${analysisLoaded ? 'hit' : 'miss'} '
          'senseGroups=${sgLoaded ? 'hit' : 'miss'}',
    );

    if (sgLoaded) {
      final autoExpand = _autoShowFeatures(ref.read(learningSettingsProvider))
          .senseGroups;
      if (!autoExpand) return;
      final result = ai.getCachedSenseGroups(_text);
      if (result != null && result.medium.isNotEmpty) {
        final timings = _sgService.computeTimings(
          chunks: result.medium,
          wordTimestamps: _wordTimestamps ?? const [],
          sentenceStartMs: _sentenceStartMs ?? 0,
          sentenceEndMs: _sentenceEndMs ?? 0,
        );
        _senseGroupResult = result;
        _senseGroupTimings = timings;
        _activeChunks = result.medium;
        widget.onTimingsChanged?.call(timings);
      }
    }

    setState(() {});
  }

  /// 请求 AI 拆分意群（流式，作为 onRequestSenseGroups 传给 card）
  ///
  /// 返回的 Future 在 **medium 就绪**（medium 流完）时 settle——供拆意群按钮尽早释放、
  /// 让用户可交互 medium；fine 在后台继续流入 `_senseGroupResult`，medium→fine 切换由
  /// [_awaitSenseGroupFine] 协调加载态。逐帧 setState 使 chunk 随 prop 变化自上而下渐显。
  Future<void> _requestSenseGroups(SentenceAiRequestSource source) async {
    // 已有活跃流：复用其 medium 就绪信号（去重，避免重复起流）
    final activeReady = _sgMediumReady;
    if (activeReady != null && _sgSub != null) {
      return activeReady.future;
    }

    final startMs = _sentenceStartMs ?? 0;
    final endMs = _sentenceEndMs ?? 0;
    // 调用方可以显式注入测试或会话级 notifier；统一页面入口未注入时，
    // 必须回退到 Provider，避免工具栏请求回调为空而整组 AI 按钮被禁用。
    final ai = widget.aiNotifier ?? ref.read(sentenceAiNotifierProvider);
    if (ai == null) return;
    final accessToken = ref.read(supabaseSessionProvider).value?.accessToken;

    ref.read(usageTrackerProvider).record(UsageEvent.senseGroupTapped);

    final mediumReady = Completer<void>();
    final allDone = Completer<void>();
    final cancel = CancelToken();
    _sgMediumReady = mediumReady;
    _sgAllDone = allDone;
    _sgCancel = cancel;

    void completeAll() {
      if (!mediumReady.isCompleted) mediumReady.complete();
      if (!allDone.isCompleted) allDone.complete();
    }

    _sgSub = _sgService
        .streamSenseGroups(
          text: _text,
          ai: ai,
          accessToken: accessToken,
          sentenceStartMs: startMs,
          sentenceEndMs: endMs,
          wordTimestamps: _wordTimestamps,
          cancelToken: cancel,
        )
        .listen(
          (frame) {
            final (result, timings) = frame;
            // 空快照跳过，留 shimmer（仿流式解析）
            if (result.medium.isEmpty || !mounted) return;
            setState(() {
              _senseGroupResult = result;
              _senseGroupTimings = timings;
              _activeChunks = result.medium;
            });
            // fine 已开始 ⇒ medium 已流完（后端 medium→fine 顺序）→ 早释放按钮
            if (!mediumReady.isCompleted && result.fine.isNotEmpty) {
              mediumReady.complete();
            }
          },
          onError: (Object e, StackTrace st) {
            completeAll();
            _sgSub = null;
            if (!mounted) return;
            if (e is AiFeatureAuthRequiredException) {
              _showAiFeatureSignInDialog();
            } else if (e is AiFeatureQuotaExceededException) {
              unawaited(
                _showAiQuotaExceededDialog(
                  e,
                  force: source == SentenceAiRequestSource.userTap,
                ),
              );
            } else {
              AppLogger.log('SenseGroup', '请求意群失败: $e');
              final l10n = AppLocalizations.of(context);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    l10n?.senseGroupLoadFailed ??
                        'Chunking failed, please retry',
                  ),
                ),
              );
            }
          },
          onDone: () {
            // 流正常结束：medium/fine 均完整（缓存/校验/计费由 provider 负责）
            final result = _senseGroupResult;
            if (result != null && result.medium.isNotEmpty) {
              ref
                  .read(usageTrackerProvider)
                  .record(UsageEvent.senseGroupSucceeded);
              widget.onTimingsChanged?.call(_senseGroupTimings);
            }
            completeAll();
            _sgSub = null;
          },
          cancelOnError: true,
        );

    return mediumReady.future;
  }

  /// 等待 fine 意群就绪（供 card 在 medium→fine 且 fine 未就绪时 await，按钮自动显示加载）。
  ///
  /// fine 完整 = 意群流结束（后端 fine 在 medium 之后、done 之前全部流出）。流已结束或无活跃流
  /// （如缓存命中已含完整 fine）则立即返回。
  Future<void> _awaitSenseGroupFine() async {
    final done = _sgAllDone;
    if (done == null || done.isCompleted) return;
    await done.future;
  }

  /// 展示云端 AI 能力的登录引导弹窗。
  ///
  /// 只在确实需要请求 L3 API 且当前无 Supabase session 时出现；
  /// 已缓存的 L1/L2 结果不会触发登录门槛。
  Future<void> _showAiFeatureSignInDialog() async {
    final l10n = AppLocalizations.of(context);
    if (l10n == null) return;
    await ensureSignedInForAction(
      context: context,
      ref: ref,
      title: l10n.senseGroupSignInRequiredTitle,
      message: l10n.senseGroupSignInRequiredMessage,
    );
  }

  /// 已登录但未解锁 AI 功能时展示统一额度提示。
  Future<void> _showAiQuotaExceededDialog(
    AiFeatureQuotaExceededException error, {
    bool force = false,
  }) async {
    if (_isShowingAiQuotaDialog || !mounted) return;
    _isShowingAiQuotaDialog = true;
    try {
      await showAiQuotaExceededDialog(
        context: context,
        ref: ref,
        feature: error.feature,
        reason: error.reason,
        rejection: error.rejection,
        respectReminderCooldown: !force,
      );
    } finally {
      _isShowingAiQuotaDialog = false;
    }
  }

  /// 意群粒度切换回调
  void _handleModeChanged(List<String> chunks) {
    // 粒度变化后旧索引与菜单锚点均失效。
    _dismissActionBar();
    // 仅在确有意群试听时停止它。整句与意群共用同一区间播放对象，无条件 cancel
    // 会把正在播放的整句也停掉；意群生成/切换粒度不应打断句子自然播完。
    if (_playingSenseGroupIndex != null) {
      _stopSenseGroupPlayback();
    }

    if (chunks.isEmpty) {
      setState(() {
        _senseGroupTimings = null;
        _activeChunks = null;
      });
      widget.onTimingsChanged?.call(null);
    } else {
      _activeChunks = chunks;
      final timings = _sgService.computeTimings(
        chunks: chunks,
        wordTimestamps: _wordTimestamps ?? const [],
        sentenceStartMs: _sentenceStartMs ?? 0,
        sentenceEndMs: _sentenceEndMs ?? 0,
      );
      setState(() => _senseGroupTimings = timings);
      widget.onTimingsChanged?.call(timings);
    }
  }

  /// 点击意群播放
  Future<void> _handleTapSenseGroup(int index) async {
    final audioItemId = widget.audioItemId;
    final sentenceText = _text;
    final hasTiming = await _hasSenseGroupTiming();
    // 等待期间可能已切句，索引不再对应当前意群。
    if (!mounted ||
        widget.audioItemId != audioItemId ||
        _text != sentenceText) {
      return;
    }
    if (!hasTiming) {
      _showWordTimestampsMissingToast();
      return;
    }
    final timings = _senseGroupTimings;
    if (timings == null || index >= timings.length) return;

    // 停止主播放
    widget.onStopMainPlayer?.call();

    final timing = timings[index];
    final generation = ++_sgPlaybackGeneration;
    final speed = ref.read(senseGroupPlaybackSpeedProvider);
    final SenseGroupRangePlayback rangePlayback =
        widget.senseGroupRangePlayback ??
        ref.read(senseGroupRangePlaybackProvider);

    setState(() {
      _playingSenseGroupIndex = index;
      _playedSenseGroupIndices.add(index);
    });

    try {
      if (audioItemId == null) throw StateError('audio_item_missing');
      await rangePlayback.play(
        audioItemId,
        timing.start,
        timing.end,
        speed: speed,
      );
    } on StateError catch (error) {
      // 音频未加载到播放器（如文件未下载）是可预期的失败：提示用户并结束本次试听，
      // 不能让异步异常从点击回调里逃逸。
      AppLogger.log(
        'SentenceExplanation',
        'sense group playback unavailable audio=$audioItemId: $error',
      );
      if (mounted) {
        if (audioItemId != null) {
          showMediaReadinessToast(context, ref, audioItemId);
        } else {
          showAppToast(
            overlayState: Overlay.of(context),
            message: AppLocalizations.of(context)!.sentenceAudioUnavailable,
          );
        }
      }
    }

    if (mounted && _sgPlaybackGeneration == generation) {
      setState(() => _playingSenseGroupIndex = null);
    }
  }

  /// 意群是否有可信的播放时间。
  ///
  /// 导入的字幕只有自带词级时间戳时才能定位意群。AI 转录字幕的词级时间戳可能尚未
  /// 取回，沿用按词数均分的兜底，不在此拦截。
  Future<bool> _hasSenseGroupTiming() async {
    final audioItemId = widget.audioItemId;
    if (audioItemId == null) return true;
    final audioItem = await ref.read(audioItemDaoProvider).getById(audioItemId);
    if (!mounted) return false;
    if (audioItem == null ||
        audioItem.transcriptSource == app_model.TranscriptSource.ai.index) {
      return true;
    }
    final words = await ref.read(wordTimestampsProvider(audioItemId).future);
    return words != null && words.isNotEmpty;
  }

  /// 提示导入的字幕没有词级时间戳；提示仍在显示时不重复弹出。
  void _showWordTimestampsMissingToast() {
    final now = DateTime.now();
    final lastShownAt = _wordTimestampsToastShownAt;
    if (lastShownAt != null &&
        now.difference(lastShownAt) < _wordTimestampsToastDuration) {
      return;
    }
    _wordTimestampsToastShownAt = now;
    AppLogger.log(
      'SentenceExplanation',
      '字幕没有词级时间戳，不播放意群 audio=${widget.audioItemId}',
    );
    showAppToast(
      overlayState: Overlay.of(context, rootOverlay: true),
      message: AppLocalizations.of(context)!.senseGroupWordTimestampsMissing,
      duration: _wordTimestampsToastDuration,
    );
  }

  /// 停止意群播放
  void _stopSenseGroupPlayback() {
    _sgPlaybackGeneration++;
    unawaited(widget.senseGroupRangePlayback?.cancel());
    if (_playingSenseGroupIndex != null) {
      setState(() => _playingSenseGroupIndex = null);
    }
  }

  /// 将区间播放取消安排到当前 widget 生命周期之后。
  ///
  /// 媒体实现取消时会暂停 [MediaEngine] 并更新其 Riverpod 状态；在
  /// `dispose` / `didUpdateWidget` 同步调用会违反构建期状态变更约束。
  /// 旧 generation 会同步失效，因此延后一轮事件循环不会让旧意群重新生效。
  ///
  /// 整句与意群共用同一播放对象，仅在确有意群试听时取消；否则收藏复习切卡时，
  /// 旧背面销毁会停掉下一张卡刚开始播放的整句。
  void _deferSenseGroupPlaybackCancellation() {
    if (_playingSenseGroupIndex == null) return;
    final rangePlayback = widget.senseGroupRangePlayback;
    if (rangePlayback == null) return;
    scheduleMicrotask(() {
      unawaited(rangePlayback.cancel());
    });
  }

  /// 显示意群快捷菜单
  void _showActionBar(int index, Rect badgeRect) {
    _dismissActionBar();

    final chunks = _activeChunks ?? _senseGroupResult?.medium ?? [];
    if (index >= chunks.length) return;
    final chunk = chunks[index];
    final normalized = normalizeSenseGroupPhrase(chunk);

    _actionBarOverlay = OverlayEntry(
      builder: (context) {
        // 从 provider 获取收藏状态
        return Consumer(
          builder: (context, ref, _) {
            final savedTextsAsync = ref.watch(savedSenseGroupTextsProvider);
            final savedTexts = savedTextsAsync.value ?? {};
            final isSaved = savedTexts.contains(normalized);
            final l10n = AppLocalizations.of(context)!;
            final askAiEnabled = shouldShowAiChatAssistantEntry(
              chatbotEnabled: kChatbotEnabled,
              remoteEnabled: ref.read(
                remoteFeatureEnabledProvider(RemoteFeature.aiChatAssistant),
              ),
            );
            final speed = ref.watch(senseGroupPlaybackSpeedProvider);
            final mainActions = <SelectionToolbarAction>[
              SelectionToolbarAction(
                label: l10n.chatCopy,
                onPressed: () {
                  unawaited(
                    Clipboard.setData(ClipboardData(text: chunk.trim())),
                  );
                  _dismissActionBar();
                },
              ),
              SelectionToolbarAction(
                label: formatPlaybackSpeedLabel(speed),
                onPressed: () => _setChoosingSpeed(true),
              ),
              SelectionToolbarAction(
                label: isSaved
                    ? l10n.favoritesUnsaveVocabulary
                    : l10n.favoritesSaveVocabulary,
                onPressed: () {
                  unawaited(
                    _toggleSaveSenseGroup(index, chunk, normalized, isSaved),
                  );
                },
              ),
              SelectionToolbarAction(
                label: l10n.annotationBtnAnalysis,
                onPressed: () => _lookupSenseGroup(chunk),
              ),
              if (askAiEnabled)
                SelectionToolbarAction(
                  label: l10n.chatFollowUp,
                  onPressed: () => _askAiAboutSenseGroup(chunk),
                ),
            ];
            final actions = _isChoosingSpeed
                ? [
                    for (final option in kSenseGroupPlaybackSpeeds)
                      SelectionToolbarAction(
                        label: formatPlaybackSpeedLabel(option),
                        isSelected: option == speed,
                        onPressed: () => _selectSenseGroupSpeed(index, option),
                      ),
                  ]
                : mainActions;

            return Positioned.fill(
              child: Builder(
                builder: (barContext) {
                  final renderObject = barContext.findRenderObject();
                  final topCenter = badgeRect.topCenter;
                  final bottomCenter = badgeRect.bottomCenter;
                  final anchors = renderObject is RenderBox
                      ? TextSelectionToolbarAnchors(
                          primaryAnchor: renderObject.globalToLocal(topCenter),
                          secondaryAnchor: renderObject.globalToLocal(
                            bottomCenter,
                          ),
                        )
                      : TextSelectionToolbarAnchors(
                          primaryAnchor: topCenter,
                          secondaryAnchor: bottomCenter,
                        );
                  // 菜单浮层位于后续弹窗之上，点击页面任意其它位置（含讲解区外的
                  // AI 助教等按钮）都要关闭，否则会遮挡弹窗。
                  // 松手时才关闭：点击意群的 onTap 在同一次事件分发中随后触发并显示
                  // 新菜单，中间不会出帧；若在按下时关闭，按住期间菜单消失会造成闪烁。
                  return TapRegion(
                    onTapUpOutside: (_) => _dismissActionBar(),
                    child: SenseGroupActionBar(
                      anchors: anchors,
                      actions: actions,
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );

    Overlay.of(context).insert(_actionBarOverlay!);
    setState(() => _selectedSenseGroupIndex = index);
  }

  /// 关闭意群快捷菜单并取消对应 badge 的选中高亮
  void _dismissActionBar() {
    _removeActionBarOverlay();
    if (_selectedSenseGroupIndex != null) {
      setState(() => _selectedSenseGroupIndex = null);
    }
  }

  /// 仅移除菜单浮层，供 dispose 使用（此时不能 setState）。
  void _removeActionBarOverlay() {
    _actionBarOverlay?.remove();
    _actionBarOverlay = null;
    _isChoosingSpeed = false;
  }

  /// 在同一菜单内切换主操作与速度选项。
  void _setChoosingSpeed(bool choosing) {
    _isChoosingSpeed = choosing;
    _actionBarOverlay?.markNeedsBuild();
  }

  /// 保存全局意群速度并以新速度重播当前意群，让用户立即听到效果。
  void _selectSenseGroupSpeed(int index, double speed) {
    unawaited(
      ref.read(senseGroupPlaybackSpeedProvider.notifier).setSpeed(speed),
    );
    _setChoosingSpeed(false);
    unawaited(_handleTapSenseGroup(index));
  }

  /// 拖动超过点击容差时关闭快捷菜单，避免翻页过程中菜单悬停在原位。
  void _dismissActionBarOnDrag(PointerMoveEvent event) {
    final downPosition = _pointerDownPosition;
    if (downPosition == null || _actionBarOverlay == null) return;
    if ((event.position - downPosition).distance > kTouchSlop) {
      _dismissActionBar();
    }
  }

  void _setSenseGroupLookupLocked(bool locked) {
    if (_senseGroupLookupLocked == locked) return;
    _senseGroupLookupLocked = locked;
    _actionBarOverlay?.markNeedsBuild();
  }

  void _detachSenseGroupLookupLock({required bool unlock}) {
    final host = _lookupLockHost;
    final listener = _lookupLockListener;
    if (host != null && listener != null) {
      host.removeOpenStateListener(listener);
    }
    _lookupLockHost = null;
    _lookupLockListener = null;
    if (unlock) _setSenseGroupLookupLocked(false);
  }

  void _lockSenseGroupLookupUntilDictionaryClosed(
    DictionaryPanelHostState host,
  ) {
    _detachSenseGroupLookupLock(unlock: false);
    _setSenseGroupLookupLocked(true);

    void listener() {
      if (!host.isOpen) {
        _detachSenseGroupLookupLock(unlock: true);
      }
    }

    _lookupLockHost = host;
    _lookupLockListener = listener;
    host.addOpenStateListener(listener);
  }

  /// 用当前意群文本打开 AI 查词面板。
  ///
  /// 查词面板打开后，意群快捷条立即关闭，避免两个浮层同时遮挡内容。
  void _lookupSenseGroup(String chunk) {
    if (_senseGroupLookupLocked) return;
    final queryText = chunk.trim();
    if (queryText.isEmpty) return;
    _dismissActionBar();
    widget.onToolbarButtonTapped?.call();
    final host = DictionaryPanelHost.of(context);
    host.show(
      DictionaryPanelQuery(
        word: queryText,
        preferredSourceId: AiDictionarySource.sourceId,
        bookmarkKind: DictionaryBookmarkKind.senseGroup,
        audioItemId: widget.audioItemId,
        sentenceText: _text,
        sentenceStartMs: _sentenceStartMs,
        sentenceEndMs: _sentenceEndMs,
      ),
      owner: this,
    );
    _lockSenseGroupLookupUntilDictionaryClosed(host);
  }

  /// 关闭操作条后打开句子级 AI 助教，并引用当前意群。
  void _askAiAboutSenseGroup(String chunk) {
    final quote = chunk.trim();
    if (quote.isEmpty) return;
    _dismissActionBar();
    unawaited(
      showSentenceChatbotSheet(
        context: context,
        ref: ref,
        target: SentenceChatTarget(
          text: _text,
          audioItemId: widget.audioItemId,
          sentenceIndex: _sentenceIndex,
        ),
        initialQuote: quote,
      ),
    );
  }

  /// 收藏或取消收藏当前意群。
  Future<void> _toggleSaveSenseGroup(
    int index,
    String displayText,
    String normalizedText,
    bool currentlySaved,
  ) async {
    // 未登录时会弹出登录提示，先关闭菜单，避免遮挡弹窗。
    if (!currentlySaved && !ref.read(isAuthenticatedProvider)) {
      _dismissActionBar();
    }
    if (!currentlySaved &&
        !await ensureSignedInForFavorite(context: context, ref: ref)) {
      return;
    }
    final provider = ref.read(savedSenseGroupListProvider.notifier);

    if (currentlySaved) {
      await provider.removeSenseGroup(normalizedText);
    } else {
      // 收藏意群必须绑定父音频；没有来源时保持未收藏，避免向必填参数传入 null。
      final audioItemId = widget.audioItemId;
      if (audioItemId == null) return;
      int? groupStartMs;
      int? groupEndMs;
      // 先取出当前句内容：等待期间切句不能改变收藏的来源句。
      final timings = _senseGroupTimings;
      final sentenceText = _text;
      final sentenceStartMs = _sentenceStartMs;
      final sentenceEndMs = _sentenceEndMs;
      // 没有词级时间戳时意群时间只是按词数均分的估算，不随收藏保存。
      final hasTiming = await _hasSenseGroupTiming();
      if (hasTiming && timings != null && index < timings.length) {
        final timing = timings[index];
        groupStartMs = timing.start.inMilliseconds;
        groupEndMs = timing.end.inMilliseconds;
      }
      await provider.saveSenseGroup(
        phraseText: normalizedText,
        displayText: displayText.trim(),
        audioItemId: audioItemId,
        sentenceText: sentenceText,
        sentenceStartMs: sentenceStartMs,
        sentenceEndMs: sentenceEndMs,
        groupStartMs: groupStartMs,
        groupEndMs: groupEndMs,
      );
    }
    // 意群收藏状态回流后原地更新操作栏，并与解析面板共享同一真值。
  }

  /// 重置意群数据
  void _resetSenseGroups() {
    // 中断进行中的意群流并完成挂起的就绪信号（避免旧 card 的 await 悬挂）
    _sgSub?.cancel();
    _sgSub = null;
    _sgCancel?.cancel();
    _sgCancel = null;
    if (_sgMediumReady?.isCompleted == false) _sgMediumReady!.complete();
    if (_sgAllDone?.isCompleted == false) _sgAllDone!.complete();
    _sgMediumReady = null;
    _sgAllDone = null;
    _senseGroupResult = null;
    _senseGroupTimings = null;
    _activeChunks = null;
    _deferSenseGroupPlaybackCancellation();
    _playingSenseGroupIndex = null;
    _playedSenseGroupIndices.clear();
    _sgPlaybackGeneration++;
    widget.onTimingsChanged?.call(null);
  }

  @override
  Widget build(BuildContext context) {
    final timestampAudioItemId = widget.audioItemId;
    // 讲解页无论高亮开关状态都需要意群计时；正文高亮组件监听同一 provider，
    // 因此两处共享一次时间戳加载。
    final wordTimestamps = timestampAudioItemId == null
        ? null
        : ref.watch(wordTimestampsProvider(timestampAudioItemId)).value;

    // 调用方可以显式注入测试或会话级 notifier；统一页面入口未注入时，
    // 必须回退到 Provider，避免工具栏请求回调为空而整组 AI 按钮被禁用。
    final ai = widget.aiNotifier ?? ref.read(sentenceAiNotifierProvider);
    final nativeLanguage = ref.watch(
      appSettingsProvider.select((s) => s.nativeLanguage),
    );
    final autoShow = _autoShowFeatures(ref.watch(learningSettingsProvider));
    final autoShowAiAnalysis = autoShow.analysis;
    final autoShowAiTranslation = autoShow.translation;
    final autoShowAiSenseGroups = autoShow.senseGroups;
    // watch 共享字幕投影：撑起其 autoDispose 生命周期（视图在屏则常驻）+ 同步取前后句。
    // 翻译缓存 key 包含前后句，必须等句子编号与字幕投影都就绪后才允许自动翻译；
    // 否则首帧会用 null/null 写入无上下文 key，返回页面时再用带上下文 key 读取就会 miss。
    final audioItemId = widget.audioItemId;
    final hasSentenceContextSource =
        audioItemId != null && audioItemId.isNotEmpty && _sentenceIndex != null;
    final sentencesAsync = (audioItemId != null && audioItemId.isNotEmpty)
        ? ref.watch(audioSentencesProvider(audioItemId))
        : null;
    final translationContextReady =
        !widget.isSentenceIndexPending &&
        (!hasSentenceContextSource || (sentencesAsync?.hasValue ?? false));
    final sentences = translationContextReady ? sentencesAsync?.value : null;
    final (previousText, nextText) = translationContextReady
        ? _neighborTexts(sentences)
        : (null, null);

    final cachedTranslation = autoShowAiTranslation && translationContextReady
        ? ai
              ?.getCachedTranslation(
                _text,
                previous: previousText,
                next: nextText,
                targetLanguage: nativeLanguage,
              )
              ?.translation
        : null;
    final cachedAnalysis = autoShowAiAnalysis
        ? ai?.getCachedAnalysis(_text, targetLanguage: nativeLanguage)
        : null;
    final accessToken = ref.watch(supabaseSessionProvider).value?.accessToken;
    // 讲解视图自包含：是否自动请求只由认证状态和用户 AI 设置决定，
    // 宿主无需额外传入“启用自动加载”的开关。
    final shouldAutoLoadSentenceAi =
        accessToken != null && accessToken.isNotEmpty;
    final willStartAutoLoad =
        shouldAutoLoadSentenceAi &&
        (autoShowAiAnalysis ||
            autoShowAiSenseGroups ||
            (autoShowAiTranslation && translationContextReady));
    _logAutoLoadDecision(
      hasAccessToken: accessToken != null && accessToken.isNotEmpty,
      autoShowAiTranslation: autoShowAiTranslation,
      autoShowAiAnalysis: autoShowAiAnalysis,
      autoShowAiSenseGroups: autoShowAiSenseGroups,
      translationContextReady: translationContextReady,
      willLoad: willStartAutoLoad,
    );

    // 局部 watch 已收藏意群文本集合，避免全局重建
    final savedTextsAsync = ref.watch(savedSenseGroupTextsProvider);
    final savedTexts = savedTextsAsync.value ?? {};

    final l10n = AppLocalizations.of(context)!;
    // 引导关闭时（PageView 离屏页）四个 step 一律为 null：SentenceAnnotationCard 的
    // _wrapGuide 见 null 即不包 Showcase，离屏页不会向 showcaseview 注册，规避回收崩溃。
    // 总开关关闭时不创建 Showcase 目标，避免分页回收后第三方注册回调访问已卸载状态。
    final enableGuide = widget.enableGuide && ref.watch(guideEnabledProvider);
    final sentenceStep = enableGuide
        ? GuideStep(
            key: _guideSentenceKey,
            description: l10n.guideSentenceAnnotationSentenceDescription,
          )
        : null;
    final senseGroupStep = enableGuide
        ? GuideStep(
            key: _guideSenseGroupKey,
            description: l10n.guideSentenceAnnotationSenseGroupDescription,
          )
        : null;
    final analysisStep = enableGuide
        ? GuideStep(
            key: _guideAnalysisKey,
            description: l10n.guideSentenceAnnotationAnalysisDescription,
          )
        : null;
    final guideFlows = enableGuide
        ? <GuideFlow>[
            GuideFlow(
              flowId: GuideFlowIds.sentenceAnnotationTour,
              shouldRun: true,
              // 句子 → 意群 → 解析
              steps: [sentenceStep!, senseGroupStep!, analysisStep!],
            ),
          ]
        : const <GuideFlow>[];

    return GuideFlowSequenceHost(
      flows: guideFlows,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          // 滚动时关闭工具条
          if (notification is ScrollStartNotification) {
            _dismissActionBar();
          }
          return false;
        },
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (event) => _pointerDownPosition = event.position,
          onPointerMove: _dismissActionBarOnDrag,
          child: _TranscriptVisibilityMask(
            showTranscript: widget.showTranscript,
            child: _AnnotationContentLayout(
              scrollController: _scrollController,
              toolbar: Padding(
                // 紧凑工具栏与相邻信息/正文统一保留 6dp，正文自己的顶部留白
                // 继续负责维持首行文本的可读起点。
                padding: EdgeInsets.only(
                  left: widget.contentHorizontalPadding,
                  top: 6,
                  right: widget.contentHorizontalPadding,
                  bottom: 6,
                ),
                child: ListenableBuilder(
                  listenable: _toolbarNotifier,
                  builder: (context, _) {
                    final cardState = _cardKey.currentState;
                    if (cardState == null || !cardState.hasToolbarButtons) {
                      return const SizedBox.shrink();
                    }
                    return cardState.buildToolbar(context);
                  },
                ),
              ),
              content: SentenceAnnotationCard(
                key: _cardKey,
                text: _text,
                wordHighlightBinding: _wordHighlightBinding,
                contentHorizontalPadding: widget.contentHorizontalPadding,
                showToolbar: false,
                onToolbarStateChanged: _toolbarNotifier.notify,
                onRequestTranslation: ai != null
                    ? (cancelToken, source) async* {
                        var hasContent = false;
                        try {
                          final (requestPreviousText, requestNextText) =
                              await _resolveTranslationContext();
                          // await for（非 yield*）确保流内 auth/quota 错误在本
                          // try 内重抛，从而弹登录/订阅（与 onRequestAnalysis 语义一致）。
                          await for (final t in ai.getTranslationStream(
                            _text,
                            previous: requestPreviousText,
                            next: requestNextText,
                            targetLanguage: nativeLanguage,
                            accessToken: accessToken,
                            cancelToken: cancelToken,
                          )) {
                            if (t.translation.isNotEmpty) {
                              hasContent = true;
                            }
                            yield t.translation;
                          }
                          if (hasContent) {
                            ref
                                .read(usageTrackerProvider)
                                .record(UsageEvent.translationSucceeded);
                          }
                        } on AiFeatureAuthRequiredException {
                          if (mounted) {
                            unawaited(_showAiFeatureSignInDialog());
                          }
                          rethrow;
                        } on AiFeatureQuotaExceededException catch (e) {
                          if (mounted) {
                            unawaited(
                              _showAiQuotaExceededDialog(
                                e,
                                force:
                                    source == SentenceAiRequestSource.userTap,
                              ),
                            );
                          }
                          rethrow;
                        }
                      }
                    : null,
                onRequestAnalysis: ai != null
                    ? (cancelToken, source) async* {
                        var hasContent = false;
                        try {
                          // await for 确保流内 auth/quota 错误进入本层 catch，
                          // 从而触发登录或订阅导航，并由卡片恢复按钮状态。
                          await for (final analysis in ai.getAnalysisStream(
                            _text,
                            targetLanguage: nativeLanguage,
                            accessToken: accessToken,
                            cancelToken: cancelToken,
                          )) {
                            if (analysis.isNotEmpty) {
                              hasContent = true;
                            }
                            yield analysis;
                          }
                          if (hasContent) {
                            ref
                                .read(usageTrackerProvider)
                                .record(UsageEvent.analysisSucceeded);
                          }
                        } on AiFeatureAuthRequiredException {
                          if (mounted) {
                            unawaited(_showAiFeatureSignInDialog());
                          }
                          rethrow;
                        } on AiFeatureQuotaExceededException catch (e) {
                          if (mounted) {
                            unawaited(
                              _showAiQuotaExceededDialog(
                                e,
                                force:
                                    source == SentenceAiRequestSource.userTap,
                              ),
                            );
                          }
                          rethrow;
                        }
                      }
                    : null,
                cachedTranslation: cachedTranslation,
                cachedAnalysis: cachedAnalysis,
                autoLoadTranslation:
                    shouldAutoLoadSentenceAi &&
                    autoShowAiTranslation &&
                    translationContextReady,
                autoLoadAnalysis:
                    shouldAutoLoadSentenceAi && autoShowAiAnalysis,
                onTranslationUserIntent: () {
                  ref
                      .read(usageTrackerProvider)
                      .record(UsageEvent.translationTapped);
                },
                onAnalysisUserIntent: () {
                  ref
                      .read(usageTrackerProvider)
                      .record(UsageEvent.analysisTapped);
                },
                audioItemId: widget.audioItemId,
                sentenceIndex: _sentenceIndex,
                sentenceStartMs: _sentenceStartMs,
                sentenceEndMs: _sentenceEndMs,
                senseGroupResult: _senseGroupResult,
                senseGroupTimings: _senseGroupTimings,
                onSenseGroupModeChanged: _handleModeChanged,
                playingSenseGroupIndex: _playingSenseGroupIndex,
                selectedSenseGroupIndex: _selectedSenseGroupIndex,
                playedSenseGroupIndices: _playedSenseGroupIndices,
                onTapSenseGroup: _handleTapSenseGroup,
                onRequestSenseGroups: _requestSenseGroups,
                autoLoadSenseGroups:
                    shouldAutoLoadSentenceAi && autoShowAiSenseGroups,
                onAwaitSenseGroupFine: _awaitSenseGroupFine,
                hasWordTimestamps: wordTimestamps != null,
                highlightedSegments: widget.highlightedSegments,
                savedGroupTexts: savedTexts,
                onTapGroupWithRect: _showActionBar,
                onToolbarButtonTapped: widget.onToolbarButtonTapped,
                onContextMenuRequested: widget.onContextMenuRequested,
                sentenceGuideStep: sentenceStep,
                senseGroupGuideStep: senseGroupStep,
                analysisGuideStep: analysisStep,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 记录当前可见讲解句的自动加载判定，便于区分认证、设置与上下文阻断。
  void _logAutoLoadDecision({
    required bool hasAccessToken,
    required bool autoShowAiTranslation,
    required bool autoShowAiAnalysis,
    required bool autoShowAiSenseGroups,
    required bool translationContextReady,
    required bool willLoad,
  }) {
    final reason = !hasAccessToken
        ? 'missingAuth'
        : !autoShowAiTranslation &&
              !autoShowAiAnalysis &&
              !autoShowAiSenseGroups
        ? 'allSettingsDisabled'
        : !translationContextReady
        ? 'translationContextPending'
        : 'triggered';
    final key = [
      widget.audioItemId,
      _sentenceIndex,
      _diagnosticSource,
      _diagnosticFlowPhase,
      hasAccessToken,
      autoShowAiTranslation,
      autoShowAiAnalysis,
      autoShowAiSenseGroups,
      translationContextReady,
    ].join('|');
    if (_autoLoadDiagnosticKey == key) return;
    _autoLoadDiagnosticKey = key;
    AppLogger.log(
      'SentenceAnnotation',
      '自动预加载判定: source=${_diagnosticSource ?? 'unknown'} '
          'sentence=${_sentenceIndex ?? -1} '
          'phase=${_diagnosticFlowPhase ?? 'none'} '
          'auth=$hasAccessToken translation=$autoShowAiTranslation '
          'analysis=$autoShowAiAnalysis senseGroups=$autoShowAiSenseGroups '
          'contextReady=$translationContextReady load=$willLoad reason=$reason',
    );
  }
}

/// 讲解工具栏与正文属于同一个滚动容器，保证所有讲解内容同步滚动。
class _AnnotationContentLayout extends StatelessWidget {
  const _AnnotationContentLayout({
    required this.scrollController,
    required this.toolbar,
    required this.content,
  });

  final ScrollController scrollController;
  final Widget toolbar;
  final Widget content;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      controller: scrollController,
      padding: const EdgeInsets.only(bottom: AppSpacing.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [toolbar, content],
      ),
    );
  }
}

class _TranscriptVisibilityMask extends StatelessWidget {
  const _TranscriptVisibilityMask({
    required this.showTranscript,
    required this.child,
  });

  final bool showTranscript;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (showTranscript) return child;
    return Stack(
      children: [
        child,
        Positioned.fill(
          child: IgnorePointer(
            child: ClipRRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
                child: Container(
                  color: Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: 0.05),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 简单的重建通知器，用于卡片状态变化时触发工具栏重建
class RebuildNotifier extends ChangeNotifier {
  /// 通知所有监听者重建
  void notify() => notifyListeners();
}
