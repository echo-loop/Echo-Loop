// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get pushSection => '本机远程通知';

  @override
  String get pushToggle => '接收推送通知';

  @override
  String get pushDescription => '允许在本机接收学习提醒和优惠信息。';

  @override
  String get pushPending => '更改尚未生效，点此重试';

  @override
  String get startupLocalDataErrorTitle => '抱歉，出错了';

  @override
  String get startupLocalDataErrorMessage => '数据暂时无法正常加载。请重试；如果问题持续，请联系我们。';

  @override
  String get startupLocalDataContactUs => '联系我们';

  @override
  String get startupLocalDataViewLogs => '查看日志';

  @override
  String get playbackFailedTitle => '播放失败';

  @override
  String get playbackFailedMessage => '请稍后重试。';

  @override
  String get premiumTitle => 'Echo Loop 会员';

  @override
  String get premiumTagline => '畅享 AI，学习无忧。';

  @override
  String get premiumFairUseNote => '为保障公平使用，系统设有防滥用机制，正常学习不受影响。';

  @override
  String get aiQuotaExceededGenericTitle => 'AI 积分不足';

  @override
  String get aiQuotaFeatureTranslation => 'AI 翻译';

  @override
  String get aiQuotaFeatureAnalysis => 'AI 句子解析';

  @override
  String get aiQuotaFeatureSenseGroup => 'AI 句子意群拆分';

  @override
  String get aiQuotaFeatureWordAnalysis => 'AI 词汇解析';

  @override
  String get aiQuotaFeatureTranscription => 'AI 转录';

  @override
  String get aiQuotaFeatureChat => 'AI 助手';

  @override
  String get aiQuotaFeatureRetellReview => 'AI 复述评估';

  @override
  String get aiQuotaExceededMessage => '升级会员即可继续使用此 AI 功能。';

  @override
  String get aiQuotaCurrentPlan => '当前套餐';

  @override
  String get aiQuotaPlusPlan => 'Plus 会员';

  @override
  String get aiQuotaFreePlan => '免费版';

  @override
  String get aiQuotaPlanUnknown => '套餐未确认';

  @override
  String get aiQuotaNextReset => '下次重置';

  @override
  String get aiQuotaFreePlanLimitMessage => '升级 Plus 会员可获得更多 AI 积分。';

  @override
  String get aiQuotaWaitForResetMessage => '积分重置后可继续使用 AI 功能。';

  @override
  String get aiQuotaPaceTitle => '按需查看 AI 讲解';

  @override
  String get aiQuotaPaceBody =>
      '最近 AI 辅助使用较频繁。关闭不常用的自动显示项，可以减少 AI 调用。需要时，仍可手动查看。';

  @override
  String get aiQuotaPaceHint => '你已在学习设置中关闭自动显示，仍可手动查看 AI 讲解。';

  @override
  String get aiQuotaPauseTitle => 'AI 辅助暂时休息一下';

  @override
  String get aiQuotaPauseBody => '近期使用较频繁，AI 辅助已暂时停用，稍后将自动恢复。';

  @override
  String get aiQuotaResumeAt => '恢复时间';

  @override
  String get aiQuotaPauseMessage => 'AI 辅助已暂时停用，稍后将自动恢复。';

  @override
  String get aiQuotaPausedRecording => '云端识别暂时停用，录音已保存';

  @override
  String get aiQuotaPaidMessage => '请稍后再试。';

  @override
  String aiQuotaPaidResetMessage(String resetDate) {
    return 'AI 辅助已暂时停用，将于 $resetDate 自动恢复。';
  }

  @override
  String get aiQuotaUnsupportedGenericTitle => '免费版暂不支持此 AI 功能';

  @override
  String aiQuotaUnsupportedTitle(String feature) {
    return '免费版暂不支持 $feature';
  }

  @override
  String get aiQuotaUnsupportedMessage => '升级会员，解锁该功能和更多 AI 功能。';

  @override
  String get aiQuotaFeatureDisabledTitle => '该 AI 功能当前已关闭';

  @override
  String get aiQuotaFeatureDisabledMessage => '此功能暂不可用。';

  @override
  String get aiQuotaExceededCta => '升级会员';

  @override
  String get aiQuotaExceededDismiss => '知道了';

  @override
  String get aiQuotaExceededSubscribe => '立即升级';

  @override
  String get premiumEntryTitle => '会员与订阅';

  @override
  String get premiumUnavailableOnPlatform => '当前平台暂不支持订阅';

  @override
  String get premiumEntryBadgeActive => '会员';

  @override
  String get premiumEntryBadgeUpgrade => '升级';

  @override
  String get premiumActive => '你已是会员';

  @override
  String get premiumBenefitTranslation => 'AI 翻译';

  @override
  String get premiumBenefitAnalysis => 'AI 句子解析';

  @override
  String get premiumBenefitWordAnalysis => 'AI 词汇解析';

  @override
  String get premiumBenefitTranscription => 'AI 字幕生成';

  @override
  String get premiumBenefitAiAssistant => 'AI 助手对话';

  @override
  String get premiumBenefitPrioritySupport => '优先客户支持';

  @override
  String get premiumBenefitMultiDeviceSync => '多端同步';

  @override
  String get premiumBenefitSenseGroups => 'AI 句子意群拆分';

  @override
  String get premiumBenefitRetellReview => 'AI 复述评估';

  @override
  String get premiumBenefitRealtimeSpeechRecognition => '实时语音识别';

  @override
  String get premiumBenefitPronunciationEvaluation => 'AI 跟读评估';

  @override
  String get premiumSubscribe => '订阅';

  @override
  String get premiumBuyOneYear => '购买一年会员';

  @override
  String premiumStartTrial(int days) {
    return '开始 $days 天免费试用';
  }

  @override
  String get premiumRestore => '恢复购买';

  @override
  String get premiumManage => '管理订阅';

  @override
  String get cancellationSurveyTitle => '方便告诉我们为什么取消续费吗？';

  @override
  String cancellationSurveyBody(String date) {
    return '会员在 $date 前仍可正常使用。';
  }

  @override
  String get cancellationSurveyAvoidAutoRenew => '只是不想自动续费';

  @override
  String get cancellationSurveyTooExpensive => '价格太贵';

  @override
  String get cancellationSurveyLowUsage => '最近用得少';

  @override
  String get cancellationSurveyMissingFeature => '缺少需要的功能或内容';

  @override
  String get cancellationSurveyBadExperience => '遇到问题或不好用';

  @override
  String get cancellationSurveyOther => '其他';

  @override
  String get cancellationSurveyCommentHint => '补充说明（选填）';

  @override
  String get cancellationSurveySkip => '跳过';

  @override
  String get cancellationSurveySubmit => '提交';

  @override
  String get premiumCurrentPlan => '当前套餐';

  @override
  String get premiumPlanMonthly => '月度会员';

  @override
  String get premiumPlanYearly => '年度会员';

  @override
  String get premiumPlanYearlyOneTime => '一年期会员';

  @override
  String get premiumPlanLifetime => '终身会员';

  @override
  String get premiumPlanGeneric => '会员';

  @override
  String get premiumStatusActive => '有效';

  @override
  String get premiumStatusExpiring => '即将到期';

  @override
  String get premiumStatusFixedTerm => '一次性购买';

  @override
  String get premiumStatusLifetime => '永久';

  @override
  String premiumRenewsOn(String date) {
    return '$date 自动续订';
  }

  @override
  String premiumExpiresOn(String date) {
    return '$date 到期';
  }

  @override
  String premiumValidUntil(String date) {
    return '有效期至 $date';
  }

  @override
  String get premiumLifetimeAccessNote => '永久有效，无需续订';

  @override
  String get premiumNoPlans => '暂无可用套餐，请稍后再试。';

  @override
  String get premiumLoginRequired => '订阅前请先登录。';

  @override
  String get premiumPurchaseLoginRequired => '购买前请先登录。';

  @override
  String get premiumRestoreLoginRequired => '恢复购买前请先登录。';

  @override
  String get premiumPurchaseFailed => '购买失败，请重试。';

  @override
  String get premiumRestoreAccountMismatch =>
      '此订阅已绑定到另一个 Echo Loop 账号。请登录原账号后重试。';

  @override
  String get premiumRestoreNone => '未找到可恢复的购买。';

  @override
  String get premiumRestored => '已恢复购买。';

  @override
  String get premiumWebCheckoutCta => '查看订阅方案';

  @override
  String get premiumUseWebCheckoutFallback => '中国用户请使用 Paddle 支付';

  @override
  String get premiumUseStoreCheckout => '继续使用商店支付';

  @override
  String get premiumWebVerifying => '正在等待支付结果确认…';

  @override
  String get premiumWebConfirmTimeout => '暂未确认到支付结果。如已付款，会员稍后会自动生效，请勿重复支付。';

  @override
  String get premiumWebOpenFailed => '无法打开结账页面，请重试。';

  @override
  String get premiumRefresh => '刷新';

  @override
  String get premiumRefreshStatus => '刷新会员状态';

  @override
  String get premiumPurchasePendingSync => '购买成功，会员权益同步中，稍后自动生效。';

  @override
  String get premiumCheckingEntitlement => '正在确认会员状态…';

  @override
  String get premiumEntitlementCheckFailed => '暂时无法确认会员状态，请重试。确认完成前无法购买。';

  @override
  String get premiumEntitlementUpdated => '会员状态已更新。';

  @override
  String get premiumAlreadyEntitledSyncFailed => '检测到已有有效订阅，但同步失败，请点击右上角恢复购买。';

  @override
  String get premiumPeriodMonthly => '月付';

  @override
  String get premiumPeriodYearly => '年付';

  @override
  String get premiumPeriodYearlyOneTime => '一年期 · 一次性购买';

  @override
  String get premiumPeriodLifetime => '终身';

  @override
  String get premiumPriceSuffixMonth => '/月';

  @override
  String get premiumPriceSuffixYear => '/年';

  @override
  String get premiumPriceSuffixFirstYear => '/首年';

  @override
  String get premiumPriceSuffixFirstMonth => '/首月';

  @override
  String get premiumPriceSuffixLifetime => '一次性';

  @override
  String get premiumOneTimeYearAccess => '一次付款，享受 1 年会员，不自动续费';

  @override
  String premiumSavePercent(int percent) {
    return '立省 $percent%';
  }

  @override
  String premiumPerMonthEquivalent(String price) {
    return '≈ $price/月';
  }

  @override
  String premiumIntroFirstYear(String price) {
    return '首年 $price';
  }

  @override
  String premiumIntroFirstMonth(String price) {
    return '首月 $price';
  }

  @override
  String premiumRenewalPricePerYear(String price) {
    return '$price/年';
  }

  @override
  String premiumRenewalPricePerMonth(String price) {
    return '$price/月';
  }

  @override
  String premiumRenewalPricePerPeriod(String price) {
    return '$price';
  }

  @override
  String premiumTryFreeThen(int days, String renewal) {
    return '免费试用 $days 天，之后 $renewal';
  }

  @override
  String premiumOfferThen(String intro, String renewal) {
    return '$intro，之后 $renewal';
  }

  @override
  String premiumSpecialOfferPercent(int percent, String period) {
    return '早鸟优惠：首$period立减 $percent%';
  }

  @override
  String premiumSpecialOfferIntro(String intro, String renewal) {
    return '早鸟优惠：$intro，之后 $renewal';
  }

  @override
  String get premiumOfferPeriodYear => '年';

  @override
  String get premiumOfferPeriodMonth => '月';

  @override
  String get premiumTermsShort => '服务条款';

  @override
  String get premiumPrivacyShort => '隐私政策';

  @override
  String get practiceControlModeAuto => '自动';

  @override
  String get practiceControlModeManual => '手动';

  @override
  String get player => '播放器';

  @override
  String get account => '账户';

  @override
  String get chinaRoutingIndicatorTooltip => '当前使用中国区服务路由';

  @override
  String get settings => '设置';

  @override
  String get addAudio => '添加音频';

  @override
  String get added => '添加于';

  @override
  String get transcript => '字幕';

  @override
  String get playing => '上次';

  @override
  String get delete => '删除';

  @override
  String get deleteAudio => '删除音频';

  @override
  String get cancel => '取消';

  @override
  String get add => '添加';

  @override
  String get selectAudioFile => '选择音频文件';

  @override
  String get subtitlePairedBadge => '已匹配字幕，将一并导入';

  @override
  String get selectTranscript => '选择字幕（可选）';

  @override
  String get noTranscript => '无字幕';

  @override
  String get playbackMode => '播放模式';

  @override
  String get singleSentence => '单句播放';

  @override
  String get playbackSettings => '播放设置';

  @override
  String get waveformZoom => '缩放';

  @override
  String get waveformZoomIn => '放大波形';

  @override
  String get waveformZoomOut => '缩小波形';

  @override
  String get subtitleEditorVideoLoadFailed => '画面加载失败，仍可正常编辑字幕。';

  @override
  String waveformLoading(int progress) {
    return '正在加载波形 $progress%';
  }

  @override
  String get waveformLoadFailed => '波形生成失败，仍可在下方编辑字幕。';

  @override
  String get waveformAudioMissing => '没有找到音频，仍可在下方编辑字幕。';

  @override
  String get waveformRetry => '重试';

  @override
  String get playbackSpeed => '播放速度';

  @override
  String get loopCount => '循环次数';

  @override
  String get pauseInterval => '暂停间隔';

  @override
  String get play => '播放';

  @override
  String get pause => '暂停';

  @override
  String get stop => '停止';

  @override
  String get previousSentence => '上一句';

  @override
  String get nextSentence => '下一句';

  @override
  String get removeBookmark => '取消收藏';

  @override
  String get addBookmark => '添加收藏';

  @override
  String get appearance => '外观与音效';

  @override
  String get subtitleTextSettings => '字幕文字';

  @override
  String get subtitleTextPreview => '预览';

  @override
  String get subtitleFontSize => '字号';

  @override
  String get subtitleFontSizeDecrease => '缩小字号';

  @override
  String get subtitleFontSizeIncrease => '放大字号';

  @override
  String get subtitleFontWeight => '粗细';

  @override
  String get subtitleFontWeightDecrease => '变细';

  @override
  String get subtitleFontWeightIncrease => '加粗';

  @override
  String get themeMode => '主题';

  @override
  String get themeModeSystem => '跟随系统';

  @override
  String get themeModeLight => '浅色模式';

  @override
  String get themeModeDark => '深色模式';

  @override
  String get language => '应用语言';

  @override
  String get languageDescription => '应用界面使用的语言';

  @override
  String get languageSystem => '跟随系统';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageChinese => '简体中文';

  @override
  String get nativeLanguage => '母语';

  @override
  String get nativeLanguageDescription => '翻译和解析使用的语言';

  @override
  String get about => '关于';

  @override
  String get version => '版本';

  @override
  String get save => '保存';

  @override
  String get loopSettings => '循环设置';

  @override
  String get wholeTextLoop => '整篇循环';

  @override
  String get singleSentenceLoop => '单句循环';

  @override
  String get displaySettings => '显示设置';

  @override
  String get showTranscript => '显示字幕';

  @override
  String get hideTranscript => '隐藏字幕';

  @override
  String get shortcutKey => '快捷键';

  @override
  String get seconds => '秒';

  @override
  String get singleSentenceMode => '单句模式';

  @override
  String get singleSentenceModeDesc => '只展示当前播放的句子';

  @override
  String get repeatCount => '重复次数';

  @override
  String get infiniteRepeat => '无限 ∞';

  @override
  String get intervalTime => '间隔时长';

  @override
  String get times => '次';

  @override
  String loopCountValue(int count) {
    return '$count 次';
  }

  @override
  String loopIntervalValue(int seconds) {
    return '$seconds 秒';
  }

  @override
  String get sleepTimer => '定时停止';

  @override
  String sleepTimerMinutes(int count) {
    return '$count 分钟';
  }

  @override
  String get miniPlayerOpen => '小窗播放';

  @override
  String get miniPlayerOpenFailed => '无法切换到小窗，请重试';

  @override
  String get miniPlayerRestore => '还原窗口';

  @override
  String get miniPlayerSettings => '小窗设置';

  @override
  String get miniPlayerShowControls => '显示播放控制';

  @override
  String get miniPlayerCloseSettings => '关闭小窗设置';

  @override
  String get miniPlayerShowSubtitle => '字幕';

  @override
  String get miniPlayerShowVideo => '画面';

  @override
  String get miniPlayerOpacity => '不透明度';

  @override
  String get miniPlayerSubtitleSize => '字号';

  @override
  String get miniPlayerAutoSize => '自动';

  @override
  String get miniPlayerLoopSettings => '循环设置';

  @override
  String get miniPlayerRewind => '后退 10 秒';

  @override
  String get miniPlayerFastForward => '前进 10 秒';

  @override
  String get miniPlayerSubtitleColor => '颜色';

  @override
  String get miniPlayerStyle => '样式';

  @override
  String get miniPlayerStyleLight => '白色';

  @override
  String get miniPlayerStyleDark => '深色';

  @override
  String get miniPlayerStyleAuto => '自动';

  @override
  String get miniPlayerColorDefault => '默认';

  @override
  String get miniPlayerColorYellow => '黄色';

  @override
  String get miniPlayerColorGreen => '绿色';

  @override
  String get miniPlayerColorBlue => '蓝色';

  @override
  String get miniPlayerColorOrange => '橙色';

  @override
  String get miniPlayerColorPink => '粉色';

  @override
  String get sleepTimerRemaining => '剩余时间';

  @override
  String get sleepTimerOff => '关闭定时';

  @override
  String sleepTimerA11yActive(String time) {
    return '定时停止，剩余 $time，点击调整';
  }

  @override
  String get fullText => '全文';

  @override
  String get bookmarked => '收藏';

  @override
  String get savedOnly => '仅收藏';

  @override
  String get noBookmarkedSentences => '没有收藏的句子';

  @override
  String get tapBookmarkIcon => '点击句子旁的书签图标收藏';

  @override
  String get noBookmarksHint => '还没有收藏句子，可点击句子右侧书签添加';

  @override
  String get bookmarksEmptyReturned => '已无收藏句子，已切回全文';

  @override
  String get listMode => '全文模式';

  @override
  String get copy => '复制';

  @override
  String get copied => '已复制到剪贴板';

  @override
  String get sentenceMenuSave => '收藏句子';

  @override
  String get sentenceMenuUnsave => '取消收藏';

  @override
  String get sentenceMenuExplain => 'AI 讲解';

  @override
  String get sentenceMenuSaved => '已收藏';

  @override
  String get sentenceMenuUnsaved => '已取消收藏';

  @override
  String get sentenceMenuActionFailed => '操作失败，请重试。';

  @override
  String get sentenceAudioUnavailable => '音频文件不可用，无法播放。';

  @override
  String get sentenceDetailLoadFailed => '字幕加载失败，请重试。';

  @override
  String get sentenceDetailRetry => '重试';

  @override
  String get enableAutoScroll => '启用自动滚动';

  @override
  String get audioFileNotFound => '音频文件未找到。文件可能已被删除。';

  @override
  String get pickAudioFileFailed => '选择音频文件失败';

  @override
  String get addAudioFailed => '添加音频失败';

  @override
  String audioUnsupportedFormat(String ext) {
    return '不支持的音频格式：$ext。仅支持 MP3、WAV、M4A、AAC、FLAC、OPUS、OGG。';
  }

  @override
  String get audioErrorUnsupportedTitle => '不支持的音频格式';

  @override
  String get audioErrorNoAudioTitle => '未选择音频文件';

  @override
  String get audioNoAudioSelected =>
      '字幕需要和音频一起导入，请把音频文件也选上：MP3、WAV、M4A、AAC、FLAC、OPUS、OGG。';

  @override
  String get audioErrorGenericTitle => '添加音频失败';

  @override
  String get pickTranscriptFileFailed => '选择字幕文件失败';

  @override
  String subtitleUnsupportedFormat(String ext) {
    return '不支持 .$ext 格式的字幕，仅支持 SRT 和 VTT 文件。';
  }

  @override
  String get subtitleFormatInvalid => '字幕格式无效，仅支持标准的 SRT 或 VTT 文件。';

  @override
  String get subtitleFileEmpty => '字幕文件为空或已损坏，未发现任何字幕条目。';

  @override
  String get subtitleErrorUnsupportedTitle => '不支持的字幕格式';

  @override
  String get subtitleErrorInvalidTitle => '字幕格式无效';

  @override
  String get subtitleErrorEmptyTitle => '未发现字幕内容';

  @override
  String get subtitleErrorGenericTitle => '上传失败';

  @override
  String get fileExists => '文件已存在';

  @override
  String get back => '返回';

  @override
  String get ok => '确定';

  @override
  String addedOn(String date) {
    return '添加于：$date';
  }

  @override
  String updatedOn(String date) {
    return '更新于 $date';
  }

  @override
  String get collections => '合集';

  @override
  String get collection => '合集';

  @override
  String get createCollection => '创建合集';

  @override
  String get newCollectionOptionTitle => '新建本地合集';

  @override
  String get collectionName => '合集名称';

  @override
  String get enterCollectionName => '请输入合集名称';

  @override
  String get noCollectionsYet => '还没有合集';

  @override
  String get tapToCreateCollection => '点击 + 创建第一个合集';

  @override
  String get renameCollection => '重命名';

  @override
  String get editCollection => '编辑';

  @override
  String get editCollectionTitle => '编辑合集';

  @override
  String get collectionCoverAdd => '添加封面';

  @override
  String get collectionCoverChange => '更换图片';

  @override
  String get collectionCoverRemove => '移除封面';

  @override
  String get collectionCoverCropTitle => '裁剪封面';

  @override
  String get collectionSaveFailed => '保存失败，请重试';

  @override
  String get pinCollection => '置顶';

  @override
  String get unpinCollection => '取消置顶';

  @override
  String get pinAudio => '置顶';

  @override
  String get unpinAudio => '取消置顶';

  @override
  String get sortByNameAsc => '名称 (A-Z)';

  @override
  String get sortByNameDesc => '名称 (Z-A)';

  @override
  String get sortByDateAsc => '最早创建';

  @override
  String get sortByDateDesc => '最近创建';

  @override
  String get sortDefault => '默认';

  @override
  String get sortByOriginalDateAsc => '最早发布';

  @override
  String get sortByOriginalDateDesc => '最新发布';

  @override
  String get sortManual => '手动排序';

  @override
  String get dragToReorder => '拖动排序';

  @override
  String get manualOrderSaveFailed => '排序保存失败，请重试';

  @override
  String publishedOn(String date) {
    return '发布于 $date';
  }

  @override
  String get discoverEntryTitleA => '发现资源';

  @override
  String get discoverEntrySubtitleA => '播客、托福、雅思、四六级、口译...';

  @override
  String get communityCollectionEmpty => '该合集暂无文件';

  @override
  String get collectionContentLoading => '正在加载资料…';

  @override
  String get collectionContentLoadFailed => '资料加载失败，下拉重试';

  @override
  String get collectionContentLoadFailedBadge => '加载失败';

  @override
  String get podcastRefreshFailedBadge => '刷新失败';

  @override
  String communityCollectionAuthor(String nickname) {
    return '作者：$nickname';
  }

  @override
  String get communityCollectionUnknownAuthor => '未知作者';

  @override
  String communityCollectionUploader(String nickname) {
    return '上传者：$nickname';
  }

  @override
  String get communityCollectionUnknownUploader => '未知上传者';

  @override
  String get communityCollectionShowMore => '展开';

  @override
  String get communityCollectionShowLess => '收起';

  @override
  String get sortCollections => '排序';

  @override
  String get listView => '列表视图';

  @override
  String audioCount(int count) {
    return '$count 个素材';
  }

  @override
  String get collectionNameEmpty => '合集名称不能为空';

  @override
  String get collectionNameExists => '已存在同名合集';

  @override
  String get addAudioToCollection => '添加音频或视频';

  @override
  String get removeFromCollection => '删除';

  @override
  String deleteConfirmTitle(String name) {
    return '删除「$name」？';
  }

  @override
  String selectedCount(int count) {
    return '已选 $count 项';
  }

  @override
  String get selectAll => '全选';

  @override
  String get deselectAll => '取消全选';

  @override
  String removeFromCollectionBatchConfirm(int count) {
    return '删除 $count 项？';
  }

  @override
  String get emptyCollection => '合集暂无内容';

  @override
  String get collectionSearchHint => '搜索本合集';

  @override
  String get collectionSearchEmpty => '未找到匹配的内容';

  @override
  String get collectionSearchTooltip => '搜索';

  @override
  String get collectionSearchClearTooltip => '清除';

  @override
  String get librarySearchTooltip => '搜索';

  @override
  String get librarySearchHint => '搜索合集和音频';

  @override
  String get librarySearchEmpty => '未找到匹配的合集或音频';

  @override
  String get renameAudio => '重命名';

  @override
  String get audioName => '音频名称';

  @override
  String get study => '学习';

  @override
  String get favorites => '收藏';

  @override
  String get profile => '我的';

  @override
  String get studyComingSoon => '学习功能即将上线';

  @override
  String get firstStudy => '首次学习';

  @override
  String get review => '复习';

  @override
  String stepProgress(int completed, int total) {
    return '$completed/$total';
  }

  @override
  String get stepBlindListening => '全文盲听';

  @override
  String get stepBlindListeningDesc => '挑战一下：盲听全文，抓住大意';

  @override
  String get stepIntensiveListening => '逐句精听';

  @override
  String get stepIntensiveListeningDesc => '逐句听，理解并标记难句';

  @override
  String get stepShadowing => '难句跟读';

  @override
  String get stepShadowingDesc => '针对弱项句子反复跟读';

  @override
  String get stepRetelling => '段落复述';

  @override
  String get stepRetellingDesc => '挑战一下：用自己的话复述每段大意';

  @override
  String get stepFullTextRetelling => '全文复述';

  @override
  String get warmUpCardTitle => '听前预热';

  @override
  String get warmUpCardSubtitle => '先听一遍，抓住大意，不必听懂每句';

  @override
  String get warmUpCardBadge => '推荐先做';

  @override
  String get reviewRound0 => '首轮复习';

  @override
  String get reviewRound1 => '第二轮复习';

  @override
  String get reviewRound2 => '第三轮复习';

  @override
  String get reviewRound4 => '第四轮复习';

  @override
  String get reviewRound7 => '第五轮复习';

  @override
  String get reviewRound14 => '第六轮复习';

  @override
  String get reviewRound28 => '第七轮复习';

  @override
  String reviewUnlockIn(int days) {
    return '$days天后解锁';
  }

  @override
  String reviewUnlockInHours(int hours) {
    return '$hours小时后解锁';
  }

  @override
  String get unlockReviewNow => '立即解锁';

  @override
  String get startLearning => '开始学习';

  @override
  String get continueLearning => '继续学习';

  @override
  String get learningInProgress => '学习中';

  @override
  String get learningCompleted => '已完成';

  @override
  String get learningNotStarted => '未学习';

  @override
  String get reviewReady => '可以复习了';

  @override
  String get blindListenBriefingTitle => '全文盲听';

  @override
  String get blindListenBriefingSubtitle => '首次学习 - 全文盲听';

  @override
  String blindListenBriefingReviewSubtitle(int round) {
    return '第$round轮复习 - 全文盲听';
  }

  @override
  String get blindListenBriefingTip => '挑战盲听全文，尝试抓住大意';

  @override
  String get startPractice => '开始练习';

  @override
  String get blindListenAppBarTitle => '全文盲听';

  @override
  String get blindListenComplete => '盲听完成';

  @override
  String blindListenPassInfo(int count) {
    return '已听 $count 遍';
  }

  @override
  String get selectDifficulty => '感觉如何？';

  @override
  String get selectDifficultyRequired => '请选择难度后继续';

  @override
  String get listenAgain => '再听一遍';

  @override
  String get practiceAgain => '再练一遍';

  @override
  String get nextStage => '下一步';

  @override
  String get skipCountdown => '跳过';

  @override
  String audioDuration(String duration) {
    return '时长：$duration';
  }

  @override
  String estimatedMinutes(int minutes) {
    return '预计 $minutes 分钟';
  }

  @override
  String get estimatedLessThanOneMinute => '预计不到 1 分钟';

  @override
  String get exitBlindListenTitle => '退出盲听？';

  @override
  String get exitBlindListenMessage => '音频正在播放中，确定要退出吗？';

  @override
  String get confirmExit => '退出';

  @override
  String get library => '资源库';

  @override
  String get myLibrary => '我的资源库';

  @override
  String get collectionsTab => '合集';

  @override
  String get audioTab => '音频';

  @override
  String get manageCollections => '管理合集';

  @override
  String get noAudioItems => '还没有添加音频';

  @override
  String get noAudioItemsHint => '导入音频文件开始学习吧';

  @override
  String get done => '完成';

  @override
  String get sortAudio => '排序';

  @override
  String get deleteLearningDataKeepFileHint =>
      '学习记录和收藏的句子、词汇将一并删除，不可恢复。媒体文件会保留。';

  @override
  String get uploadTranscript => '上传字幕';

  @override
  String get replaceTranscriptTitle => '替换字幕';

  @override
  String get replaceTranscriptMessage => '字幕已存在，是否替换？';

  @override
  String get replace => '替换';

  @override
  String sentenceCountLabel(int count) {
    return '$count 句';
  }

  @override
  String wordCountLabel(int count) {
    return '$count 词';
  }

  @override
  String get noTranscriptWarning => '这个音频还没有字幕';

  @override
  String get intensiveListenAppBarTitle => '逐句精听';

  @override
  String intensiveListenProgress(int current, int total) {
    return '第 $current/$total 句';
  }

  @override
  String get intensiveListenPeek => '偷看字幕';

  @override
  String get intensiveListenHideSubtitle => '隐藏字幕';

  @override
  String get intensiveListenUnclear => '听不太懂';

  @override
  String get intensiveListenAutoMarkedDifficult => '已自动收藏';

  @override
  String get intensiveListenMarkedDifficult => '取消收藏';

  @override
  String get intensiveListenNotDifficult => '收藏';

  @override
  String get aiTranslation => '翻译';

  @override
  String get aiAnalysis => '解析';

  @override
  String get aiLoadFailed => '加载失败，点击重试';

  @override
  String get aiTranslationFailed => '翻译失败，请重试';

  @override
  String get aiAnalysisFailed => '解析失败，请重试';

  @override
  String get aiRetry => '重试';

  @override
  String get aiGrammar => '语法';

  @override
  String get aiVocabulary => '重点词汇';

  @override
  String get aiListening => '听力提示';

  @override
  String get intensiveListenWordDictNotFound => '未收录该单词';

  @override
  String get intensiveListenCompleteTitle => '精听完成';

  @override
  String get intensiveListenCompleteHint => '坚持间隔复习，就能彻底掌握这些难句。';

  @override
  String get statSentences => '句子';

  @override
  String get statDifficultSentences => '难句';

  @override
  String get statParagraphs => '段落';

  @override
  String get exitIntensiveListenTitle => '退出精听？';

  @override
  String get exitIntensiveListenMessage => '进度已保存，下次可从断点继续。';

  @override
  String get intensiveListenBriefingTitle => '逐句精听';

  @override
  String get intensiveListenBriefingTip => '逐句盲听，听不懂时点击「听不懂」查看文本和讲解。';

  @override
  String get intensiveListenScopeLabel => '精听范围';

  @override
  String get exitWithoutResumePointMessage => '本次练习范围不记录断点，下次从头开始。';

  @override
  String intensiveListenBriefingSentenceCount(int count) {
    return '共 $count 个句子';
  }

  @override
  String get intensiveListenNoSubtitle => '无字幕';

  @override
  String get intensiveListenNoSubtitleMessage => '该音频没有字幕，请先上传字幕文件。';

  @override
  String get practiceModeTitle => '练习模式';

  @override
  String get practiceModeDragHint => '上下滑动 · 松手应用';

  @override
  String get practiceModeBlindListening => '盲听';

  @override
  String get practiceModeFullDictation => '整句听写';

  @override
  String get practiceModeTypedCloze => '填空听写';

  @override
  String get practiceModeWordBankCloze => '选词听写';

  @override
  String get practiceModeBlindListeningDesc => '不看字幕逐句听，需要时可以偷看';

  @override
  String get practiceModeFullDictationDesc => '写出整句，播完停在当前句';

  @override
  String get practiceModeTypedClozeDesc => '写出空缺的单词，播完停在当前句';

  @override
  String get practiceModeWordBankClozeDesc => '从候选词中选出空缺的单词，播完停在当前句';

  @override
  String get practiceModeWordBankClozeCaution => '选词听写易产生听懂的错觉，建议优先使用填空或整句听写。';

  @override
  String get dictationBlankRatio => '挖空比例';

  @override
  String dictationBlankRatioHint(int count) {
    return '每句最多 $count 个空';
  }

  @override
  String get dictationInputHint => '写下你听到的句子';

  @override
  String dictationBlankLabel(int index) {
    return '第 $index 空';
  }

  @override
  String get dictationCheck => '检查';

  @override
  String get dictationShowAnswer => '显示答案';

  @override
  String get dictationRestart => '重做';

  @override
  String dictationScore(int correct, int total) {
    return '$correct/$total 个词正确';
  }

  @override
  String get dictationAllCorrect => '全部正确';

  @override
  String get dictationYourAnswer => '你的答案';

  @override
  String get dictationCorrectAnswer => '正确答案';

  @override
  String get dictationNoWords => '这句话没有可听写的单词';

  @override
  String get intensiveListenSettings => '精听设置';

  @override
  String get intensiveListenRepeatCount => '每句循环次数';

  @override
  String get intensiveListenAnnotationReplayUsesRepeatCount => '讲解页按循环次数播放';

  @override
  String intensiveListenRepeatCountValue(int count) {
    return '$count 次';
  }

  @override
  String get intensiveListenPauseLabel => '句间停顿';

  @override
  String get intensiveListenPauseSmart => '自动';

  @override
  String get intensiveListenPauseFixed => '固定间隔';

  @override
  String get intensiveListenPauseMultiplierMode => '句长倍数';

  @override
  String get intensiveListenSettingsTemporaryHint => '设置会被记住，下次自动沿用';

  @override
  String get intensiveListenPauseSmartDesc => '根据难度、句子长度和学习阶段自动调整';

  @override
  String get intensiveListenControlModeAutoDesc => '自动循环、自动停顿、自动下一句';

  @override
  String get intensiveListenControlModeManualDesc => '按设置循环，手动下一句';

  @override
  String intensiveListenPauseMultiplierValue(String value) {
    return '${value}x';
  }

  @override
  String get intensiveListenPauseMultiplierLabel => '倍数';

  @override
  String difficultyRangeLabel(String min, String max) {
    return '难度: $min 至 $max';
  }

  @override
  String communityCollectionVocabulary(String count) {
    return '词汇量 $count';
  }

  @override
  String difficultyLabel(String difficulty) {
    return '难度: $difficulty';
  }

  @override
  String get completeFirstStudy => '完成首次学习';

  @override
  String get completeReview => '完成本轮复习';

  @override
  String stepProgressLabel(int current, int total, String stage) {
    return '步骤进度：$current/$total（$stage）';
  }

  @override
  String get manageTags => '管理标签';

  @override
  String get noTagsYet => '还没有创建标签';

  @override
  String get createTag => '创建标签';

  @override
  String get tagName => '标签名称';

  @override
  String get enterTagName => '输入标签名称';

  @override
  String get selectColor => '选择颜色';

  @override
  String get deleteTag => '删除标签';

  @override
  String deleteTagConfirm(String name) {
    return '确定要删除「$name」吗？将从所有音频中移除。';
  }

  @override
  String get listenAndRepeatAppBarTitle => '难句跟读';

  @override
  String listenAndRepeatProgress(int current, int total) {
    return '第 $current/$total 句';
  }

  @override
  String get listenAndRepeatListenHint => '先听再跟读';

  @override
  String get listenAndRepeatRecordingInProgress => '录音中...';

  @override
  String get listenAndRepeatAnalyzing => '分析中...';

  @override
  String get listenAndRepeatRatingPerfect => '完美!';

  @override
  String get listenAndRepeatRatingExcellent => '非常棒';

  @override
  String get listenAndRepeatRatingGood => '不错';

  @override
  String get listenAndRepeatRatingFair => '还行';

  @override
  String get listenAndRepeatRatingKeepGoing => '继续加油';

  @override
  String get listenAndRepeatRecognitionNoEnglish => '未检测到英语';

  @override
  String get listenAndRepeatRecognitionPermissionDenied => '需要麦克风和语音识别权限。';

  @override
  String get listenAndRepeatRecognitionUnavailable => '当前设备暂不支持语音识别。';

  @override
  String get listenAndRepeatRecognitionError => '识别错误';

  @override
  String get recordingRatingFailed => '评分失败，录音已保存';

  @override
  String get recordingFailedRetry => '录音失败，请重试';

  @override
  String get listenAndRepeatRecordingOnly => '录音';

  @override
  String get listenAndRepeatCompleteTitle => '跟读完成';

  @override
  String get exitListenAndRepeatTitle => '退出跟读？';

  @override
  String get exitListenAndRepeatMessage => '进度已保存，下次可从断点继续。';

  @override
  String get listenAndRepeatBriefingTitle => '难句跟读';

  @override
  String get listenAndRepeatBriefingTip => '先听原句，在停顿期间跟读。';

  @override
  String get listenAndRepeatScopeLabel => '跟读范围';

  @override
  String get listenAndRepeatScopeFullText => '全文';

  @override
  String get listenAndRepeatScopeDifficultOnly => '仅收藏';

  @override
  String get listenAndRepeatNoDifficultYetHint =>
      '还没有难句。建议先完成「逐句精听」标记难句，或把跟读范围改为「全文」。';

  @override
  String get listenAndRepeatNoSavedSentencesNoNeed => '没有收藏句';

  @override
  String listenAndRepeatBriefingSentenceCount(int count) {
    return '$count 句';
  }

  @override
  String listenAndRepeatBriefingDifficultCount(int count) {
    return '$count 个难句';
  }

  @override
  String listenAndRepeatBriefingPlayCount(int count) {
    return '每句 $count 遍';
  }

  @override
  String get listenAndRepeatSettings => '跟读设置';

  @override
  String get listenAndRepeatSettingsTemporaryHint => '设置仅对本次跟读有效';

  @override
  String get listenAndRepeatControlModeLabel => '控制模式';

  @override
  String get listenAndRepeatControlModeAuto => '自动';

  @override
  String get listenAndRepeatControlModeManual => '手动';

  @override
  String get listenAndRepeatControlModeAutoDesc => '自动录音、自动停止、自动下一句';

  @override
  String get listenAndRepeatControlModeManualDesc => '手动录音、手动停止、手动下一句';

  @override
  String get listenAndRepeatPauseSmartDesc => '根据难度、句子长度和学习阶段自动调整';

  @override
  String sentenceDuration(String duration) {
    return '$duration秒';
  }

  @override
  String difficultSentenceCount(int count) {
    return '$count 个难句';
  }

  @override
  String intensiveListenPassInfo(int count) {
    return '已练习 $count 遍';
  }

  @override
  String shadowingPassInfo(int count) {
    return '已练习 $count 遍';
  }

  @override
  String get retellBriefingTitle => '段落复述';

  @override
  String get retellBriefingSubtitle => '先盲听一段，再用英语复述大意。';

  @override
  String get retellBriefingSentenceLevel => '逐句';

  @override
  String get retellTitle => '段落复述';

  @override
  String retellParagraphProgress(int current, int total) {
    return '第 $current/$total 段';
  }

  @override
  String retellParagraphDuration(String duration) {
    return '$duration秒';
  }

  @override
  String durationMinutesSeconds(int minutes, int seconds) {
    return '$minutes分$seconds秒';
  }

  @override
  String get retellPreListenHint => '先听再复述';

  @override
  String get retellListeningPhase => '认真听...';

  @override
  String get retellCompleteFreePlay => '练习完成';

  @override
  String get retellCompleteTitle => '复述完成';

  @override
  String get retellPracticeAgain => '再来一遍';

  @override
  String get retellExitConfirmTitle => '退出复述？';

  @override
  String get retellExitConfirmMessage => '当前段落进度将被保存。';

  @override
  String get retellDisplayKeywordsOnly => '仅可见词';

  @override
  String get retellDisplayShowAll => '全部显示';

  @override
  String get retellDisplayHideAll => '全部隐藏';

  @override
  String get retellDisplayHide => '隐藏';

  @override
  String get retellDisplayShow => '显示';

  @override
  String get retellDisplayOriginal => '原文';

  @override
  String get retellDisplayTranslation => '译文';

  @override
  String get retellPromptLanguage => '复述模式';

  @override
  String get retellPromptLanguageOriginal => '看英文';

  @override
  String get retellPromptLanguageTranslation => '看译文';

  @override
  String get retellPromptLanguageTranslationDesc => '字幕显示 AI 译文而非英文，对照译文用英文复述。';

  @override
  String get sentenceTranslationLoadFailed => '翻译失败，点击重试';

  @override
  String get sentenceTranslationQuotaExceeded => 'AI 积分不足，点此升级';

  @override
  String get retellSettingsTitle => '复述设置';

  @override
  String get retellAutoPlaybackPromptTitle => '复述后自动回听？';

  @override
  String get retellAutoPlaybackPromptMessage =>
      '开启后，复述后会自动播放录音，方便你及时纠正发音。你也可以随时在设置中修改。';

  @override
  String get retellAutoPlaybackKeepOff => '暂不开启';

  @override
  String get retellAutoPlaybackEnable => '开启';

  @override
  String get listenAndRepeatAutoPlaybackPromptTitle => '跟读后自动回听？';

  @override
  String get listenAndRepeatAutoPlaybackPromptMessage =>
      '开启后，跟读后会自动播放录音，方便你及时纠正发音。你也可以随时在设置中修改。';

  @override
  String get retellRepeatCount => '每段重复次数';

  @override
  String get retellPauseMode => '段间停顿';

  @override
  String retellPassInfo(int count) {
    return '已练习 $count 遍';
  }

  @override
  String get retellKeywordMethod => '可见词生成方式';

  @override
  String get retellKeywordMethodOff => '关闭';

  @override
  String get retellKeywordMethodRandom => '随机';

  @override
  String get retellKeywordMethodAi => 'AI';

  @override
  String get retellKeywordMethodAiComingSoon => '即将推出';

  @override
  String get retellKeywordRatio => '可见词比例';

  @override
  String get pauseModeSmart => '自动';

  @override
  String get pauseModeFixed => '固定';

  @override
  String get pauseModeMultiplier => '倍数';

  @override
  String get fixedPauseSeconds => '固定间隔';

  @override
  String get pauseMultiplier => '倍数';

  @override
  String get settingsSessionOnly => '设置仅对本次会话生效';

  @override
  String get reviewDifficultPracticeTitle => '难句补练';

  @override
  String get reviewBlindListenDesc => '再次盲听，感受理解力的变化';

  @override
  String get reviewDifficultPracticeDesc => '重听难句，听不懂就跟读补练';

  @override
  String get reviewRetellParagraphDesc => '再次复述，提升理解和表达能力';

  @override
  String get reviewRetellSummaryDesc => '概述全文，梳理整体脉络，检验学习效果';

  @override
  String get reviewBriefingTipDifficultPractice => '先盲听难句，听不懂再跟读加练。';

  @override
  String get reviewBriefingTipRetellSummary => '用 3-5 句话总结全文大意。';

  @override
  String reviewDifficultPracticeProgress(int current, int total) {
    return '第 $current/$total 句';
  }

  @override
  String get reviewDifficultPracticeCompleteTitle => '难句补练完成';

  @override
  String get reviewDifficultPracticeNone => '无需补练的难句，已自动完成';

  @override
  String get exitReviewDifficultPracticeTitle => '退出补练？';

  @override
  String get exitReviewDifficultPracticeConfirmMessage => '进度会保存，下次可继续。';

  @override
  String get downloadErrorStorage => '存储空间不足，请清理后重试。';

  @override
  String get downloadErrorNetwork => '网络异常，请检查网络后重试。';

  @override
  String get downloadErrorCorrupted => '下载文件校验失败，请重试。';

  @override
  String deleteModel(String size) {
    return '删除模型（$size）';
  }

  @override
  String get deleteModelAction => '删除模型';

  @override
  String get deleteModelConfirmTitle => '确认删除模型？';

  @override
  String deleteModelConfirmMessage(String size) {
    return '删除后将释放 $size 存储空间。';
  }

  @override
  String get retryDownload => '重试';

  @override
  String get later => '稍后';

  @override
  String get developer => '开发者';

  @override
  String get developerOptionsEnabled => '开发者选项已开启';

  @override
  String get developerOptionsDisable => '关闭开发者选项';

  @override
  String get timeMachine => '时光机';

  @override
  String get timeMachineUseSystemTime => '使用系统时间';

  @override
  String get timeMachineCurrentTime => '当前调试时间';

  @override
  String get timeMachineSelectDate => '选择日期';

  @override
  String get timeMachineSelectTime => '选择时间';

  @override
  String get timeMachineReset => '恢复系统时间';

  @override
  String get manageSubtitles => '管理字幕';

  @override
  String get localUpload => '本地上传';

  @override
  String get aiTranscription => '云端转录';

  @override
  String get aiTranscriptionSubtitle => '精度高';

  @override
  String get deleteSubtitle => '删除字幕';

  @override
  String get startTranscription => '开始转录';

  @override
  String get alreadyTranscribedWithOption => '已使用该选项转录';

  @override
  String get transcriptionUploading => '上传中…';

  @override
  String get transcriptionCompressing => '音频压缩中…';

  @override
  String get transcriptionProcessing => '转录中…';

  @override
  String get transcriptionComplete => '完成！';

  @override
  String get transcriptionFailed => '转录失败';

  @override
  String get realtimeAsrUnavailable => '实时识别连接失败，请重试';

  @override
  String get transcriptionErrorConnection => '无法连接服务器';

  @override
  String get transcriptionErrorTimeout => '请求超时，请重试';

  @override
  String get transcriptionErrorServer => '请检查音频是否正常，稍后再试';

  @override
  String get transcriptionErrorUnknown => '请检查音频是否正常，稍后再试';

  @override
  String get transcriptionErrorCompression => '音频压缩失败，请检查音频后重试';

  @override
  String get transcriptionErrorCompressedFileTooLarge => '压缩后文件仍超过 25MB';

  @override
  String get transcriptionErrorAudioNotFound => '未找到已上传的音频，请重试。';

  @override
  String get transcriptionErrorAudioExpired => '已上传的音频已过期，请重试。';

  @override
  String get transcriptionErrorRequestInvalid => '转录请求无效，请更新应用后重试。';

  @override
  String get transcriptionErrorApiDeprecated => '当前应用版本已不再受支持，请更新应用。';

  @override
  String get transcriptionEmptyResult => '未检测到语音';

  @override
  String get transcriptionEmptyResultHint => '音频可能包含过多背景噪音。';

  @override
  String transcriptionErrorFileTooLarge(int maxMb) {
    return '文件过大（最大 ${maxMb}MB）';
  }

  @override
  String transcriptionErrorTooLong(int maxMin) {
    return '音频过长（最长 $maxMin 分钟）';
  }

  @override
  String get deleteSubtitleConfirm => '确定删除字幕？';

  @override
  String get deleteSubtitleWarning => '删除字幕将同时清空该音频的所有收藏句子和学习进度。';

  @override
  String get languageAutoDetect => '自动检测';

  @override
  String get mixedLanguageNotSupported => '暂不支持混合语言音频';

  @override
  String get selectLanguage => '选择语言';

  @override
  String get autoMergeShortSentences => '合并短句';

  @override
  String get autoMergeShortSentencesHint => '目标 3-7 秒';

  @override
  String get overwriteExistingSubtitle => '覆盖现有字幕？';

  @override
  String get overwriteExistingSubtitleMessage => '这将替换当前字幕，确定继续吗？';

  @override
  String get overwrite => '覆盖';

  @override
  String get importCloudSubtitle => '从网盘导入匹配字幕';

  @override
  String get downloadPodcastSubtitle => '下载播客字幕';

  @override
  String get downloadPodcastSubtitleSubtitle => '播客已提供字幕，无需转录';

  @override
  String get podcastTranscriptReminderTitle => '播客字幕可能不准确';

  @override
  String get podcastTranscriptReminderMessage =>
      '播客提供的字幕质量参差不齐，可能与音频对不上。如果不准确，可以改用云端转录重新生成字幕。';

  @override
  String get podcastTranscriptReminderConfirm => '知道了';

  @override
  String get downloadSubtitle => '下载字幕';

  @override
  String get downloadSubtitleFailed => '下载字幕失败';

  @override
  String get audioContentEmptyWarning => '疑似空音频';

  @override
  String get audioContentDamagedWarning => '音频异常';

  @override
  String get audioContentSilentWarning => '疑似静音音频';

  @override
  String get transcriptionDamagedConfirmTitle => '音频可能损坏';

  @override
  String get transcriptionDamagedConfirmMessage => '该音频可能已损坏或格式不兼容，仍要转录吗？';

  @override
  String get transcriptionSilentConfirmTitle => '音频疑似为空';

  @override
  String get transcriptionSilentConfirmMessage => '该音频疑似全程静音、无人声，仍要转录吗？';

  @override
  String get transcriptionSilentConfirmProceed => '仍要转录';

  @override
  String transcriptionAudioFileSize(Object size) {
    return '文件大小：$size';
  }

  @override
  String transcriptionAudioDuration(Object duration) {
    return '时长：$duration';
  }

  @override
  String get transcriptionAudioUnknown => '未检测到';

  @override
  String get selectCollection => '合集（可选）';

  @override
  String get noCollection => '无';

  @override
  String get addSubtitle => '添加字幕';

  @override
  String get retryTranscription => '重试';

  @override
  String studyTimeMinutes(int minutes) {
    return '$minutes 分钟';
  }

  @override
  String studyTimeHoursMinutes(int hours, int minutes) {
    return '$hours小时$minutes分钟';
  }

  @override
  String get studyTasks => '学习任务';

  @override
  String get startButton => '开始';

  @override
  String get continueButton => '继续';

  @override
  String streakDays(int count) {
    return '连续 $count 天';
  }

  @override
  String get studyLookupEntry => '查词';

  @override
  String get todayStudyTimeShort => '今日';

  @override
  String get weekStudyTimeShort => '本周';

  @override
  String readyToReview(int count) {
    return '待复习 ($count)';
  }

  @override
  String upcomingReviews(int count) {
    return '待解锁 ($count)';
  }

  @override
  String get recommendedForYou => '为你推荐';

  @override
  String completedSection(int count) {
    return '已学完的材料 ($count)';
  }

  @override
  String get noStudyTasks => '暂无学习任务';

  @override
  String get noStudyTasksHint => '导入音频后即可开始学习。';

  @override
  String get goToLibrary => '去导入音频';

  @override
  String get allDoneTitle => '今日任务完成！';

  @override
  String get allDoneHint => '做得不错，稍后回来复习吧。';

  @override
  String overdueDays(int count) {
    return '$count天前到期';
  }

  @override
  String overdueHours(int count) {
    return '$count小时前到期';
  }

  @override
  String get reviewDue => '待复习';

  @override
  String availableInDays(int count) {
    return '$count 天后';
  }

  @override
  String availableInHours(int count) {
    return '$count 小时后';
  }

  @override
  String subStageLabelFirstLearn(String subStage) {
    return '首次学习 - $subStage';
  }

  @override
  String subStageLabelReview(String reviewName, String subStage) {
    return '$reviewName - $subStage';
  }

  @override
  String get favoritesSentences => '句子';

  @override
  String get favoritesVocabulary => '词汇';

  @override
  String get favoritesNoSentences => '暂无收藏句子';

  @override
  String get favoritesNoSentencesHint => '在精听或跟读中标记难句';

  @override
  String get favoritesNoVocabulary => '暂无收藏词汇';

  @override
  String get favoritesNoVocabularyHint => '在学习中点击单词查词并收藏';

  @override
  String get favoritesItemReview => '复习';

  @override
  String favoritesBookmarkCount(int count) {
    return '$count 句';
  }

  @override
  String get undo => '撤销';

  @override
  String get favoritesSaveVocabulary => '收藏';

  @override
  String get favoritesUnsaveVocabulary => '取消收藏';

  @override
  String get favoritesEditVocabulary => '编辑';

  @override
  String get favoritesEditVocabularyLabel => '显示文本';

  @override
  String get favoritesEditVocabularyEmpty => '内容不能为空';

  @override
  String favoritesEditVocabularyTooLong(int max) {
    return '最多 $max 个字符';
  }

  @override
  String get favoritesAiLookup => 'AI';

  @override
  String get bookmarkReviewTitle => '收藏句复习';

  @override
  String get bookmarkReviewStart => '开始复习';

  @override
  String bookmarkReviewDueCount(int count) {
    return '待复习 $count 个';
  }

  @override
  String get bookmarkReviewNothingToReview => '暂无待复习内容';

  @override
  String favoriteVocabularyReviewDueCount(int count) {
    return '待复习 $count 个';
  }

  @override
  String get favoriteReviewNothingToReview => '暂无待复习内容';

  @override
  String get bookmarkReviewComplete => '复习完成';

  @override
  String get bookmarkReviewAudioSkipped => '音频不可用，跳过该句';

  @override
  String bookmarkReviewFromAudio(String name) {
    return '来自：$name';
  }

  @override
  String get favoriteSourceMaterialNotFound => '来源材料未找到';

  @override
  String get bookmarkReviewUnsave => '取消收藏';

  @override
  String get bookmarkReviewTapReplay => '听一遍，想一想';

  @override
  String get bookmarkReviewLoadingAudio => '正在加载音频…';

  @override
  String get bookmarkReviewPlaying => '正在播放';

  @override
  String get bookmarkReviewPlayOriginal => '再听一遍';

  @override
  String get bookmarkReviewTapRetry => '点按重试';

  @override
  String get bookmarkReviewListenPrompt => '点按可从头重播';

  @override
  String get bookmarkReviewReadyTitle => '查看答案';

  @override
  String get bookmarkReviewCompleted => '全部完成！';

  @override
  String get bookmarkReviewUnsaveFailed => '取消收藏失败，请重试。';

  @override
  String get bookmarkReviewSettingsTitle => '复习设置';

  @override
  String get bookmarkReviewShowVideo => '显示视频画面';

  @override
  String get bookmarkReviewShowNextReviewTime => '显示下次复习时间';

  @override
  String get favoriteReviewAutoPlayFront => '自动播放正面';

  @override
  String get favoriteReviewAutoPlayBack => '自动播放背面';

  @override
  String get favoriteReviewAdvanceMode => '复习模式';

  @override
  String get favoriteReviewAdvanceModeManual => '手动';

  @override
  String get favoriteReviewAdvanceModeAuto => '自动';

  @override
  String get favoriteReviewAutoAdvancePromptTitle => '收藏复习自动推进？';

  @override
  String get favoriteReviewAutoAdvancePromptMessage =>
      '开启后，卡片将自动翻面并进入下一张。可随时在复习设置中调整。';

  @override
  String get favoriteReviewAutoAdvanceDelay => '等待时长';

  @override
  String get favoriteReviewAutoAdvanceDelayHint => '播放结束后自动执行下一步前的等待时间';

  @override
  String favoriteReviewAutoAdvanceDelaySeconds(int seconds) {
    return '$seconds 秒';
  }

  @override
  String get favoriteReviewAutoAdvanceCountdown => '倒计时结束后自动执行';

  @override
  String get favoriteReviewLearnAhead => '提前学习';

  @override
  String get favoriteReviewLearnAheadHint => '复习完其他卡片后，提前复习此时间内到期的卡片';

  @override
  String get favoriteReviewLearnAheadOff => '不提前';

  @override
  String favoriteReviewLearnAheadMinutes(int minutes) {
    return '$minutes 分钟';
  }

  @override
  String get studyFavoriteSentences => '收藏句子';

  @override
  String get studyFavoriteVocabulary => '收藏词汇';

  @override
  String get favoriteReviewStudyPageMinDueCount => '学习页显示条件';

  @override
  String get favoriteReviewStudyPageMinDueCountHint =>
      '收藏句子或收藏词汇到期达到此数量时，在学习页显示对应的复习入口';

  @override
  String favoriteReviewStudyPageMinDueCountValue(int count) {
    return '$count 个';
  }

  @override
  String get favoriteReviewShowVocabularyOnFront => '正面显示词汇';

  @override
  String get favoriteReviewShowWordDefinitionOnFront => '正面显示释义';

  @override
  String get favoriteReviewShowWordDefinitionOnFrontHint => '仅对单词有效';

  @override
  String get favoriteReviewSentenceSettings => '收藏句子复习';

  @override
  String get favoriteReviewVocabularySettings => '收藏词汇复习';

  @override
  String get bookmarkReviewOrder => '复习顺序';

  @override
  String get bookmarkReviewOrderSmart => '自动';

  @override
  String get bookmarkReviewOrderDueAt => '最早到期优先';

  @override
  String get bookmarkReviewOrderRandom => '随机';

  @override
  String get bookmarkReviewRatingAgain => '听不懂';

  @override
  String get bookmarkReviewRatingGood => '听懂了';

  @override
  String get favoriteVocabularyReviewTitle => '收藏词汇复习';

  @override
  String get favoriteVocabularyReviewCompleted => '全部完成！';

  @override
  String get favoriteVocabularyReviewTapReplay => '点按重播';

  @override
  String get favoriteVocabularyReviewLoadingAudio => '正在加载音频…';

  @override
  String get favoriteVocabularyReviewPlaying => '正在播放';

  @override
  String get favoriteVocabularyReviewTapRetry => '点按重试';

  @override
  String get favoriteVocabularyReviewAudioSkipped => '音频不可用，点按重试';

  @override
  String get favoriteVocabularyReviewReadyTitle => '查看答案';

  @override
  String get bookmarkReviewRatingEasy => '轻松听懂';

  @override
  String get difficultPracticeSettings => '练习设置';

  @override
  String get difficultPracticeSettingsHint => '设置仅对本次练习有效';

  @override
  String get difficultPracticeBlindListenRepeat => '盲听循环次数';

  @override
  String get difficultPracticeShadowReadingRepeat => '跟读循环次数';

  @override
  String get inputWordsShort => '输入';

  @override
  String get outputWordsShort => '输出';

  @override
  String listenTimeWords(String time, String words) {
    return '听: $time · $words词';
  }

  @override
  String speakTimeWords(String time, String words) {
    return '说: $time · $words词';
  }

  @override
  String get learnedWordFormsShort => '词汇量';

  @override
  String get learnedWordsEmptyHint => '还没有记录到已学词汇，先完成一些学习内容吧。';

  @override
  String get learnedWordsSortTimeAsc => '最早学习';

  @override
  String get learnedWordsSortTimeDesc => '最近学习';

  @override
  String get flashcardComplete => '复习完成';

  @override
  String get flashcardSortAlphaAsc => 'A → Z';

  @override
  String get flashcardSortAlphaDesc => 'Z → A';

  @override
  String get freePlay => '随心听';

  @override
  String get wordAiAnalysis => 'AI 解析';

  @override
  String get wordAiContextMeaning => '语境释义';

  @override
  String get wordAiCollocations => '常见搭配';

  @override
  String get wordAiUsage => '用法要点';

  @override
  String get wordAiWordFamily => '词族扩展';

  @override
  String get storage => '数据';

  @override
  String get other => '其它';

  @override
  String get aboutEchoLoop => '关于 Echo Loop';

  @override
  String get helpAndSupport => '帮助与支持';

  @override
  String get appInformation => '应用信息';

  @override
  String get clearCache => '清除缓存';

  @override
  String get clearCacheConfirm => '将清理临时缓存以释放空间，不影响学习记录和收藏，需要时自动重新生成。是否继续？';

  @override
  String get clearCacheSuccess => '缓存已清除';

  @override
  String clearCacheSuccessWithSize(String size) {
    return '缓存已清除，释放了 $size';
  }

  @override
  String get clearCacheEmpty => '缓存已为空';

  @override
  String get confirm => '确认';

  @override
  String get autoCompletedNoDifficultReview => '0 个难句，已跳过';

  @override
  String get termsOfService => '服务条款';

  @override
  String get privacyPolicy => '隐私政策';

  @override
  String get feedback => '反馈与建议';

  @override
  String get feedbackHint => '请描述你的建议或遇到的问题';

  @override
  String get feedbackAdd => '添加附件';

  @override
  String get feedbackPrivacy => '最多 10 个附件，总计不超过 100 MB。';

  @override
  String get feedbackLogin => '登录后提交反馈';

  @override
  String get feedbackSubmit => '提交反馈';

  @override
  String get feedbackSubmitting => '正在提交…';

  @override
  String get feedbackSuccess => '反馈已提交，感谢你的帮助！';

  @override
  String get feedbackFailed => '提交失败，请重试';

  @override
  String get feedbackInvalid => '无法添加附件，请检查文件和大小限制';

  @override
  String get feedbackEmailHint => '也可以发邮件联系我们';

  @override
  String get rateOnAppStore => '去 App Store 评价';

  @override
  String get rateOnGooglePlay => '去 Google Play 评价';

  @override
  String get joinCommunity => '加入学习社群';

  @override
  String get aboutCommunity => '加入社区';

  @override
  String get joinCommunityInviteSubtitle => '找资源，找搭子，反馈建议';

  @override
  String get viewSourceCode => '开源项目';

  @override
  String updateAvailable(String version) {
    return '发现新版本 v$version';
  }

  @override
  String get updateNow => '立即更新';

  @override
  String get updateLater => '稍后提醒';

  @override
  String get forceUpdateTitle => '需要更新';

  @override
  String get forceUpdateMessage => '当前版本已不再受支持，请更新以继续使用。';

  @override
  String get releaseNotesTitle => '更新内容';

  @override
  String get copyDownloadLink => '复制下载链接';

  @override
  String get linkCopied => '已复制';

  @override
  String get checkForUpdate => '检查更新';

  @override
  String get alreadyLatest => '已是最新版本';

  @override
  String get checkUpdateFailed => '检查失败，请检查网络';

  @override
  String get demoMode => '演示模式';

  @override
  String get practiceRemoveMark => '取消收藏';

  @override
  String get practiceAddMark => '重新收藏';

  @override
  String get blindListenListeningHint => '认真听...';

  @override
  String get blindListenPreListenHint => '先听再回忆';

  @override
  String get blindListenSettingsTitle => '盲听设置';

  @override
  String get blindListenPauseBetween => '段间停顿';

  @override
  String get blindListenTargetDuration => '段落时长';

  @override
  String get blindListenDisplayHideAll => '隐藏字幕';

  @override
  String get blindListenRecallHint => '回想刚才听到的内容';

  @override
  String get blindListenControlModeAutoDesc => '自动重复、自动停顿、自动下一段';

  @override
  String get blindListenControlModeManualDesc => '手动重听、手动下一段';

  @override
  String get blindListenNoParagraph => '不分段';

  @override
  String blindListenParagraphCount(int count) {
    return '$count 个段落';
  }

  @override
  String get resetLearningProgress => '重置学习进度';

  @override
  String get resetLearningProgressConfirmTitle => '重置学习进度？';

  @override
  String resetLearningProgressConfirmMessage(String name) {
    return '将清除「$name」的所有学习进度，此操作不可撤销。';
  }

  @override
  String get resetLearningProgressDone => '学习进度已重置';

  @override
  String get pauseLearning => '暂停学习';

  @override
  String get resumeLearning => '恢复学习';

  @override
  String get pausedChipLabel => '已暂停';

  @override
  String get pauseLearningConfirmTitle => '暂停学习？';

  @override
  String get pauseLearningConfirmMessage => '该音频将停止复习调度，可随时恢复学习。';

  @override
  String reviewReminderBody(String audioName, int round) {
    return '$audioName · 第$round轮复习时间到了';
  }

  @override
  String get reviewReminderSavedBody1 => '复习一下收藏的句子和单词吧';

  @override
  String get reviewReminderSavedBody2 => '听一遍收藏的句子，巩固记忆';

  @override
  String get reviewReminderSavedBody3 => '碎片时间听几句，积少成多';

  @override
  String get reviewReminderSavedBody4 => '收藏的句子在等你，来复习一下';

  @override
  String get reviewReminderSavedBody5 => '反复听才能记住，来复习吧';

  @override
  String get reviewReminderSavedBody6 => '收藏的好句子，多听几遍才是你的';

  @override
  String get reviewReminderSavedBody7 => '间隔重复是记忆的关键，来听一轮';

  @override
  String get reviewReminderSavedBody8 => '熟悉的句子再听一遍，会有新感觉';

  @override
  String get reviewReminderSavedBody9 => '收藏了就要复习，不然会忘';

  @override
  String get reviewReminderSavedBody10 => '听力靠积累，来复习收藏的句子';

  @override
  String get stageBlindListen => '盲听';

  @override
  String get stageIntensiveListen => '精听';

  @override
  String get stageListenAndRepeat => '跟读';

  @override
  String get stageRetell => '复述';

  @override
  String get stageReviewDifficultPractice => '难句补练';

  @override
  String get stageBookmarkReview => '句子复习';

  @override
  String get stageFlashcard => '词汇复习';

  @override
  String stageBreakdownTitle(String date) {
    return '$date';
  }

  @override
  String get stageBreakdownToday => '（今天）';

  @override
  String get stageBreakdownTotal => '合计';

  @override
  String get stageBreakdownLessThanOneMin => '<1分';

  @override
  String get stageBreakdownListenShort => '听';

  @override
  String get stageBreakdownSpeakShort => '说';

  @override
  String get todayNewWordsShort => '新词';

  @override
  String get stageBreakdownNoStageData => '详细分布数据从此版本开始记录';

  @override
  String get stageBreakdownNoRecord => '当天没有学习记录';

  @override
  String get chartLegendListening => '听';

  @override
  String get chartLegendSpeaking => '说';

  @override
  String get chartLegendOther => '其它';

  @override
  String get chartLegendOtherHint => '思考、停顿等';

  @override
  String get reminderSettings => '复习提醒';

  @override
  String get savedReviewReminderSection => '收藏复习';

  @override
  String get savedReviewReminderToggle => '每日提醒';

  @override
  String get savedReviewReminderTime => '每日提醒时间';

  @override
  String get savedReviewReminderDescription => '每天定时提醒你复习收藏的句子和单词。';

  @override
  String get audioReviewReminderSection => '音视频复习';

  @override
  String get audioReviewReminderToggle => '到期提醒';

  @override
  String get audioReviewReminderDescription => '音频或视频到达复习时间时提醒你。';

  @override
  String get notificationPromptTitle => '开启提醒，让记忆更牢';

  @override
  String get notificationPromptBody => '记得牢的关键是适时回顾。我们只在关键节点轻轻提醒。';

  @override
  String get notificationPromptTitleLearning => '记得及时复习';

  @override
  String get notificationPromptBodyLearning => '开启提醒，我们会在合适的时间提醒你巩固刚学过的内容。';

  @override
  String get notificationPromptTitleBookmark => '收藏后别忘复习';

  @override
  String get notificationPromptBodyBookmark => '开启提醒，帮你定时回顾收藏内容。';

  @override
  String get notificationPromptCtaGrant => '开启提醒';

  @override
  String get notificationPromptCtaDismiss => '稍后再说';

  @override
  String get notificationDisabledBanner => '通知已关闭，将无法接收复习提醒。';

  @override
  String get notificationDisabledBannerCta => '前往设置';

  @override
  String get notificationNotGrantedBanner => '允许通知，按时收到每日复习提醒。';

  @override
  String get notificationNotGrantedBannerCta => '开启';

  @override
  String recentCompletions(int count) {
    return '最近完成任务 ($count)';
  }

  @override
  String get timeAgoJustNow => '刚刚';

  @override
  String timeAgoMinutes(int minutes) {
    return '$minutes分钟前';
  }

  @override
  String timeAgoHours(int hours) {
    return '$hours小时前';
  }

  @override
  String timeFromNowSeconds(int seconds) {
    return '$seconds秒后';
  }

  @override
  String get exportAudio => '导出音频';

  @override
  String get exportAudioFile => '音频';

  @override
  String get exportVideo => '导出视频';

  @override
  String get exportVideoFile => '视频';

  @override
  String get exportSubtitleFile => '字幕';

  @override
  String get exportSelectFiles => '选择要导出的文件';

  @override
  String get exportPdf => '导出 PDF';

  @override
  String get pdfExporting => '正在生成 PDF…';

  @override
  String pdfExportFailed(String error) {
    return '导出 PDF 失败：$error';
  }

  @override
  String pdfMetaDuration(String duration) {
    return '时长 $duration';
  }

  @override
  String pdfMetaSentences(int count) {
    return '$count 句';
  }

  @override
  String pdfMetaWords(int count) {
    return '$count 词';
  }

  @override
  String get pdfAppendixTitle => '附录 · 句子解析';

  @override
  String get pdfPreviewTitle => '导出预览';

  @override
  String get pdfShare => '分享';

  @override
  String get pdfOptionTranslation => '难句译文';

  @override
  String get pdfOptionVocab => '收藏词汇释义';

  @override
  String get pdfOptionAnalysis => '难句讲解';

  @override
  String get pdfExportReminderTitle => 'PDF 是你的复习笔记';

  @override
  String get pdfExportReminderMessage =>
      '建议完成首次学习后再导出 PDF。\n\n精听、跟读、盲听帮助你掌握内容，PDF 会整理你的翻译、解析和收藏词汇，方便之后复习。';

  @override
  String get pdfExportReminderConfirm => '知道了';

  @override
  String get exportSuccess => '导出完成';

  @override
  String get activityCalendar => '学习日历';

  @override
  String get studyDurationNoRecords => '暂无学习记录';

  @override
  String monthlySummaryTitle(String month) {
    return '$month月统计';
  }

  @override
  String get unitMinute => '分钟';

  @override
  String get unitHour => '小时';

  @override
  String get unitDay => '天';

  @override
  String hourMinuteUnit(int minutes) {
    return '小时$minutes分';
  }

  @override
  String get unitSecond => '秒';

  @override
  String get unitItem => '项';

  @override
  String get monthlyTotal => '总计';

  @override
  String get monthlyActiveDays => '学习天数';

  @override
  String get monthlyAvgPerDay => '日均';

  @override
  String get monthlyBestStreak => '最长连续';

  @override
  String get senseGroupSplit => '拆分意群';

  @override
  String get senseGroupLoading => '拆分中...';

  @override
  String get senseGroupSingleGroup => '此句为单个意群';

  @override
  String get senseGroupSave => '收藏';

  @override
  String get senseGroupSaved => '已收藏';

  @override
  String get annotationBtnSenseGroup => '意群';

  @override
  String get annotationBtnSenseGroupMedium => '大意群';

  @override
  String get annotationBtnSenseGroupFine => '小意群';

  @override
  String get annotationBtnTranslation => '翻译';

  @override
  String get annotationBtnAnalysis => '解析';

  @override
  String get senseGroupLoadFailed => '意群拆分失败，请重试';

  @override
  String get senseGroupSignInRequiredTitle => '登录后使用 AI 功能';

  @override
  String get senseGroupSignInRequiredMessage => '使用 AI 功能前，请先登录。';

  @override
  String get pronunciationSignInRequiredTitle => '登录后播放发音';

  @override
  String get pronunciationSignInRequiredMessage => '请登录后播放单词或句子发音。';

  @override
  String get lookupSignInRequiredTitle => '登录后查词';

  @override
  String get lookupSignInRequiredMessage => '查词需要使用账号服务，请先登录。';

  @override
  String get senseGroupWordTimestampsMissing => '导入的字幕没有词级时间戳，无法播放意群，可尝试云端转录';

  @override
  String get transcriptionSignInRequiredTitle => '登录后使用 AI 转录';

  @override
  String get transcriptionSignInRequiredMessage =>
      'AI 转录需要使用云端转录服务。登录后可以继续用 AI 生成字幕。';

  @override
  String get senseGroupNotAvailable => '当前音频暂不支持意群播放';

  @override
  String get wordTimestampsNotFound => '词级字幕未找到，请重启应用重试';

  @override
  String get recycleBinTitle => '回收站';

  @override
  String get reviewStatisticsTitle => '复习统计';

  @override
  String get reviewStatisticsAll => '全部';

  @override
  String get reviewStatisticsSentences => '收藏句子';

  @override
  String get reviewStatisticsVocabulary => '收藏词汇';

  @override
  String get reviewStatisticsTodayOverview => '今日概览';

  @override
  String get reviewStatisticsTodayCompleted => '今日已复习';

  @override
  String get reviewCompletionReviewed => '复习条数';

  @override
  String get reviewStatusRemaining => '剩余';

  @override
  String get reviewStatisticsDuration => '复习时长';

  @override
  String reviewStatisticsCurrentDue(String count) {
    return '现在可复习 $count';
  }

  @override
  String reviewStatisticsCurrentDueBreakdown(Object overdue, Object today) {
    return '其中 $overdue 项逾期，$today 项今天已到期';
  }

  @override
  String get reviewStatisticsStreak => '连续复习';

  @override
  String reviewStatisticsStreakExplanation(int count) {
    return '连续 $count 天都有复习记录';
  }

  @override
  String get reviewStatisticsLearningRhythm => '学习节奏';

  @override
  String get reviewStatisticsTrend => '近 30 天复习趋势';

  @override
  String get reviewStatisticsTrendExplanation => '每天完成的不同收藏内容';

  @override
  String get reviewStatisticsReviewPlan => '复习安排';

  @override
  String get reviewStatisticsUpcoming => '未来 7 天复习安排（含今天）';

  @override
  String get reviewStatisticsUpcomingExplanation => '每天到期的收藏内容';

  @override
  String get reviewStatisticsTodayShort => '今天';

  @override
  String get reviewStatisticsRecentPerformance => '近期表现';

  @override
  String get reviewStatisticsRatings => '近 30 天记忆保持率';

  @override
  String get reviewStatisticsRetentionRate => '保持率';

  @override
  String get reviewStatisticsRetentionExplanation =>
      '每项内容仅统计首次复习结果。\n保持率 = (听懂了 + 轻松听懂) / 总数';

  @override
  String get reviewStatisticsEmptyRatings => '暂无评分记录';

  @override
  String get reviewStatisticsContent => '累计复习内容';

  @override
  String get reviewStatisticsContentExplanation => '至少完成过一次复习';

  @override
  String get reviewStatisticsHistory => '历史足迹';

  @override
  String reviewStatisticsItemCount(int count) {
    return '$count 项';
  }

  @override
  String get reviewStatisticsLoadError => '统计加载失败';

  @override
  String get recycleBinEmpty => '没有已移除的内容';

  @override
  String get recycleBinClearAll => '清空';

  @override
  String recycleBinClearAllConfirm(int count) {
    return '永久删除全部 $count 条内容？此操作不可撤销。';
  }

  @override
  String get recycleBinSortTimeDesc => '最近移除';

  @override
  String get recycleBinSortTimeAsc => '最早移除';

  @override
  String recycleBinItemCount(int count) {
    return '$count 条';
  }

  @override
  String filesSelected(int count) {
    return '已选择 $count 个文件';
  }

  @override
  String processingFileOf(int current, int total) {
    return '正在处理 $current/$total...';
  }

  @override
  String importingFileProgress(int current, int total, String name) {
    return '正在导入 $current/$total：$name';
  }

  @override
  String multipleAudioAdded(int count) {
    return '已添加 $count 个素材';
  }

  @override
  String audioImportedCount(int count) {
    return '成功导入 $count 个素材';
  }

  @override
  String audioImportedWithSubtitleCount(int count) {
    return '其中 $count 个包含字幕';
  }

  @override
  String duplicatesSkipped(int count) {
    return '跳过 $count 个重复项';
  }

  @override
  String importFailedCount(int count) {
    return '失败 $count 个';
  }

  @override
  String get duplicatesSkippedDetail => '以下素材与本合集中已有素材内容完全相同，已跳过：';

  @override
  String duplicateExistingFileName(String name) {
    return '重复文件名: $name';
  }

  @override
  String duplicateOfExisting(String name) {
    return '与「$name」内容相同';
  }

  @override
  String get removeFile => '移除';

  @override
  String get dictionaryLookupFailed => '查词失败，请检查网络后重试';

  @override
  String dictionaryBaseFormHint(String lemma) {
    return '以下为原形「$lemma」的查词结果';
  }

  @override
  String get download => '下载';

  @override
  String get retry => '重试';

  @override
  String get mediaPreparingHint => '正在下载音频和字幕…';

  @override
  String get guideNext => '下一步';

  @override
  String get guideDone => '知道了';

  @override
  String get guideSkip => '跳过';

  @override
  String get guideLibraryCreateCollectionDescription => '点击这里，可以创建新的合集。';

  @override
  String get guideCollectionAudioMenuDescription =>
      '点击这里，可以管理该音频的字幕、所属合集、标签等信息。';

  @override
  String get guideCollectionUploadDescription => '点击这里，可以上传你自己的音频。';

  @override
  String get guidePlanAddSubtitleTitle => '添加字幕';

  @override
  String get guidePlanAddSubtitleDescription =>
      '可以用 AI 一键生成字幕，或上传本地字幕文件。完成后即可开始学习这段音频。';

  @override
  String get guidePlanFreePlayTitle => '随心听';

  @override
  String get guidePlanFreePlayDescription =>
      '这是一个全能、灵活的音频播放器，你可以按照自己的节奏随心听、随心练。';

  @override
  String get guidePlanStartLearningTitle => '按计划学习';

  @override
  String get guidePlanStartLearningDescription =>
      '点击这里即可按照学习计划逐步学习。Echo Loop 会自动引导你学习，并及时提醒你复习。';

  @override
  String get guidePlanPauseLearningTitle => '暂停学习';

  @override
  String get guidePlanPauseLearningDescription =>
      '如果你不想继续学这段音频，可以随时在这里暂停。该音频将停止复习提醒，之后可一键恢复。';

  @override
  String get guideRetellSkipTitle => '跳过本次复述';

  @override
  String get guideRetellSkipDescription => '复述能快速提升口语；如果当前更想专注练听力，可以点这里跳过本次复述。';

  @override
  String get learningProgressLoadFailed => '学习进度加载失败，请稍后重试';

  @override
  String get guideStudyStatsHeaderTitle => '今日学习统计';

  @override
  String get guideStudyStatsHeaderDescription =>
      '今天的听力时长、口语练习时长和新学词汇量都汇总在这里。点击卡片或柱状图，可查看更详细的数据分布。';

  @override
  String get guideStudyStreakDescription => '点击这里查看学习日历';

  @override
  String get guideFavoritesSentencesListDescription => '这里是你收藏的句子，并按来源分组展示。';

  @override
  String get guideFavoritesVocabularyListDescription => '这里是你收藏的单词、词组、意群。';

  @override
  String get guideSentenceTileBodyDescription => '点击句子从这里开始播放。';

  @override
  String get guideSentenceTileExplanationDescription => '点击左侧讲解图标查看这句话的讲解。';

  @override
  String get viewSentenceExplanation => '查看句子讲解';

  @override
  String get guideSubtitleEditorBoundaryHandleDescription =>
      '拖动波形图上的红绿手柄，可以调整当前句子的起止时间。';

  @override
  String get guideSubtitleEditorSentencePlayDescription => '点击左侧播放按钮，可以播放这一句。';

  @override
  String get guideSubtitleEditorSentenceMenuDescription => '点击右侧菜单，可以合并或删除这一句。';

  @override
  String get guideSentenceAnnotationSentenceDescription =>
      '点击或长按选中文本，即可查看词典释义。';

  @override
  String get guideSentenceAnnotationSenseGroupDescription => '按意群切分，帮你轻松听懂长难句。';

  @override
  String get guideSentenceAnnotationAnalysisDescription =>
      '查看这句话的语法、重点短语、听力要点。';

  @override
  String get resetNewUserGuide => '重置新手引导';

  @override
  String get resetNewUserGuideDone => '新手引导已重置';

  @override
  String get resetOnboarding => '重置 Onboarding 问卷';

  @override
  String get resetOnboardingDone => 'Onboarding 已重置，请重启 App 以重新进入问卷';

  @override
  String get discoverCommunityCollections => '发现资源';

  @override
  String get discoverCategoryAll => '全部';

  @override
  String get discoverEmpty => '暂无精选合集';

  @override
  String get discoverLoadFailed => '加载失败，点击重试';

  @override
  String get discoverRetry => '重试';

  @override
  String get discoverPodcastEntryTitle => 'Apple 播客';

  @override
  String get discoverPodcastEmpty => '暂无精选播客';

  @override
  String get podcastSignInRequiredMessage => '登录后可以将精选播客添加到我的合集，并继续学习后续单集。';

  @override
  String get podcastPreviewSubscribeFailed =>
      '添加失败。部分 RSS 或 Apple Podcasts 在当前网络环境下可能不可访问，请稍后重试或切换网络。';

  @override
  String get podcastEnrollNeededTitle => '需要先添加播客';

  @override
  String get podcastEnrollNeededMessage => '添加到我的合集后，就可以下载并学习这期节目。';

  @override
  String get podcastPreviewNetworkFailed =>
      '无法获取播客内容。Apple Podcasts 或部分 RSS 源在当前网络下可能不可访问，请稍后重试或切换网络。';

  @override
  String get podcastPreviewAppleFailed =>
      '无法解析 Apple Podcasts 链接。当前网络可能无法访问 Apple 播客查询服务，请稍后重试或切换网络。';

  @override
  String get podcastPreviewParseFailed => '播客源格式暂不支持，无法读取单集列表。';

  @override
  String get podcastFeedBlocked => '该播客源在当前网络下拦截了自动访问。请稍后重试，或切换到其他网络。';

  @override
  String get podcastPreviewEmpty => '暂未获取到单集。';

  @override
  String get localCollectionBadge => '本地';

  @override
  String get communityBadge => '共享';

  @override
  String get communityDeprecatedBadge => '已下架';

  @override
  String get podcastCollectionBadge => '播客';

  @override
  String get addToMyCollections => '添加到我的合集';

  @override
  String get communityCollectionSignInRequiredTitle => '登录后添加合集';

  @override
  String get communityCollectionSignInRequiredMessage =>
      '登录后可以将共享合集添加到我的合集，并同步后续内容。';

  @override
  String get favoriteSignInRequiredTitle => '登录后收藏';

  @override
  String get favoriteSignInRequiredMessage => '收藏会同步到你的账号，登录后即可保存。';

  @override
  String get goLearn => '去学习';

  @override
  String get communityCollectionAdded => '已添加';

  @override
  String get removeCollection => '移除';

  @override
  String get enrollSucceeded => '已添加到我的合集';

  @override
  String get enrollFailed => '添加失败，请检查网络后重试';

  @override
  String removeCollectionConfirmTitle(String name) {
    return '移除「$name」？';
  }

  @override
  String get deleteLearningDataHint => '学习记录和收藏的句子、词汇将一并删除，不可恢复。';

  @override
  String get communityCollectionDeprecated => '该合集已移除，本地副本仍可继续使用。';

  @override
  String get communityCollectionRefreshFailed => '同步失败，下拉重试';

  @override
  String get communityFileUnavailable => '该文件已从共享合集中移除';

  @override
  String communityFilesRemoved(int count) {
    return '共享合集中有 $count 个文件已移除';
  }

  @override
  String get downloadCancel => '取消下载';

  @override
  String downloadFailed(String name) {
    return '《$name》下载失败，请重试';
  }

  @override
  String get updateCommunitySubtitle => '更新字幕';

  @override
  String get communitySubtitleUpdated => '字幕已更新';

  @override
  String get communitySubtitleUpdateFailed => '字幕更新失败，请重试';

  @override
  String get downloadLoading => '加载中';

  @override
  String get backgroundDownloadRunningTitle => '正在下载';

  @override
  String get backgroundDownloadCompleteTitle => '下载完成';

  @override
  String get backgroundDownloadFailedTitle => '下载失败';

  @override
  String get onboardingBack => '上一步';

  @override
  String get onboardingContinue => '继续';

  @override
  String get onboardingExamPrompt => '你当前在备考哪一类考试？';

  @override
  String get onboardingExamGaokao => '中高考';

  @override
  String get onboardingExamCet => '大学四六级';

  @override
  String get onboardingExamTem => '专四专八';

  @override
  String get onboardingExamIelts => '雅思 IELTS';

  @override
  String get onboardingExamToefl => '托福 TOEFL';

  @override
  String get onboardingExamOther => '其他';

  @override
  String get onboardingSummaryEyebrow => '你知道么？';

  @override
  String get onboardingSummaryHeadline => '提升英语听说，\n关键不在听得更多，\n而在练得更透';

  @override
  String get onboardingSummaryPoint1 => '选择适合你水平的音频反复练习';

  @override
  String get onboardingSummaryPoint2 => '按意群理解内容，在语境中掌握词汇';

  @override
  String get onboardingSummaryPoint3 => '通过大量精听和跟读积累输入与语感';

  @override
  String get onboardingSummaryPoint4 => '通过复述练习口语，把听懂变成会说';

  @override
  String get onboardingStart => '开始学习';

  @override
  String get onboardingQ1Prompt => '你练习英语听说的主要目标是什么？';

  @override
  String get onboardingQ1OptionExam => '应对考试';

  @override
  String get onboardingQ1OptionDaily => '日常交流';

  @override
  String get onboardingQ1OptionWork => '工作沟通';

  @override
  String get onboardingQ1OptionTravel => '出国旅行';

  @override
  String get onboardingQ1OptionContent => '听懂影视播客';

  @override
  String get onboardingQ1OptionOther => '其他';

  @override
  String get onboardingQ2Prompt => '你计划每天练习多久？';

  @override
  String get onboardingQ2Option5 => '约 5 分钟';

  @override
  String get onboardingQ2Option10 => '约 10 分钟';

  @override
  String get onboardingQ2Option20 => '约 20 分钟';

  @override
  String get onboardingQ2Option30 => '30 分钟以上';

  @override
  String get onboardingQ3Prompt => '你是从哪里知道我们的？';

  @override
  String get onboardingQ3OptionAppStore => '应用商店';

  @override
  String get onboardingQ3OptionYoutube => 'YouTube';

  @override
  String get onboardingQ3OptionReddit => 'Reddit';

  @override
  String get onboardingQ3OptionXTwitter => 'X';

  @override
  String get onboardingQ3OptionXiaohongshu => '小红书';

  @override
  String get onboardingQ3OptionWechat => '微信';

  @override
  String get onboardingQ3OptionBilibili => 'B 站';

  @override
  String get onboardingQ3OptionGithub => 'GitHub';

  @override
  String get onboardingQ3OptionFriend => '朋友推荐';

  @override
  String get onboardingQ3OptionOther => '其他';

  @override
  String get onboardingQ3OptionShortVideo => '短视频';

  @override
  String get onboardingQ3OptionSearchEngine => '搜索引擎';

  @override
  String get onboardingQ3OptionAiAssistant => 'AI 助手';

  @override
  String get onboardingQ3OptionTeacherSchool => '老师 / 学校';

  @override
  String get onboardingQ3OtherHint => '可选，告诉我们具体是从哪里知道的';

  @override
  String get onboardingPermissionsHint => '为了保证体验我们将请求以下权限';

  @override
  String get onboardingPermissionsNotification => '系统通知';

  @override
  String get onboardingPermissionsMicrophone => '录音';

  @override
  String get playbackSection => '播放';

  @override
  String get learningSection => '学习';

  @override
  String get learningSettings => '学习设置';

  @override
  String get dailyGoalSetting => '每日学习目标';

  @override
  String get dailyGoalSettingSubtitle => '每天计划学习的时长';

  @override
  String dailyGoalMinutesValue(int minutes) {
    return '$minutes 分钟';
  }

  @override
  String get activityDayCheckedInSemantics => '，已完成每日目标';

  @override
  String get dailyGoalTodayTitle => '今日目标';

  @override
  String dailyGoalStudiedLabel(int minutes) {
    return '已学 $minutes 分钟';
  }

  @override
  String dailyGoalTargetLabel(int minutes) {
    return '目标 $minutes 分钟';
  }

  @override
  String get dailyGoalTodayCheckedIn => '今日已打卡';

  @override
  String get monthlyCheckInDays => '打卡天数';

  @override
  String get activityLegendCheckedIn => '已完成每日目标';

  @override
  String get dailyGoalAchievedTitle => '今日目标达成！';

  @override
  String dailyGoalCompletedToast(int minutes) {
    return '今日 $minutes 分钟学习目标已完成！';
  }

  @override
  String get showRecommendationToggle => '显示推荐卡片';

  @override
  String get showRecommendationSubtitle => '在学习页显示「为你推荐」卡片';

  @override
  String get hideRecommendationTooltip => '关闭推荐';

  @override
  String get hideRecommendationTitle => '隐藏推荐卡片？';

  @override
  String get hideRecommendationMessage =>
      '隐藏后学习页将不再显示推荐。如需恢复，可在「我的 › 显示设置」中重新开启。';

  @override
  String get showWeeklyChartToggle => '显示周学习时长';

  @override
  String get showWeeklyChartSubtitle => '在学习页显示本周学习时长图';

  @override
  String get showPlaybackSpeedButtonToggle => '显示倍速调节按钮';

  @override
  String get showPlaybackSpeedButtonSubtitle => '在学习任务中显示倍速调节按钮。';

  @override
  String get playbackSpeedDragHint => '上下滑动 · 松手应用';

  @override
  String get hideWeeklyChartTooltip => '关闭周学习时长';

  @override
  String get hideWeeklyChartTitle => '隐藏周学习时长图？';

  @override
  String get hideWeeklyChartMessage =>
      '隐藏后学习页将不再显示周学习时长图。如需恢复，可在「我的 › 显示设置」中重新开启。';

  @override
  String get speakingPracticeSection => '口语练习';

  @override
  String get autoSkipRetellToggle => '自动跳过复述';

  @override
  String get autoSkipRetellSubtitle => '学习计划遇到复述任务时自动跳过';

  @override
  String get autoShowAiExplanationToggle => '自动显示 AI 讲解';

  @override
  String get autoShowAiExplanationSubtitle => '进入句子讲解时自动显示选中的 AI 辅助内容';

  @override
  String get autoShowAiAnalysisToggle => 'AI 解析';

  @override
  String get autoShowAiTranslationToggle => 'AI 翻译';

  @override
  String get autoShowAiSenseGroupsToggle => 'AI 意群分割';

  @override
  String get autoPlayRetellRecordingToggle => '自动播放复述录音';

  @override
  String get autoPlayRetellRecordingSubtitle => '复述结束后自动回听自己的录音，用于对照和纠音';

  @override
  String get autoPlayListenAndRepeatRecordingToggle => '自动播放跟读录音';

  @override
  String get autoPlayListenAndRepeatRecordingSubtitle =>
      '跟读结束后自动回听自己的录音，用于对照和纠音';

  @override
  String get autoSaveOnUnclearToggle => '听不懂时自动收藏';

  @override
  String get autoSaveOnUnclearSubtitle => '精听时点击「听不太懂」，自动把该句加入收藏';

  @override
  String get unclearAutoSaveDialogTitle => '自动收藏听不懂的句子';

  @override
  String get unclearAutoSaveDialogMessage => '点「听不太懂」时，会自动收藏本句，方便你之后集中复习。';

  @override
  String get unclearAutoSaveSwitchOn => '开启';

  @override
  String get unclearAutoSaveSwitchOff => '关闭';

  @override
  String get unclearAutoSaveDialogHint => '随时可在「我的 → 学习设置」中修改。';

  @override
  String get unclearAutoSaveDialogConfirm => '知道了';

  @override
  String get retellSkip => '跳过';

  @override
  String get retellSkippedSuffix => '已跳过';

  @override
  String get skipSilenceTitle => '自动跳过静音';

  @override
  String get skipSilenceDescription => '跳过句子之间较长的静音部分';

  @override
  String get playGapTitle => '播放句间间隔';

  @override
  String get playGapDescription => '播放句子之间的画面和声音，避免句子切换时画面跳动';

  @override
  String get playGapVideoTitle => '视频素材';

  @override
  String get playGapAudioTitle => '音频素材';

  @override
  String get skipSilenceTakenOverByPlayGap => '已由播放句间间隔接管视频与音频素材，不再跳过静音';

  @override
  String get wordHighlightTitle => '逐词高亮';

  @override
  String get wordHighlightDescription => '播放原音时高亮当前读到的单词';

  @override
  String get resumeFromSentenceStartTitle => '重播时从句首开始';

  @override
  String get resumeFromSentenceStartEnabledDescription => '重播当前句子时将从句首开始播放';

  @override
  String get resumeFromSentenceStartDisabledDescription => '重播当前句子时将从暂停位置继续播放。';

  @override
  String get silenceThreshold => '静音阈值';

  @override
  String silenceThresholdValue(int seconds) {
    return '$seconds 秒';
  }

  @override
  String silenceSkipped(int seconds) {
    return '已跳过 $seconds 秒静音部分';
  }

  @override
  String get speechPermDialogTitleRequest => '需要授权';

  @override
  String get speechPermDialogTitleDenied => '权限已被拒绝';

  @override
  String get speechPermDialogTitleRestricted => '设备已限制';

  @override
  String get speechPermItemMic => '麦克风';

  @override
  String get speechPermItemMicDesc => '录制你的朗读用于发音评估';

  @override
  String get speechPermStatusPending => '待授权';

  @override
  String get speechPermStatusDenied => '已拒绝';

  @override
  String get speechPermDeniedHint => '你曾拒绝过权限，需要在系统设置中手动开启';

  @override
  String get speechPermRestrictedHint => '当前设备被家长控制或 MDM 限制，无法使用录音';

  @override
  String get speechPermActionGrant => '授权';

  @override
  String get speechPermActionOpenSettings => '前往设置';

  @override
  String get speechPermUnsupportedToast => '当前平台不支持录音';

  @override
  String get authSignInTitle => '登录 Echo Loop';

  @override
  String get authBrowserSignInPending => '请在浏览器中完成登录';

  @override
  String get authContinueWithEmail => '使用邮箱验证码继续';

  @override
  String get authContinueWithApple => '使用 Apple 继续';

  @override
  String get authContinueWithGoogle => '使用 Google 继续';

  @override
  String get authGoogleUnavailable => '当前设备无法使用 Google 登录，请改用邮箱验证码登录。';

  @override
  String get authGoogleServicesOutdated => '当前设备的 Google 服务版本过低，暂不可用。';

  @override
  String get authEmailOtpDescription => '输入你的邮箱，我们会发送一次性验证码。';

  @override
  String get authEmailOtpAutoCreateHint => '首次使用会自动创建账号。';

  @override
  String get authEmailLabel => '邮箱';

  @override
  String get authOtpLabel => '6 位验证码';

  @override
  String get authOtpRequired => '请输入 6 位验证码';

  @override
  String get authOtpInvalid => '请输入有效的 6 位验证码';

  @override
  String get authOtpIncorrectOrExpired => '验证码不正确或已过期。';

  @override
  String get authOtpHelpText => '如果没有收到邮件，请检查垃圾邮件箱。';

  @override
  String get authSendOtpButton => '发送验证码';

  @override
  String get authSendingOtp => '发送中';

  @override
  String get authVerifyOtpButton => '继续';

  @override
  String get authVerifyingOtp => '验证中';

  @override
  String get authResendOtpButton => '重新发送验证码';

  @override
  String authResendOtpCountdown(int seconds) {
    return '$seconds 秒后可重发';
  }

  @override
  String get authOtpResent => '已重新发送验证码。';

  @override
  String get authPasswordLabel => '密码';

  @override
  String get authSignInButton => '登录';

  @override
  String get authSigningIn => '登录中';

  @override
  String get authCheckEmailTitle => '请查收邮件';

  @override
  String authCheckEmailMessage(String email) {
    return '我们已向 $email 发送 6 位验证码。';
  }

  @override
  String get authEmailRequired => '请输入邮箱';

  @override
  String get authEmailInvalid => '请输入有效邮箱';

  @override
  String get authPasswordRequired => '请输入密码';

  @override
  String get authPasswordTooShort => '密码至少 6 位';

  @override
  String get authUnavailable => '认证服务尚未配置，请稍后再试。';

  @override
  String get authUnknownError => '操作失败，请稍后重试。';

  @override
  String get authTermsAgreementPrefix => '我已阅读并同意';

  @override
  String get authTermsContinuationPrefix => '继续即表示你同意';

  @override
  String get authTermsJoiner => '和';

  @override
  String get authTermsOfService => '服务条款';

  @override
  String get authPrivacyPolicy => '隐私政策';

  @override
  String get authSignedInStatus => '已登录';

  @override
  String get authSignedOutStatus => '未登录';

  @override
  String get authSignedInWithApple => '已通过 Apple 登录';

  @override
  String get authSignedInWithGoogle => '已通过 Google 登录';

  @override
  String get authAppleAccount => 'Apple 账号';

  @override
  String get authEmailUnavailable => '邮箱暂不可用';

  @override
  String get authGoogleAccount => 'Google 账号';

  @override
  String get authSignOut => '退出登录';

  @override
  String get editSubtitles => '编辑字幕';

  @override
  String get mergeWithNextSentence => '合并下一句';

  @override
  String get deleteSentence => '删除句子';

  @override
  String get playSentence => '播放句子';

  @override
  String get stopPlayback => '停止播放';

  @override
  String get editWord => '编辑单词';

  @override
  String get splitSentenceHere => '从此处分句';

  @override
  String get wordEditAction => '编辑';

  @override
  String get wordSplitBeforeAction => '断句';

  @override
  String get redo => '重做';

  @override
  String get mergeWithPreviousSentence => '合并上一句';

  @override
  String get subtitleEditSentenceText => '编辑文字';

  @override
  String get subtitleInsertSentenceAbove => '在上方插入句子';

  @override
  String get subtitleInsertSentenceBelow => '在下方插入句子';

  @override
  String get subtitleInsertSentenceNoGap => '这里没有空隙，可先拖动边界留出位置';

  @override
  String get subtitleAddSentenceHere => '添加句子';

  @override
  String get subtitleNewSentenceHint => '输入新句子';

  @override
  String get subtitleTextEditHint => '回车保存 · Esc 取消';

  @override
  String get subtitleSplitAtCursor => '在光标处分句';

  @override
  String get insertWordBefore => '在前面插入词';

  @override
  String get insertWordAfter => '在后面插入词';

  @override
  String get deleteWord => '删除单词';

  @override
  String get subtitleNewWordHint => '新词';

  @override
  String get subtitleEditsSaved => '字幕修改已保存。';

  @override
  String get discardSubtitleEditsTitle => '放弃修改？';

  @override
  String get discardSubtitleEditsMessage => '当前字幕修改尚未保存。';

  @override
  String get discard => '放弃';

  @override
  String get importAudio => '导入音视频';

  @override
  String get importAudioFromFile => '从文件导入';

  @override
  String get importVideoFromGallery => '从相册导入';

  @override
  String get selectVideo => '选择视频';

  @override
  String get pickVideoFailed => '无法读取视频，请检查相册权限后重试';

  @override
  String get importAudioFromCloudDrive => '从网盘导入';

  @override
  String get cloudBadge => '网盘';

  @override
  String get cloudConnectHint => '连接后，选择一个文件夹作为合集。新增的音视频会自动出现在合集中，点按时才下载。';

  @override
  String get cloudCreate => '从网盘创建';

  @override
  String get cloudSubscribe => '订阅此文件夹';

  @override
  String get cloudRefreshHint => '双击标题刷新合集';

  @override
  String get cloudEmpty => '此文件夹暂无音视频';

  @override
  String get cloudError => '无法读取网盘文件夹，请稍后重试';

  @override
  String get cloudConnected => '已连接';

  @override
  String get cloudDisconnected => '未连接';

  @override
  String get cloudBoundAccount => '绑定账号';

  @override
  String get cloudLoginHint => '请使用下方账号登录百度网盘。登录其他账号不会更改此合集。';

  @override
  String get cloudDisconnectHint => '断开后，本设备上的所有百度网盘合集将暂停同步。已下载的文件会保留。';

  @override
  String get cloudDisconnectFailed => '断开失败，请重试';

  @override
  String get cloudWrongLogin => '登录的账号与合集不匹配，请用下方账号重试。';

  @override
  String get cloudReconnect => '请连接创建此合集时使用的百度网盘账号。';

  @override
  String get cloudNetwork => '网盘连接失败，请检查网络后重试';

  @override
  String get cloudMissingFolder => '找不到网盘文件夹，请确认文件夹是否已移动或删除';

  @override
  String get cloudRateLimited => '网盘请求过于频繁，请稍后重试';

  @override
  String get cloudAccountChanged => '当前网盘账号与合集不匹配，请切换回原账号';

  @override
  String get cloudAuthFailed => '百度网盘授权未完成，请重新连接';

  @override
  String get removeCloudCollectionHint => '学习记录和收藏的句子、词汇将一并删除，不可恢复。网盘原文件不受影响。';

  @override
  String get baiduNetdisk => '百度网盘';

  @override
  String get baiduNetdiskAllFiles => '全部文件';

  @override
  String get baiduNetdiskWaitingAuthorization => '等待百度授权...';

  @override
  String get baiduNetdiskLoadingFiles => '正在加载百度网盘文件...';

  @override
  String get baiduNetdiskImportFailed => '百度网盘导入失败。';

  @override
  String get baiduNetdiskConnectTitle => '连接百度网盘';

  @override
  String get baiduNetdiskConnectDescription =>
      '授权 Echo Loop 浏览你的百度网盘，并导入选中的素材文件。';

  @override
  String get baiduNetdiskConnectAction => '连接百度网盘';

  @override
  String get baiduNetdiskSelectAllAction => '全选';

  @override
  String get baiduNetdiskClearSelectionAction => '取消';

  @override
  String get baiduNetdiskAccountTooltip => '百度网盘账户';

  @override
  String get baiduNetdiskAccountTitle => '百度网盘账户';

  @override
  String get baiduNetdiskUsername => '百度用户名';

  @override
  String get baiduNetdiskNetdiskName => '网盘昵称';

  @override
  String get baiduNetdiskMembership => '会员状态';

  @override
  String get baiduNetdiskUnavailable => '未提供';

  @override
  String get baiduNetdiskDisconnect => '断开百度网盘连接';

  @override
  String get importAudioShort => '导入';

  @override
  String get cancelImport => '取消导入';

  @override
  String get cancelingImport => '正在取消导入…';

  @override
  String importAudioAndSubtitleCount(int audioCount, int subtitleCount) {
    String _temp0 = intl.Intl.pluralLogic(
      audioCount,
      locale: localeName,
      other: '$audioCount 个素材',
      zero: '',
    );
    String _temp1 = intl.Intl.pluralLogic(
      subtitleCount,
      locale: localeName,
      other: '，$subtitleCount 个字幕',
      zero: '',
    );
    return '导入（$_temp0$_temp1）';
  }

  @override
  String get audioUrlUnsupported => '链接不是支持的音频格式';

  @override
  String get audioDownloadFailed => '下载音频失败';

  @override
  String get audioDownloadInProgress => '正在下载';

  @override
  String get audioQueued => '排队中';

  @override
  String get audioNotDownloaded => '未下载';

  @override
  String get audioDownloading => '下载中';

  @override
  String get baiduImportedToLibrary => '已导入到资源库';

  @override
  String baiduImportedToCollections(String names) {
    return '已导入到：$names';
  }

  @override
  String get baiduImportDuplicate => '已存在';

  @override
  String get baiduSubtitleUnmatched => '没有匹配到同名音频';

  @override
  String get baiduDisconnectActiveTitle => '有文件正在导入';

  @override
  String baiduDisconnectActiveMessage(int count) {
    return '$count 个文件正在下载或排队，断开连接后这些导入会被取消。';
  }

  @override
  String get mediaQueued => '排队中...';

  @override
  String get mediaNotDownloadedTapToDownload => '素材未下载，点击此处下载';

  @override
  String get mediaFailedTapToRetry => '素材下载失败，点击此处重试';

  @override
  String get audioImportComplete => '导入完成';

  @override
  String get audioImportCanceled => '已取消音频导入';

  @override
  String get cancelDownload => '取消下载';

  @override
  String get subscribePodcast => '订阅 Podcast';

  @override
  String get podcastUrlLabel => 'Apple Podcasts 或 RSS 链接';

  @override
  String get podcastUrlHint =>
      'https://podcasts.apple.com/... 或 https://…/feed.xml';

  @override
  String get podcastSearchHint => '搜索播客或粘贴链接';

  @override
  String get podcastSearchEmpty => '没有找到相关播客';

  @override
  String get podcastSearchFailed => '搜索失败，请重试';

  @override
  String get podcastSubscribeThisLink => '订阅此链接';

  @override
  String get podcastSubscribing => '正在获取 Podcast Feed…';

  @override
  String podcastSubscribeFailed(String error) {
    return '订阅失败：$error';
  }

  @override
  String podcastRefreshFailed(String error) {
    return '刷新失败：$error';
  }

  @override
  String podcastAlreadySubscribed(String name) {
    return '已订阅该播客，合集名为「$name」';
  }

  @override
  String get podcastRefreshFeed => '刷新 Feed';

  @override
  String get podcastFeedInfo => 'Feed 信息';

  @override
  String get podcastDetails => '详情';

  @override
  String get podcastEpisodeMeta => '单集信息';

  @override
  String get podcastShowMore => '更多';

  @override
  String get podcastShowLess => '收起';

  @override
  String get podcastTitle => '标题';

  @override
  String get podcastAuthor => '作者';

  @override
  String get podcastFeedUrl => 'RSS 链接';

  @override
  String get podcastAppleLink => 'Apple 播客';

  @override
  String get podcastOriginalLink => '链接';

  @override
  String get podcastAudioType => '音频类型';

  @override
  String get podcastOpenLinkFailed => '无法打开链接';

  @override
  String podcastLastRefreshed(String time) {
    return '上次刷新：$time';
  }

  @override
  String get podcastEpisodeGuid => 'GUID';

  @override
  String get podcastEnclosureUrl => '音频链接';

  @override
  String get soundEffects => '音效';

  @override
  String get soundSettings => '声效';

  @override
  String get edgeTtsUnavailableTitle => 'Edge 在线语音暂时不可用';

  @override
  String get edgeTtsUnavailableNetworkMessage =>
      '网络不可用，Edge 在线语音需要联网。请检查网络后重试，或到设置中选择其他语音引擎。';

  @override
  String get edgeTtsUnavailableServiceMessage =>
      'Edge 在线语音服务暂时无法使用，可以到设置中选择其他语音引擎。';

  @override
  String get edgeTtsUnavailableDismiss => '知道了';

  @override
  String asrDownloadedModelsDesc(String size) {
    return '未在使用 · 占用 $size';
  }

  @override
  String get dictionarySettings => '词典设置';

  @override
  String get dictionaryDefault => '默认词典';

  @override
  String get dictionaryDefaultDescription => '选择查词时默认展示的词典';

  @override
  String get dictionarySources => '词典源';

  @override
  String get dictionarySourcesDescription => '关闭的词典不会出现在查词切换器中';

  @override
  String get dictionaryAutoSpeakOnLookup => '查词时自动播放发音';

  @override
  String get dictionaryAutoShowAiOnLookup => '自动展开 AI 查词';

  @override
  String get lookupSettingsTitle => '查词设置';

  @override
  String get lookupSettingsTooltip => '查词设置';

  @override
  String get lookupAutoSpeak => '自动发音';

  @override
  String get lookupSearchHint => '输入英文单词或短语';

  @override
  String get lookupRecentTitle => '最近查询';

  @override
  String get lookupClearHistory => '清空';

  @override
  String get lookupClearHistoryConfirm => '清空全部查询历史？';

  @override
  String get lookupHistoryEmpty => '查过的单词会显示在这里';

  @override
  String get lookupWordlistUnavailable => '词表暂不可用，仍可直接查询';

  @override
  String get dictionaryAdFilterTitle => '屏蔽网页词典广告';

  @override
  String get dictSourceLocal => '基础词典';

  @override
  String get dictSourceAi => 'AI 词典';

  @override
  String get dictSourceAlwaysOn => '始终启用';

  @override
  String dictSourceCannotDisable(String name) {
    return '$name为基础词源，无法关闭';
  }

  @override
  String get dictDefaultBadge => '默认';

  @override
  String dictSwitcherSemantics(String name) {
    return '切换词典源，当前 $name';
  }

  @override
  String get dictCambridgeOpenInBrowser => '在浏览器中打开';

  @override
  String get aiNoAnalysis => '暂无 AI 解析';

  @override
  String get aiSignInRequired => '登录后可使用 AI 词典';

  @override
  String get dictPhraseTooLong => '选中的内容过长，无法查询，请缩短后再试';

  @override
  String get dictAiSynonyms => '近义词';

  @override
  String get dictAiAntonyms => '反义词';

  @override
  String get dictAiExpressions => '常见搭配';

  @override
  String get dictAiWordFamily => '词族';

  @override
  String get dictAiForms => '词形变化';

  @override
  String get dictAiEtymology => '词源';

  @override
  String get dictAiTips => '学习提示';

  @override
  String get dictAiMultiKeyPoints => '学习要点';

  @override
  String get dictAiMultiMeanings => '含义与例句';

  @override
  String get dictAiMultiNaturalness => '纠错';

  @override
  String get dictAiMultiPronunciationTips => '发音提示';

  @override
  String get dictAiMultiSimilarExpressions => '相似表达';

  @override
  String get dictAiMultiBackground => '背景知识';

  @override
  String get chatOpenTooltip => '问 AI';

  @override
  String get chatSentenceTitle => 'AI 助教';

  @override
  String get chatInputPlaceholder => '有问题尽管问…';

  @override
  String get chatSend => '发送';

  @override
  String get chatStop => '停止';

  @override
  String get chatClear => '清空对话';

  @override
  String get chatNewChat => '新建会话';

  @override
  String get chatRegenerate => '重新生成';

  @override
  String get chatEdit => '编辑';

  @override
  String get chatEditTitle => '编辑消息';

  @override
  String get chatCopy => '复制';

  @override
  String get chatCopied => '已复制';

  @override
  String chatContextLabel(String summary) {
    return '正在讨论：$summary';
  }

  @override
  String get chatEmptyGreeting => '关于这句话，有什么想问的？';

  @override
  String get chatErrorNetwork => '网络不可用，点击重试。';

  @override
  String get chatErrorGenerate => '生成失败，点击重试。';

  @override
  String get chatSignInTitle => '需要登录';

  @override
  String get chatSignInMessage => '登录后即可使用 AI 助手。';

  @override
  String get chatScrollToBottom => '回到底部';

  @override
  String get chatThinking => '思考中…';

  @override
  String get chatFollowUp => '问 AI';

  @override
  String get chatFollowUpExplain => '详细解释';

  @override
  String get chatFollowUpTranslate => '翻译';

  @override
  String get chatFollowUpExample => '举个例子';

  @override
  String get chatFollowUpInstruction => '请仅根据下方引用的内容回答问题。';

  @override
  String get chatQuoteRemove => '移除引用';

  @override
  String get retellAiReviewTooltip => 'AI 评估';

  @override
  String get retellAiReviewTitle => 'AI 复述评估';

  @override
  String get retellAiReviewKeyPoints => '要点覆盖';

  @override
  String get retellAiReviewLabelOriginal => '原文';

  @override
  String get retellAiReviewLabelYouSaid => '你说';

  @override
  String get retellAiReviewLabelTip => '提示';

  @override
  String get retellAiReviewSuggestion => '建议';

  @override
  String get retellAiReviewStatusCovered => '一致';

  @override
  String get retellAiReviewStatusPartial => '片面';

  @override
  String get retellAiReviewStatusMissed => '遗漏';

  @override
  String get retellAiReviewStatusDistorted => '误解';

  @override
  String get retellAiReviewStatusAdded => '多说';

  @override
  String get retellAiReviewCorrections => '表达纠错';

  @override
  String get retellAiReviewCorrectionTypeGrammar => '语法';

  @override
  String get retellAiReviewCorrectionTypeWordChoice => '用词';

  @override
  String get retellAiReviewCorrectionTypeRedundancy => '冗余';

  @override
  String get retellAiReviewCorrectionTypePhrasing => '说法';

  @override
  String get retellAiReviewCorrectionTypeCohesion => '衔接';

  @override
  String get retellAiReviewEvaluating => '正在评估…';

  @override
  String get retellAiReviewGenerating => '正在生成…';

  @override
  String get retellAiReviewRetry => '重试';

  @override
  String get retellAiReviewError => 'AI 评估未能完成，请重试。';

  @override
  String get retellAiReviewAudioPreparationError => '无法准备评估所需的录音文件。';

  @override
  String get retellAiReviewAudioTooLarge => '转换后的录音超过 2 MB 限制。';

  @override
  String get retellAiReviewSignInRequiredTitle => '登录后使用 AI 复述评估';

  @override
  String get retellAiReviewSignInRequiredMessage =>
      'AI 复述评估使用云端 AI 服务，登录后即可获得复述反馈。';

  @override
  String get retellAiReviewPlayRecording => '播放录音';

  @override
  String get retellAiReviewStopRecording => '停止录音';

  @override
  String get videoHideTrack => '隐藏画面';

  @override
  String get mediaShowVisualTrack => '显示画面';

  @override
  String get mediaEnterFullscreen => '全屏';

  @override
  String get mediaExitFullscreen => '退出全屏';

  @override
  String get mediaHideVideoSubtitles => '隐藏视频内字幕';

  @override
  String get mediaShowVideoSubtitles => '显示视频内字幕';

  @override
  String get mediaShowSubtitleMask => '遮挡画面字幕';

  @override
  String get mediaHideSubtitleMask => '取消字幕遮挡';

  @override
  String get mediaSubtitleMaskLabel => '字幕遮挡块，拖动可移动，双指捏合或拖动边缘手柄可调整大小';

  @override
  String get videoLoopWhole => '整篇循环';

  @override
  String get videoLoopSentence => '单句循环';

  @override
  String get videoLoading => '正在加载视频…';

  @override
  String get videoLoadFailed => '视频加载失败';

  @override
  String get videoNoTranscript => '无字幕';

  @override
  String get videoRetry => '重试';

  @override
  String get pronunciationPlay => '播放发音';

  @override
  String get audioDetailTitle => '文件详情';

  @override
  String get audioDetailDescription => '简介';

  @override
  String get communityTagFilterTitle => '按标签筛选';

  @override
  String get audioDetailKeyVocabulary => '关键词汇';

  @override
  String get audioDetailNoDescription => '暂无简介';

  @override
  String learningPlanFromCollection(String collections) {
    return '来自：$collections';
  }

  @override
  String get profileNickname => '昵称';

  @override
  String get profileNicknameHint => '1–30 个字符';

  @override
  String get profileNicknameEmpty => '昵称不能为空';

  @override
  String get profileNicknameTooLong => '昵称最多 30 个字符';

  @override
  String get profileNicknameInvalid => '昵称不能包含换行或控制字符';

  @override
  String get profileSection => '个人资料';

  @override
  String get signInSection => '登录方式';

  @override
  String get profileAvatar => '头像';

  @override
  String get profileChangeAvatar => '更换头像';

  @override
  String get profileRemoveAvatar => '移除头像';

  @override
  String get profileCropTitle => '裁剪头像';

  @override
  String get profileSaveFailed => '保存失败，请稍后重试';

  @override
  String get profileImageUnsupported => '无法使用这张图片，请换一张 JPEG、PNG 或 WebP 格式的照片';

  @override
  String get profileLoadFailed => '资料加载失败，点击重试';

  @override
  String get autoShowDailyShareToggle => '自动显示今日一刻';

  @override
  String get autoShowDailyShareSubtitle => '完成每日目标后，返回学习页时自动展示卡片';

  @override
  String get shareCardTitle => '今日一刻';

  @override
  String get shareCardPreparing => '今日卡片正在准备中，请稍后再试';

  @override
  String get shareCardPreparationFailed => '今日卡片准备失败，正在重试，请稍后再试';

  @override
  String get shareCardNoCards => '暂时没有可用的分享卡片，请稍后再试';

  @override
  String get shareCardNoAlternative => '暂无其它卡片';

  @override
  String get shareCardSave => '保存';

  @override
  String get shareCardSaveDesktop => '保存图片';

  @override
  String get shareCardShare => '分享';

  @override
  String get shareCardChange => '换一个';

  @override
  String get shareCardSaved => '图片已保存';

  @override
  String get shareCardActionFailed => '操作失败，请稍后重试';

  @override
  String get shareCardPermissionDenied => '没有保存图片的权限，请在系统设置中允许访问相册';

  @override
  String get shareCardNotSignedIn => '请先登录后分享';

  @override
  String get favoritesExportMenu => '导出 PDF';

  @override
  String get favoritesExportDialogTitle => '导出收藏';

  @override
  String favoritesExportSentencesOption(int count) {
    return '收藏句子（$count）';
  }

  @override
  String favoritesExportWordsOption(int count) {
    return '收藏词汇（$count）';
  }

  @override
  String get favoritesExportConfirm => '导出';

  @override
  String get favoritesExportTitle => '收藏清单';

  @override
  String get favoritesExportSentencesSection => '句子';

  @override
  String get favoritesExportWordsSection => '词汇';

  @override
  String get favoritesExportUnknownSource => '未知来源';

  @override
  String get mediaTrimMenu => '剪辑';

  @override
  String get mediaTrimTitle => '剪辑';

  @override
  String mediaTrimSaveCount(int count) {
    return '保存 ($count)';
  }

  @override
  String get mediaTrimPlay => '播放（空格）';

  @override
  String get mediaTrimPause => '暂停（空格）';

  @override
  String get mediaTrimPreviewClip => '试听片段';

  @override
  String get mediaTrimStopPreview => '停止';

  @override
  String get mediaTrimZoomIn => '放大';

  @override
  String get mediaTrimZoomOut => '缩小';

  @override
  String get mediaTrimZoomFit => '显示全部';

  @override
  String get mediaTrimZoomToClip => '放大到当前片段';

  @override
  String get mediaTrimHideVideo => '隐藏画面';

  @override
  String get mediaTrimShowVideo => '显示画面';

  @override
  String get mediaTrimClips => '片段';

  @override
  String get mediaTrimAddClip => '新片段';

  @override
  String get mediaTrimAddClipTooltip => '在播放位置新建片段（N）';

  @override
  String get mediaTrimAutoSplit => '自动分段';

  @override
  String get mediaTrimEmptyTitle => '还没有片段';

  @override
  String get mediaTrimEmptyBodySentences =>
      '点句子试听并定位，再点「新片段」从这句开始；拖动波形上的两端调整范围。「自动分段」可以一次切好整段。';

  @override
  String get mediaTrimEmptyBodyFree => '点按波形定位，然后点「新片段」。「自动分段」可以按时长一次切好整段。';

  @override
  String get mediaTrimStart => '开始';

  @override
  String get mediaTrimEnd => '结束';

  @override
  String get mediaTrimEarlier => '提前';

  @override
  String get mediaTrimLater => '推后';

  @override
  String get mediaTrimEditTime => '输入时间';

  @override
  String get mediaTrimRename => '重命名';

  @override
  String get mediaTrimDelete => '删除';

  @override
  String get mediaTrimClipName => '片段名称';

  @override
  String mediaTrimSentenceCount(int count) {
    return '$count 句';
  }

  @override
  String get mediaTrimTranscript => '字幕';

  @override
  String get mediaTrimTranscriptHint => '点句子试听并定位到这句';

  @override
  String mediaTrimWaveformLoading(int percent) {
    return '正在生成波形 $percent%';
  }

  @override
  String get mediaTrimWaveformFailed => '波形生成失败';

  @override
  String get mediaTrimStartTime => '开始时间';

  @override
  String get mediaTrimEndTime => '结束时间';

  @override
  String get mediaTrimTimeHint => '分:秒.毫秒，例如 1:05.250';

  @override
  String get mediaTrimTimeInvalid => '时间格式无效';

  @override
  String get mediaTrimTimeSnapNote => '时间会吸附到最近的句间位置。';

  @override
  String get mediaTrimAutoSplitTitle => '自动分段';

  @override
  String get mediaTrimAutoSplitTarget => '每段时长约';

  @override
  String mediaTrimMinutes(int count) {
    return '$count 分钟';
  }

  @override
  String mediaTrimAutoSplitPreview(int count) {
    return '将生成 $count 个片段';
  }

  @override
  String get mediaTrimAutoSplitBySentence => '只在句子之间切分，不会切断句子。';

  @override
  String get mediaTrimAutoSplitEqual => '按相同时长等分。';

  @override
  String mediaTrimAutoSplitTooShort(int minutes) {
    return '材料不超过 $minutes 分钟，无需自动分段。可以直接点「新片段」手动切分。';
  }

  @override
  String mediaTrimAutoSplitReplace(int count) {
    return '会替换当前的 $count 个片段。';
  }

  @override
  String get mediaTrimApply => '应用';

  @override
  String mediaTrimSaveTitle(int count) {
    return '保存 $count 个片段';
  }

  @override
  String get mediaTrimSaveTo => '保存到';

  @override
  String get mediaTrimNewCollection => '新建合集';

  @override
  String get mediaTrimCollectionName => '合集名称';

  @override
  String mediaTrimDefaultCollectionName(String name) {
    return '$name · 片段';
  }

  @override
  String get mediaTrimNoGapForClip => '没有足够长的空白放新片段，可先缩短或删除已有片段';

  @override
  String get mediaTrimSaveLocalOnly =>
      '这条材料来自播客或共享合集。这类合集由来源统一维护，剪出的片段只能保存到你自己的本地合集。';

  @override
  String get mediaTrimSaveNote => '原材料不会改变。所有片段处理成功后才会一起保存。';

  @override
  String mediaTrimSaving(int current, int total) {
    return '正在生成第 $current/$total 段';
  }

  @override
  String get mediaTrimCancelling => '正在取消…';

  @override
  String mediaTrimSaved(int count) {
    return '已保存 $count 个片段';
  }

  @override
  String mediaTrimSavedWithReused(int created, int reused) {
    return '已保存 $created 个片段，$reused 个与已有材料相同，已直接加入合集';
  }

  @override
  String get mediaTrimDiscardTitle => '放弃这次剪辑？';

  @override
  String get mediaTrimDiscardBody => '未保存的片段会丢失。';

  @override
  String get mediaTrimKeepEditing => '继续编辑';

  @override
  String get mediaTrimDiscard => '放弃';

  @override
  String get mediaTrimLoadFailed => '无法打开剪辑';

  @override
  String get mediaTrimFailureSourceMissing => '找不到媒体文件，请先下载';

  @override
  String get mediaTrimFailureTranscriptNotReady => '字幕内容尚未就绪，请稍后再试';

  @override
  String get mediaTrimFailureTranscriptInvalid => '原字幕内容无效，请先在字幕编辑中检查';

  @override
  String get mediaTrimFailureTranscriptOutOfRange => '字幕时间超出媒体时长，请先检查原字幕';

  @override
  String get mediaTrimFailureDuration => '无法读取媒体时长';

  @override
  String get mediaTrimFailureClipTooShort => '片段太短';

  @override
  String get mediaTrimFailureClipOutOfRange => '时间超出媒体范围';

  @override
  String get mediaTrimFailureSplitsSentence => '不能在句子中间切分';

  @override
  String get mediaTrimFailureNoClips => '请先添加片段';

  @override
  String get mediaTrimFailureInvalidCollection => '目标合集不可用，请重新选择';

  @override
  String get mediaTrimFailureCollectionName => '请输入合集名称';

  @override
  String get mediaTrimFailureEncode => '媒体编码失败，可能是设备不支持该格式';

  @override
  String get mediaTrimFailureOutput => '生成的片段校验失败，请重试';

  @override
  String get mediaTrimFailurePlayback => '播放失败';

  @override
  String get mediaTrimFailureCancelled => '已取消保存';

  @override
  String get mediaTrimFailureUnexpected => '出现未知错误，请重试';

  @override
  String get audioMenuExport => '导出';

  @override
  String get audioMenuMoreActions => '更多';

  @override
  String get listenAndRepeatRecognitionQuotaExceeded => 'AI 积分不足，录音已保存';

  @override
  String get listenAndRepeatRecognitionAuthRequired => '登录后可使用云端识别，录音已保存';

  @override
  String get listenAndRepeatSignInRequiredTitle => '登录后使用云端识别';

  @override
  String get listenAndRepeatSignInRequiredMessage => '跟读和复述评分使用云端识别，登录后即可获得评分。';

  @override
  String get aiQuotaFeatureListenRepeat => '云端识别';

  @override
  String get userSyncTitle => '开启同步';

  @override
  String get userSyncDeferredSetupHint => '稍后可在设置中继续。';

  @override
  String get userSyncStartFromSettings => '启动同步';

  @override
  String get userSyncResetStateTitle => '重置同步状态';

  @override
  String get userSyncResetStateMessage =>
      '将清除本机的同步进度和待上传修改，保留本机资料，并重新开始同步初始化。尚未上传的修改将无法恢复。';

  @override
  String userSyncResetStatePending(int count) {
    return '其中 $count 条尚未上传的修改将被丢弃。';
  }

  @override
  String get userSyncResetStateConfirm => '重置';

  @override
  String get userSyncResetStateDone => '已重置同步状态，正在重新初始化';

  @override
  String get userSyncResetStateFailed => '重置同步状态失败，请查看日志';

  @override
  String get userSyncScope =>
      '共享合集、播客和网盘合集的订阅和学习数据可同步；本地合集不会同步。网盘文件需在每台设备上分别连接网盘后才能下载。';

  @override
  String get favoriteSentenceTextPending => '打开并下载素材和字幕后显示句子';

  @override
  String get userSyncCloud => '以云端为准';

  @override
  String get userSyncMerge => '合并两端';

  @override
  String get userSyncLocal => '以本机为准';

  @override
  String get userSyncStart => '开始同步';

  @override
  String get userSyncLater => '稍后';

  @override
  String get userSyncFailed => '同步失败，请重试；若提示版本不兼容，请更新应用';

  @override
  String get userSyncCollectionPending => '共享合集（资料待补全）';

  @override
  String get userSyncSettingsTitle => '多端同步';

  @override
  String get userSyncSettingsOn => '已开启';

  @override
  String get userSyncSettingsOff => '未开启';

  @override
  String get userSyncMasterSwitchTitle => '开启多端同步';

  @override
  String get userSyncMasterSwitchSubtitle => '在登录同一账号的设备间同步数据';

  @override
  String get userSyncMembersOnlySubtitle => '会员功能，开通后可在多台设备间同步';

  @override
  String get userSyncMembersOnlyTitle => '多端同步是会员功能';

  @override
  String get userSyncMembersOnlyMessage => '开通会员后，即可在多台设备间同步订阅、收藏、学习进度和学习时长。';

  @override
  String get userSyncViewMembership => '了解会员';

  @override
  String get userSyncSignInRequiredTitle => '登录后开启同步';

  @override
  String get userSyncSignInRequiredMessage => '多端同步需要登录账号。';

  @override
  String get userSyncMembershipPaused => '会员已到期，同步已暂停。续费后自动恢复。';

  @override
  String get userSyncContentSection => '同步内容';

  @override
  String get userSyncCategoryCollections => '订阅的合集';

  @override
  String get userSyncCategoryCollectionsSubtitle => '共享合集、播客和网盘合集';

  @override
  String get userSyncCategoryFavorites => '收藏';

  @override
  String get userSyncCategoryFavoritesSubtitle => '句子、单词、意群及其复习进度';

  @override
  String get userSyncCategoryLearningProgress => '学习进度';

  @override
  String get userSyncCategoryStudyTime => '学习时长';

  @override
  String get userSyncContentFooter => '本地合集中的音频和收藏句不参与同步。';

  @override
  String get userSyncStatusSection => '同步状态';

  @override
  String get userSyncNeverSynced => '尚未同步';

  @override
  String get userSyncNow => '立即同步';

  @override
  String get userSyncSyncingNow => '正在同步…';

  @override
  String get userSyncRetrying => '同步暂时失败，将自动重试';

  @override
  String get userSyncIdentityHalted => '同步已暂停：本机与云端的同步记录不一致。本机资料和未上传的修改已保留。';

  @override
  String get userSyncSignInExpired => '登录已失效，请重新登录';

  @override
  String get userSyncSignOutPendingMessage => '部分学习数据尚未同步至云端。建议同步完成后再退出登录。';

  @override
  String get userSyncSyncAndSignOut => '同步并退出';

  @override
  String get userSyncSignOutDirectly => '直接退出';

  @override
  String get userSyncSignOutSyncFailed => '同步未完成，请检查网络后重试';

  @override
  String get authWelcomeBackTitle => '欢迎回来';

  @override
  String get authWelcomeBackSubtitle => '登录账号，继续你的英语学习';

  @override
  String get authLastSignedInAccount => '上次登录的账号';

  @override
  String get authContinueSignIn => '继续登录';

  @override
  String get authUseAnotherAccount => '使用其他账号登录';

  @override
  String get authSwitchAccountTitle => '使用其他账号登录';

  @override
  String get authSwitchAccountMessage =>
      '继续后将清空本机所有学习数据。未同步至云端的数据将永久丢失，此操作无法撤销。清空后即可登录其他账号。';

  @override
  String get authSwitchAccountConfirm => '清空并继续';

  @override
  String get authEraseLocalDataFailed => '清空本机数据失败，请重试';

  @override
  String get authAccountMismatchTitle => '切换账号';

  @override
  String authAccountMismatchMessage(String account) {
    return '当前登录的账号与上次登录的账号（$account）不同。继续使用该账号将清空本机的所有学习数据，恢复到刚安装时的状态，且无法撤销。';
  }

  @override
  String get authAccountMismatchConfirm => '清空并继续';

  @override
  String get authAccountMismatchCancel => '取消登录';

  @override
  String get authResettingLocalData => '正在清空本机数据…';

  @override
  String get authResetLocalDataDone => '已切换账号，本机数据已清空';

  @override
  String get authResetLocalDataFailed => '清空本机数据失败，已退出新账号，请重试';

  @override
  String userSyncLastSynced(String time) {
    return '上次同步：$time';
  }

  @override
  String get englishLevelTitle => '英语水平';

  @override
  String englishLevelRange(String low, String high) {
    return '$low～$high';
  }

  @override
  String get englishLevelCurrent => '当前水平';

  @override
  String get englishLevelNotSet => '未设置';

  @override
  String get englishLevelNotSetTitle => '尚未设置英语水平';

  @override
  String get englishLevelNotSetHint => '测一测听力水平，找到适合你的学习材料。';

  @override
  String get englishLevelSourceAssessment => '来自听力测评';

  @override
  String get englishLevelSourceManual => '由你手动设置';

  @override
  String get englishLevelSourceSelfAssessment => '根据你的自评';

  @override
  String englishLevelLastAssessed(String date) {
    return '上次测评：$date';
  }

  @override
  String get englishLevelSetManually => '手动设置';

  @override
  String get englishLevelManualTitle => '选择你的英语水平';

  @override
  String get englishLevelManualHint => '选择最接近你听力情况的一项。';

  @override
  String englishLevelUpdated(String level) {
    return '英语水平已设为 $level';
  }

  @override
  String get englishLevelTakeTest => '去测评';

  @override
  String get englishLevelPreA1Description => '几乎听不懂英语';

  @override
  String get englishLevelA1Description => '只能听懂简单的单词和短句';

  @override
  String get englishLevelA2Description => '能听懂慢速、简单的日常对话';

  @override
  String get englishLevelB1Description => '能听懂熟悉话题的主要内容';

  @override
  String get englishLevelB2Description => '能听懂较复杂的对话和长篇表达';

  @override
  String get englishLevelC1PlusDescription => '能听懂复杂、陌生的话题，并理解细节和隐含意义';

  @override
  String get levelAssessmentTitle => '听力水平测评';

  @override
  String get levelAssessmentStart => '开始测评';

  @override
  String get levelAssessmentDurationShort => '约 3～5 分钟';

  @override
  String get levelAssessmentRestart => '再次测评';

  @override
  String get levelAssessmentSelfRatingTitle => '开始前，先自评一下';

  @override
  String get levelAssessmentSelfRatingHint => '你平时能听懂多少英语？选最接近的一项。';

  @override
  String get levelAssessmentSelfRatingNext => '下一步';

  @override
  String get levelAssessmentIntroTitle => '测评怎么做';

  @override
  String get levelAssessmentIntroListen => '盲听一小段英语';

  @override
  String get levelAssessmentIntroListenDetail => '每段 5～20 秒，最多听两遍';

  @override
  String get levelAssessmentIntroAnswer => '回答一道选择题';

  @override
  String get levelAssessmentIntroAnswerDetail => '听不懂就选“没听懂”，不要猜测';

  @override
  String get levelAssessmentIntroTime => '预计用时 3～5 分钟';

  @override
  String get levelAssessmentExampleLabel => '题目示例';

  @override
  String get levelAssessmentExampleQuestion => '说话人今天怎么去上班？';

  @override
  String get levelAssessmentExampleOptionWalk => '走路';

  @override
  String get levelAssessmentExampleOptionBus => '坐公交';

  @override
  String get levelAssessmentExampleOptionCar => '开车';

  @override
  String get levelAssessmentRatingUnsure => '我不确定自己的水平';

  @override
  String get levelAssessmentUsePreA1 => '就用这个水平';

  @override
  String get levelAssessmentTestAnyway => '还是想测一下';

  @override
  String get levelAssessmentPlay => '播放音频';

  @override
  String get levelAssessmentPlaying => '正在播放…';

  @override
  String levelAssessmentPlaysLeft(int count) {
    return '还可以听 $count 遍';
  }

  @override
  String get levelAssessmentPlaysUsed => '已听完，不能再播放';

  @override
  String get levelAssessmentPlaybackFailed => '播放失败，请点击重试，本次不计入次数。';

  @override
  String get levelAssessmentListenFirst => '听完一遍后显示题目';

  @override
  String get levelAssessmentUnsure => '没听懂';

  @override
  String get levelAssessmentNext => '下一题';

  @override
  String get levelAssessmentLoading => '正在加载题目';

  @override
  String get levelAssessmentLoadFailed => '题目加载失败，请检查网络后重试。';

  @override
  String get levelAssessmentViewResult => '查看结果';

  @override
  String get levelAssessmentKeepGoing => '继续测试';

  @override
  String get levelAssessmentOfferTitle => '已经可以看结果了';

  @override
  String get levelAssessmentOfferMessage => '再答几题会更准。';

  @override
  String get levelAssessmentExitTitle => '退出测评？';

  @override
  String get levelAssessmentExitMessage => '测评还没有完成，现在退出不会得出测评结果。';

  @override
  String get levelAssessmentExitWithResultMessage => '会保存根据目前作答得出的结果。';

  @override
  String get levelAssessmentExitResultSaved => '测评结果已保存';

  @override
  String get levelAssessmentExitLevelKept => '测评未完成，英语水平保持不变';

  @override
  String get levelAssessmentExitNotFinished => '测评未完成，尚未得出英语水平';

  @override
  String get levelAssessmentResultTitle => '你的听力水平';

  @override
  String get levelAssessmentMoreAccurate => '再测几题会更准。';

  @override
  String get levelAssessmentSavedNote => '已保存为你的英语水平，可随时在“我的”中修改。';

  @override
  String get levelAssessmentContinue => '再测几题';

  @override
  String get levelAssessmentReminderTitle => '测测你的英语听力水平';

  @override
  String get levelAssessmentReminderMessage => '听几段短音频，回答选择题，大约 3～5 分钟。';

  @override
  String get guidedLessonTitle => '精听一句话';

  @override
  String get guidedLessonPreparing => '正在挑一句值得精听的话…';

  @override
  String get guidedLessonOfferTitle => '精听刚才没听懂的句子';

  @override
  String get guidedLessonOfferMessage => '花 1 分钟，彻底听懂它';

  @override
  String get guidedLessonListenTitle => '盲听一遍';

  @override
  String get guidedLessonListenHint => '不看字幕，试着听懂这句话。';

  @override
  String get guidedLessonShowGroupsTitle => '把长句拆开听';

  @override
  String get guidedLessonShowGroupsHint => '点“意群”，把这句话分成几小段。';

  @override
  String get guidedLessonGroupTitle => '一段一段听清';

  @override
  String get guidedLessonGroupHint => '点这个意群，只播放这一小段。';

  @override
  String get guidedLessonPlayGroup => '播放这个意群';

  @override
  String get guidedLessonGroupNoteUnderstood => '听懂了，继续';

  @override
  String get guidedLessonAnalysisTitle => '查看解析';

  @override
  String get guidedLessonAnalysisHint => '了解重点词汇、听力难点和语法。';

  @override
  String get guidedLessonUnderstood => '我听懂了';

  @override
  String get guidedLessonPlaybackFailed => '音频播放失败';

  @override
  String get guidedLessonContinueWithoutAudio => '先不听，继续';

  @override
  String get guidedLessonCannotSkip => '只差几步，先把这句话听懂吧';

  @override
  String get guidedLessonDoneTitle => '这句话，你已经听懂了！';

  @override
  String get guidedLessonDoneMessage => '再难的长句，也可以这样一步步听懂。';

  @override
  String get guidedLessonMethodsTitle => '从听懂一句，到听说自如';

  @override
  String get guidedLessonMethodListenTitle => '逐句精听';

  @override
  String get guidedLessonMethodListenBody => '拆解长难句，听清每一段';

  @override
  String get guidedLessonMethodSpeakTitle => '跟读与复述';

  @override
  String get guidedLessonMethodSpeakBody => '把听懂的变成说得出的';

  @override
  String get guidedLessonMethodReviewTitle => '间隔复习';

  @override
  String get guidedLessonMethodReviewBody => '在快忘记时复习，记得更牢';

  @override
  String get guidedLessonStartJourney => '开启听说之旅';

  @override
  String get guidedLessonDoneEncouragement => '每天练透一点，让听说能力稳步提升。';
}
