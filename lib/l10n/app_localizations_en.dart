// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get pushSection => 'Push notifications on this device';

  @override
  String get pushToggle => 'Receive push notifications';

  @override
  String get pushDescription =>
      'Allow study reminders and special offers on this device.';

  @override
  String get pushPending => 'Change pending. Tap to retry.';

  @override
  String get startupLocalDataErrorTitle => 'Sorry, something went wrong';

  @override
  String get startupLocalDataErrorMessage =>
      'Your data couldn\'t load normally. Please retry. If the problem persists, contact us.';

  @override
  String get startupLocalDataContactUs => 'Contact us';

  @override
  String get startupLocalDataViewLogs => 'View logs';

  @override
  String get playbackFailedTitle => 'Playback failed';

  @override
  String get playbackFailedMessage => 'Please try again later.';

  @override
  String get premiumTitle => 'Echo Loop Premium';

  @override
  String get premiumTagline => 'Enjoy AI. Learn worry-free.';

  @override
  String get premiumFairUseNote =>
      'Fair use limits apply to prevent abuse and ensure a reliable experience for everyone. Normal learning is unaffected.';

  @override
  String get aiQuotaExceededGenericTitle => 'Not enough AI credits';

  @override
  String get aiQuotaFeatureTranslation => 'AI translation';

  @override
  String get aiQuotaFeatureAnalysis => 'AI sentence analysis';

  @override
  String get aiQuotaFeatureSenseGroup => 'AI sentence chunking';

  @override
  String get aiQuotaFeatureWordAnalysis => 'AI word analysis';

  @override
  String get aiQuotaFeatureTranscription => 'AI subtitle transcription';

  @override
  String get aiQuotaFeatureChat => 'AI assistant';

  @override
  String get aiQuotaFeatureRetellReview => 'AI retell review';

  @override
  String get aiQuotaExceededMessage =>
      'Upgrade to continue using this AI feature.';

  @override
  String get aiQuotaCurrentPlan => 'Current plan';

  @override
  String get aiQuotaPlusPlan => 'Plus plan';

  @override
  String get aiQuotaFreePlan => 'Free plan';

  @override
  String get aiQuotaPlanUnknown => 'Plan unconfirmed';

  @override
  String get aiQuotaNextReset => 'Next reset';

  @override
  String get aiQuotaFreePlanLimitMessage =>
      'Upgrade to Plus for more AI credits.';

  @override
  String get aiQuotaWaitForResetMessage =>
      'You can use AI again after your credits reset.';

  @override
  String get aiQuotaPaceTitle => 'Use AI explanations on demand';

  @override
  String get aiQuotaPaceBody =>
      'AI assistance has been used frequently lately. Turn off automatic display for items you use less often to reduce AI requests. You can still open them manually.';

  @override
  String get aiQuotaPaceHint =>
      'Automatic display is off in Learning Settings. You can still open AI explanations manually.';

  @override
  String get aiQuotaPauseTitle => 'AI assistance is taking a short break';

  @override
  String get aiQuotaPauseBody =>
      'AI assistance has been paused due to frequent use. It will resume automatically.';

  @override
  String get aiQuotaResumeAt => 'Resumes at';

  @override
  String get aiQuotaPauseMessage =>
      'AI assistance is temporarily paused and will resume automatically.';

  @override
  String get aiQuotaPausedRecording =>
      'Cloud recognition is paused. Your recording has been saved.';

  @override
  String get aiQuotaPaidMessage => 'Please try again later.';

  @override
  String aiQuotaPaidResetMessage(String resetDate) {
    return 'AI assistance is paused until $resetDate.';
  }

  @override
  String get aiQuotaUnsupportedGenericTitle =>
      'The free plan doesn\'t support this AI feature';

  @override
  String aiQuotaUnsupportedTitle(String feature) {
    return 'The free plan doesn\'t support $feature';
  }

  @override
  String get aiQuotaUnsupportedMessage =>
      'Upgrade to unlock this feature and more AI features.';

  @override
  String get aiQuotaFeatureDisabledTitle =>
      'This AI feature is currently disabled';

  @override
  String get aiQuotaFeatureDisabledMessage =>
      'This feature is temporarily unavailable.';

  @override
  String get aiQuotaExceededCta => 'Upgrade to Premium';

  @override
  String get aiQuotaExceededDismiss => 'Got it';

  @override
  String get aiQuotaExceededSubscribe => 'Upgrade Now';

  @override
  String get premiumEntryTitle => 'Subscription';

  @override
  String get premiumUnavailableOnPlatform =>
      'Subscriptions are not yet available on this platform';

  @override
  String get premiumEntryBadgeActive => 'Premium';

  @override
  String get premiumEntryBadgeUpgrade => 'Upgrade';

  @override
  String get premiumActive => 'You\'re already on the Premium plan.';

  @override
  String get premiumBenefitTranslation => 'AI Translation';

  @override
  String get premiumBenefitAnalysis => 'AI Sentence Analysis';

  @override
  String get premiumBenefitWordAnalysis => 'AI Vocabulary Explanation';

  @override
  String get premiumBenefitTranscription => 'AI Subtitle Generation';

  @override
  String get premiumBenefitAiAssistant => 'AI Chat Assistant';

  @override
  String get premiumBenefitPrioritySupport => 'Priority Support';

  @override
  String get premiumBenefitMultiDeviceSync => 'Multi-device sync';

  @override
  String get premiumBenefitSenseGroups => 'AI Sentence Chunking';

  @override
  String get premiumBenefitRetellReview => 'AI Retelling Assessment';

  @override
  String get premiumBenefitRealtimeSpeechRecognition =>
      'Real-Time Speech Recognition';

  @override
  String get premiumBenefitPronunciationEvaluation => 'AI Shadowing Assessment';

  @override
  String get premiumSubscribe => 'Subscribe';

  @override
  String get premiumBuyOneYear => 'Buy one year';

  @override
  String premiumStartTrial(int days) {
    return 'Start $days-day free trial';
  }

  @override
  String get premiumRestore => 'Restore Purchases';

  @override
  String get premiumManage => 'Manage Subscription';

  @override
  String get cancellationSurveyTitle => 'Why did you turn off auto-renewal?';

  @override
  String cancellationSurveyBody(String date) {
    return 'Your membership stays active until $date.';
  }

  @override
  String get cancellationSurveyAvoidAutoRenew =>
      'I just don\'t want auto-renewal';

  @override
  String get cancellationSurveyTooExpensive => 'It\'s too expensive';

  @override
  String get cancellationSurveyLowUsage => 'I haven\'t been using it much';

  @override
  String get cancellationSurveyMissingFeature =>
      'It\'s missing features or content I need';

  @override
  String get cancellationSurveyBadExperience =>
      'I ran into problems or it\'s hard to use';

  @override
  String get cancellationSurveyOther => 'Other';

  @override
  String get cancellationSurveyCommentHint => 'Anything to add? (optional)';

  @override
  String get cancellationSurveySkip => 'Skip';

  @override
  String get cancellationSurveySubmit => 'Submit';

  @override
  String get premiumCurrentPlan => 'Current plan';

  @override
  String get premiumPlanMonthly => 'Monthly membership';

  @override
  String get premiumPlanYearly => 'Annual membership';

  @override
  String get premiumPlanYearlyOneTime => 'One-year membership';

  @override
  String get premiumPlanLifetime => 'Lifetime membership';

  @override
  String get premiumPlanGeneric => 'Membership';

  @override
  String get premiumStatusActive => 'Active';

  @override
  String get premiumStatusExpiring => 'Expiring';

  @override
  String get premiumStatusFixedTerm => 'One-time purchase';

  @override
  String get premiumStatusLifetime => 'Lifetime';

  @override
  String premiumRenewsOn(String date) {
    return 'Renews on $date';
  }

  @override
  String premiumExpiresOn(String date) {
    return 'Expires on $date';
  }

  @override
  String premiumValidUntil(String date) {
    return 'Valid until $date';
  }

  @override
  String get premiumLifetimeAccessNote => 'Lifetime access, no renewal needed';

  @override
  String get premiumNoPlans =>
      'No plans available right now. Please try again later.';

  @override
  String get premiumLoginRequired => 'Please sign in before subscribing.';

  @override
  String get premiumPurchaseLoginRequired =>
      'Please sign in before purchasing.';

  @override
  String get premiumRestoreLoginRequired =>
      'Please sign in before restoring purchases.';

  @override
  String get premiumPurchaseFailed => 'Purchase failed. Please try again.';

  @override
  String get premiumRestoreAccountMismatch =>
      'This subscription is linked to another Echo Loop account. Sign in to the original account and try again.';

  @override
  String get premiumRestoreNone => 'No purchases found to restore.';

  @override
  String get premiumRestored => 'Purchases restored.';

  @override
  String get premiumWebCheckoutCta => 'Continue to secure checkout';

  @override
  String get premiumUseWebCheckoutFallback =>
      'Store payment not working? Use web checkout';

  @override
  String get premiumUseStoreCheckout => 'Continue with store payment';

  @override
  String get premiumWebVerifying => 'Waiting for payment to be confirmed…';

  @override
  String get premiumWebConfirmTimeout =>
      'Payment not confirmed yet. If you\'ve paid, your membership will activate shortly. Please don\'t pay again.';

  @override
  String get premiumWebOpenFailed =>
      'Couldn\'t open the checkout page. Please try again.';

  @override
  String get premiumRefresh => 'Refresh';

  @override
  String get premiumRefreshStatus => 'Refresh premium status';

  @override
  String get premiumPurchasePendingSync =>
      'Purchase successful. Your membership is syncing and will activate shortly.';

  @override
  String get premiumCheckingEntitlement => 'Checking your membership status…';

  @override
  String get premiumEntitlementCheckFailed =>
      'We couldn\'t confirm your membership status. Retry before purchasing.';

  @override
  String get premiumEntitlementUpdated =>
      'Your membership status has been updated.';

  @override
  String get premiumAlreadyEntitledSyncFailed =>
      'An active subscription was found, but syncing failed. Tap Restore Purchases in the top-right corner.';

  @override
  String get premiumPeriodMonthly => 'Monthly';

  @override
  String get premiumPeriodYearly => 'Yearly';

  @override
  String get premiumPeriodYearlyOneTime => '1 year · One-time';

  @override
  String get premiumPeriodLifetime => 'Lifetime';

  @override
  String get premiumPriceSuffixMonth => '/mo';

  @override
  String get premiumPriceSuffixYear => '/yr';

  @override
  String get premiumPriceSuffixFirstYear => '/first yr';

  @override
  String get premiumPriceSuffixFirstMonth => '/first mo';

  @override
  String get premiumPriceSuffixLifetime => 'One-time';

  @override
  String get premiumOneTimeYearAccess =>
      'One payment, 1 year of access, no auto-renewal';

  @override
  String premiumSavePercent(int percent) {
    return 'Save $percent%';
  }

  @override
  String premiumPerMonthEquivalent(String price) {
    return '≈ $price/mo';
  }

  @override
  String premiumIntroFirstYear(String price) {
    return 'First year $price';
  }

  @override
  String premiumIntroFirstMonth(String price) {
    return 'First month $price';
  }

  @override
  String premiumRenewalPricePerYear(String price) {
    return '$price/yr';
  }

  @override
  String premiumRenewalPricePerMonth(String price) {
    return '$price/mo';
  }

  @override
  String premiumRenewalPricePerPeriod(String price) {
    return '$price';
  }

  @override
  String premiumTryFreeThen(int days, String renewal) {
    return 'Try free for $days days, then $renewal';
  }

  @override
  String premiumOfferThen(String intro, String renewal) {
    return '$intro, then $renewal';
  }

  @override
  String premiumSpecialOfferPercent(int percent, String period) {
    return 'Early-bird offer: $percent% off your first $period';
  }

  @override
  String premiumSpecialOfferIntro(String intro, String renewal) {
    return 'Early-bird offer: $intro, then $renewal';
  }

  @override
  String get premiumOfferPeriodYear => 'year';

  @override
  String get premiumOfferPeriodMonth => 'month';

  @override
  String get premiumTermsShort => 'Terms';

  @override
  String get premiumPrivacyShort => 'Privacy';

  @override
  String get practiceControlModeAuto => 'Auto';

  @override
  String get practiceControlModeManual => 'Manual';

  @override
  String get player => 'Player';

  @override
  String get account => 'Account';

  @override
  String get chinaRoutingIndicatorTooltip =>
      'Using China region service routing';

  @override
  String get settings => 'Settings';

  @override
  String get addAudio => 'Add Audio';

  @override
  String get added => 'Added';

  @override
  String get transcript => 'subtitles';

  @override
  String get playing => 'Last';

  @override
  String get delete => 'Delete';

  @override
  String get deleteAudio => 'Delete Audio';

  @override
  String get cancel => 'Cancel';

  @override
  String get add => 'Add';

  @override
  String get selectAudioFile => 'Select Audio File';

  @override
  String get subtitlePairedBadge => 'Subtitle matched, imported together';

  @override
  String get selectTranscript => 'Select Subtitles (Optional)';

  @override
  String get noTranscript => 'No subtitles available';

  @override
  String get playbackMode => 'Playback Mode';

  @override
  String get singleSentence => 'Single Sentence';

  @override
  String get playbackSettings => 'Playback Settings';

  @override
  String get waveformZoom => 'Zoom';

  @override
  String get waveformZoomIn => 'Zoom in';

  @override
  String get waveformZoomOut => 'Zoom out';

  @override
  String get subtitleEditorVideoLoadFailed =>
      'Couldn\'t load the video. You can still edit subtitles.';

  @override
  String waveformLoading(int progress) {
    return 'Loading waveform $progress%';
  }

  @override
  String get waveformLoadFailed =>
      'Waveform unavailable. You can still edit subtitles below.';

  @override
  String get waveformAudioMissing =>
      'No audio found. You can still edit subtitles below.';

  @override
  String get waveformRetry => 'Retry';

  @override
  String get playbackSpeed => 'Playback Speed';

  @override
  String get loopCount => 'Loop Count';

  @override
  String get pauseInterval => 'Pause Interval';

  @override
  String get play => 'Play';

  @override
  String get pause => 'Pause';

  @override
  String get stop => 'Stop';

  @override
  String get previousSentence => 'Previous Sentence';

  @override
  String get nextSentence => 'Next Sentence';

  @override
  String get removeBookmark => 'Remove bookmark';

  @override
  String get addBookmark => 'Add bookmark';

  @override
  String get appearance => 'Appearance & Sound';

  @override
  String get subtitleTextSettings => 'Subtitle Text';

  @override
  String get subtitleTextPreview => 'Preview';

  @override
  String get subtitleFontSize => 'Text size';

  @override
  String get subtitleFontSizeDecrease => 'Smaller text';

  @override
  String get subtitleFontSizeIncrease => 'Larger text';

  @override
  String get subtitleFontWeight => 'Weight';

  @override
  String get subtitleFontWeightDecrease => 'Lighter';

  @override
  String get subtitleFontWeightIncrease => 'Bolder';

  @override
  String get themeMode => 'Theme';

  @override
  String get themeModeSystem => 'Follow System';

  @override
  String get themeModeLight => 'Light Mode';

  @override
  String get themeModeDark => 'Dark Mode';

  @override
  String get language => 'App Language';

  @override
  String get languageDescription => 'Language used for the app interface';

  @override
  String get languageSystem => 'Follow System';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageChinese => '简体中文';

  @override
  String get nativeLanguage => 'Native Language';

  @override
  String get nativeLanguageDescription => 'translations & analysis language';

  @override
  String get about => 'About';

  @override
  String get version => 'Version';

  @override
  String get save => 'Save';

  @override
  String get loopSettings => 'Loop Settings';

  @override
  String get wholeTextLoop => 'loop entire media';

  @override
  String get singleSentenceLoop => 'Single-sentence loop';

  @override
  String get displaySettings => 'Display Settings';

  @override
  String get showTranscript => 'Show subtitles';

  @override
  String get hideTranscript => 'Hide subtitles';

  @override
  String get shortcutKey => 'Shortcut';

  @override
  String get seconds => 'seconds';

  @override
  String get singleSentenceMode => 'Sentence Mode';

  @override
  String get singleSentenceModeDesc => 'Show only current sentence';

  @override
  String get repeatCount => 'Repeat Count';

  @override
  String get infiniteRepeat => 'Infinite ∞';

  @override
  String get intervalTime => 'Interval Duration';

  @override
  String get times => 'times';

  @override
  String loopCountValue(int count) {
    return '${count}x';
  }

  @override
  String loopIntervalValue(int seconds) {
    return '${seconds}s';
  }

  @override
  String get sleepTimer => 'Sleep timer';

  @override
  String sleepTimerMinutes(int count) {
    return '$count min';
  }

  @override
  String get miniPlayerOpen => 'Mini Player';

  @override
  String get miniPlayerOpenFailed =>
      'Couldn’t switch to the mini player. Try again.';

  @override
  String get miniPlayerRestore => 'Restore Window';

  @override
  String get miniPlayerSettings => 'Mini player settings';

  @override
  String get miniPlayerShowControls => 'Show playback controls';

  @override
  String get miniPlayerCloseSettings => 'Close mini player settings';

  @override
  String get miniPlayerShowSubtitle => 'Subtitles';

  @override
  String get miniPlayerShowVideo => 'Video';

  @override
  String get miniPlayerOpacity => 'Opacity';

  @override
  String get miniPlayerSubtitleSize => 'Text size';

  @override
  String get miniPlayerAutoSize => 'Auto';

  @override
  String get miniPlayerLoopSettings => 'Loop settings';

  @override
  String get miniPlayerRewind => 'Back 10 seconds';

  @override
  String get miniPlayerFastForward => 'Forward 10 seconds';

  @override
  String get miniPlayerSubtitleColor => 'Color';

  @override
  String get miniPlayerStyle => 'Style';

  @override
  String get miniPlayerStyleLight => 'Light';

  @override
  String get miniPlayerStyleDark => 'Dark';

  @override
  String get miniPlayerStyleAuto => 'Auto';

  @override
  String get miniPlayerColorDefault => 'Default';

  @override
  String get miniPlayerColorYellow => 'Yellow';

  @override
  String get miniPlayerColorGreen => 'Green';

  @override
  String get miniPlayerColorBlue => 'Blue';

  @override
  String get miniPlayerColorOrange => 'Orange';

  @override
  String get miniPlayerColorPink => 'Pink';

  @override
  String get sleepTimerRemaining => 'Time remaining';

  @override
  String get sleepTimerOff => 'Turn off timer';

  @override
  String sleepTimerA11yActive(String time) {
    return 'Sleep timer, $time remaining, tap to adjust';
  }

  @override
  String get fullText => 'full playback';

  @override
  String get bookmarked => 'saved';

  @override
  String get savedOnly => 'Saved Only';

  @override
  String get noBookmarkedSentences => 'No saved sentences';

  @override
  String get tapBookmarkIcon => 'Tap bookmark icon to save';

  @override
  String get noBookmarksHint =>
      'No bookmarked sentences yet. Tap the bookmark icon beside a sentence to add one.';

  @override
  String get bookmarksEmptyReturned =>
      'No bookmarked sentences remain. Switched to Full Text.';

  @override
  String get listMode => 'Full Text Mode';

  @override
  String get copy => 'Copy';

  @override
  String get copied => 'Copied to clipboard';

  @override
  String get sentenceMenuSave => 'Save sentence';

  @override
  String get sentenceMenuUnsave => 'Unsave sentence';

  @override
  String get sentenceMenuExplain => 'AI explanation';

  @override
  String get sentenceMenuSaved => 'Sentence saved';

  @override
  String get sentenceMenuUnsaved => 'Sentence unsaved';

  @override
  String get sentenceMenuActionFailed =>
      'Couldn\'t complete this action. Please try again.';

  @override
  String get sentenceAudioUnavailable =>
      'The audio file is unavailable, so it can\'t be played.';

  @override
  String get sentenceDetailLoadFailed =>
      'Couldn\'t load the transcript. Please try again.';

  @override
  String get sentenceDetailRetry => 'Retry';

  @override
  String get enableAutoScroll => 'Enable auto-scroll';

  @override
  String get audioFileNotFound =>
      'Audio file not found. The file may have been deleted.';

  @override
  String get pickAudioFileFailed => 'Failed to select audio file';

  @override
  String get addAudioFailed => 'Failed to add audio';

  @override
  String audioUnsupportedFormat(String ext) {
    return 'Unsupported audio format: $ext. Only MP3, WAV, M4A, AAC, FLAC, OPUS, OGG are supported.';
  }

  @override
  String get audioErrorUnsupportedTitle => 'Unsupported audio format';

  @override
  String get audioErrorNoAudioTitle => 'No audio file selected';

  @override
  String get audioNoAudioSelected =>
      'Subtitles are imported together with their audio. Select the audio file too — MP3, WAV, M4A, AAC, FLAC, OPUS, OGG.';

  @override
  String get audioErrorGenericTitle => 'Failed to add audio';

  @override
  String get pickTranscriptFileFailed => 'Failed to select subtitle file';

  @override
  String subtitleUnsupportedFormat(String ext) {
    return 'Unsupported subtitle format: .$ext. Only SRT and VTT files are supported.';
  }

  @override
  String get subtitleFormatInvalid =>
      'Invalid subtitle format. Only standard SRT and VTT files are supported.';

  @override
  String get subtitleFileEmpty =>
      'Subtitle file is empty or corrupted — no subtitle entries found.';

  @override
  String get subtitleErrorUnsupportedTitle => 'Unsupported subtitle format';

  @override
  String get subtitleErrorInvalidTitle => 'Invalid subtitle format';

  @override
  String get subtitleErrorEmptyTitle => 'No subtitle entries found';

  @override
  String get subtitleErrorGenericTitle => 'Upload failed';

  @override
  String get fileExists => 'File Already Exists';

  @override
  String get back => 'Back';

  @override
  String get ok => 'OK';

  @override
  String addedOn(String date) {
    return 'Added: $date';
  }

  @override
  String updatedOn(String date) {
    return 'Updated $date';
  }

  @override
  String get collections => 'Collections';

  @override
  String get collection => 'Collection';

  @override
  String get createCollection => 'Create Collection';

  @override
  String get newCollectionOptionTitle => 'New Local Collection';

  @override
  String get collectionName => 'Collection Name';

  @override
  String get enterCollectionName => 'Enter collection name';

  @override
  String get noCollectionsYet => 'No collections yet';

  @override
  String get tapToCreateCollection => 'Tap + to create your first collection';

  @override
  String get renameCollection => 'Rename';

  @override
  String get editCollection => 'Edit';

  @override
  String get editCollectionTitle => 'Edit Collection';

  @override
  String get collectionCoverAdd => 'Add cover';

  @override
  String get collectionCoverChange => 'Change image';

  @override
  String get collectionCoverRemove => 'Remove cover';

  @override
  String get collectionCoverCropTitle => 'Crop Cover';

  @override
  String get collectionSaveFailed => 'Couldn\'t save. Please try again.';

  @override
  String get pinCollection => 'Pin to Top';

  @override
  String get unpinCollection => 'Unpin';

  @override
  String get pinAudio => 'Pin to Top';

  @override
  String get unpinAudio => 'Unpin';

  @override
  String get sortByNameAsc => 'Name (A-Z)';

  @override
  String get sortByNameDesc => 'Name (Z-A)';

  @override
  String get sortByDateAsc => 'oldest First';

  @override
  String get sortByDateDesc => 'Newest First';

  @override
  String get sortDefault => 'Default';

  @override
  String get sortByOriginalDateAsc => 'Oldest Released';

  @override
  String get sortByOriginalDateDesc => 'Latest Released';

  @override
  String get sortManual => 'Manual Order';

  @override
  String get dragToReorder => 'Drag to reorder';

  @override
  String get manualOrderSaveFailed =>
      'Couldn\'t save the new order. Please try again.';

  @override
  String publishedOn(String date) {
    return 'Released $date';
  }

  @override
  String get discoverEntryTitleA => 'Discover Resources';

  @override
  String get discoverEntrySubtitleA =>
      'Podcasts, TOEFL, IELTS, CET-4/6, Interpreting...';

  @override
  String get communityCollectionEmpty => 'This collection has no audio yet';

  @override
  String get collectionContentLoading => 'Loading content…';

  @override
  String get collectionContentLoadFailed =>
      'Failed to load content. Pull down to retry.';

  @override
  String get collectionContentLoadFailedBadge => 'Load failed';

  @override
  String get podcastRefreshFailedBadge => 'Refresh failed';

  @override
  String communityCollectionAuthor(String nickname) {
    return 'By $nickname';
  }

  @override
  String get communityCollectionUnknownAuthor => 'Unknown author';

  @override
  String communityCollectionUploader(String nickname) {
    return 'Uploaded by $nickname';
  }

  @override
  String get communityCollectionUnknownUploader => 'Unknown uploader';

  @override
  String get communityCollectionShowMore => 'More';

  @override
  String get communityCollectionShowLess => 'Less';

  @override
  String get sortCollections => 'Sort';

  @override
  String get listView => 'List View';

  @override
  String audioCount(int count) {
    return '$count items';
  }

  @override
  String get collectionNameEmpty => 'Collection name cannot be empty';

  @override
  String get collectionNameExists =>
      'A collection with this name already exists';

  @override
  String get addAudioToCollection => 'Add Audio or Video';

  @override
  String get removeFromCollection => 'Delete';

  @override
  String deleteConfirmTitle(String name) {
    return 'Delete \"$name\"?';
  }

  @override
  String selectedCount(int count) {
    return '$count selected';
  }

  @override
  String get selectAll => 'Select All';

  @override
  String get deselectAll => 'Deselect All';

  @override
  String removeFromCollectionBatchConfirm(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Delete $count items?',
      one: 'Delete 1 item?',
    );
    return '$_temp0';
  }

  @override
  String get emptyCollection => 'This collection has no content yet';

  @override
  String get collectionSearchHint => 'Search this collection';

  @override
  String get collectionSearchEmpty => 'No matching content';

  @override
  String get collectionSearchTooltip => 'Search';

  @override
  String get collectionSearchClearTooltip => 'Clear';

  @override
  String get librarySearchTooltip => 'Search';

  @override
  String get librarySearchHint => 'Search collections and audio';

  @override
  String get librarySearchEmpty => 'No matching collections or audio';

  @override
  String get renameAudio => 'Rename';

  @override
  String get audioName => 'Audio Name';

  @override
  String get study => 'Study';

  @override
  String get favorites => 'Saved';

  @override
  String get profile => 'Profile';

  @override
  String get studyComingSoon => 'Study features coming soon';

  @override
  String get firstStudy => 'First Round';

  @override
  String get review => 'Review';

  @override
  String stepProgress(int completed, int total) {
    return '$completed/$total';
  }

  @override
  String get stepBlindListening => 'Listen without subtitles';

  @override
  String get stepBlindListeningDesc =>
      'Listen to the entire audio/video without subtitles.Get the gist.';

  @override
  String get stepIntensiveListening => 'Listen sentence by sentence';

  @override
  String get stepIntensiveListeningDesc =>
      'Listen sentence by sentence with automatic pauses.For challenging sentences, tap “Unclear” to save them and view AI analysis.';

  @override
  String get stepShadowing => 'Listen & Repeat';

  @override
  String get stepShadowingDesc =>
      'Repeat your saved sentences.By default, each sentence is played three times.';

  @override
  String get stepRetelling => 'Listen & Retell';

  @override
  String get stepRetellingDesc =>
      'Listen and Retell segment by segment. Follow the original transcript or retell it in your own words';

  @override
  String get stepFullTextRetelling => 'Full Text Retelling';

  @override
  String get warmUpCardTitle => 'Warm-up Listening';

  @override
  String get warmUpCardSubtitle =>
      'Listen once to get the main idea. You don\'t need to catch every word.';

  @override
  String get warmUpCardBadge => 'Recommended First';

  @override
  String get reviewRound0 => 'Review 1';

  @override
  String get reviewRound1 => 'Review 2';

  @override
  String get reviewRound2 => 'Review 3';

  @override
  String get reviewRound4 => 'Review 4';

  @override
  String get reviewRound7 => 'Review 5';

  @override
  String get reviewRound14 => 'Review 6';

  @override
  String get reviewRound28 => 'Review 7';

  @override
  String reviewUnlockIn(int days) {
    return 'Unlocks in $days days';
  }

  @override
  String reviewUnlockInHours(int hours) {
    return 'Unlocks in $hours hours';
  }

  @override
  String get unlockReviewNow => 'Unlock now';

  @override
  String get startLearning => 'Start practicing';

  @override
  String get continueLearning => 'Continue practicing';

  @override
  String get learningInProgress => 'In Progress';

  @override
  String get learningCompleted => 'Completed';

  @override
  String get learningNotStarted => 'Not started';

  @override
  String get reviewReady => 'Ready to review';

  @override
  String get blindListenBriefingTitle => 'Listen without subtitles';

  @override
  String get blindListenBriefingSubtitle =>
      'First Round - Listen without subtitles';

  @override
  String blindListenBriefingReviewSubtitle(int round) {
    return 'Review $round - Listen without subtitles';
  }

  @override
  String get blindListenBriefingTip =>
      'Challenge yourself: listen without subtitles and get the gist';

  @override
  String get startPractice => 'Start Practicing';

  @override
  String get blindListenAppBarTitle => 'Listen without subtitles';

  @override
  String get blindListenComplete => 'Listening without subtitles Complete';

  @override
  String blindListenPassInfo(int count) {
    return 'Listened $count time(s)';
  }

  @override
  String get selectDifficulty => 'How difficult was this?';

  @override
  String get selectDifficultyRequired => 'Select a difficulty to continue';

  @override
  String get listenAgain => 'Listen Again';

  @override
  String get practiceAgain => 'Practice Again';

  @override
  String get nextStage => 'Next';

  @override
  String get skipCountdown => 'Skip';

  @override
  String audioDuration(String duration) {
    return 'Duration: $duration';
  }

  @override
  String estimatedMinutes(int minutes) {
    return 'Est. $minutes min';
  }

  @override
  String get estimatedLessThanOneMinute => 'Est. < 1 min';

  @override
  String get exitBlindListenTitle => 'Exit Listening?';

  @override
  String get exitBlindListenMessage =>
      'Audio is still playing. Are you sure you want to exit?';

  @override
  String get confirmExit => 'Exit';

  @override
  String get library => 'Library';

  @override
  String get myLibrary => 'My Library';

  @override
  String get collectionsTab => 'Collections';

  @override
  String get audioTab => 'Audio';

  @override
  String get manageCollections => 'Manage Collections';

  @override
  String get noAudioItems => 'No audio files yet';

  @override
  String get noAudioItemsHint => 'Import audio files to start practicing';

  @override
  String get done => 'Done';

  @override
  String get sortAudio => 'Sort';

  @override
  String get deleteLearningDataKeepFileHint =>
      'Learning records and saved sentences and vocabulary will also be deleted. This cannot be undone. The media file will be kept.';

  @override
  String get uploadTranscript => 'Upload Subtitles';

  @override
  String get replaceTranscriptTitle => 'Replace Subtitles';

  @override
  String get replaceTranscriptMessage =>
      'A subtitle file already exists. Do you want to replace it?';

  @override
  String get replace => 'Replace';

  @override
  String sentenceCountLabel(int count) {
    return '$count sentences';
  }

  @override
  String wordCountLabel(int count) {
    return '$count words';
  }

  @override
  String get noTranscriptWarning => 'This audio has no subtitles yet';

  @override
  String get intensiveListenAppBarTitle => 'Listen sentence by sentence';

  @override
  String intensiveListenProgress(int current, int total) {
    return 'Sentence $current/$total';
  }

  @override
  String get intensiveListenPeek => 'Peek at subtitles';

  @override
  String get intensiveListenHideSubtitle => 'Hide subtitles';

  @override
  String get intensiveListenUnclear => 'Unclear';

  @override
  String get intensiveListenAutoMarkedDifficult => 'Auto-save, tap to undo';

  @override
  String get intensiveListenMarkedDifficult => 'Unsave';

  @override
  String get intensiveListenNotDifficult => 'Save';

  @override
  String get aiTranslation => 'Translation';

  @override
  String get aiAnalysis => 'Analysis';

  @override
  String get aiLoadFailed => 'Failed to load, tap to retry';

  @override
  String get aiTranslationFailed => 'Translation failed, please retry';

  @override
  String get aiAnalysisFailed => 'Analysis failed, please retry';

  @override
  String get aiRetry => 'Retry';

  @override
  String get aiGrammar => 'Grammar';

  @override
  String get aiVocabulary => 'Key Vocabulary';

  @override
  String get aiListening => 'Listening tips';

  @override
  String get intensiveListenWordDictNotFound => 'Word not found in dictionary';

  @override
  String get intensiveListenCompleteTitle =>
      'Listening sentence by sentence Complete';

  @override
  String get intensiveListenCompleteHint =>
      'Keep reviewing with spaced repetition to fully master it.';

  @override
  String get statSentences => 'Sentences';

  @override
  String get statDifficultSentences => 'challenging';

  @override
  String get statParagraphs => 'Segments';

  @override
  String get exitIntensiveListenTitle => 'Exit Listening sentence by sentence?';

  @override
  String get exitIntensiveListenMessage =>
      'Your progress will be saved. You can continue where you left off.';

  @override
  String get intensiveListenBriefingTitle => 'Listen sentence by sentence';

  @override
  String get intensiveListenBriefingTip =>
      'Listen sentence by sentence. Tap \'Unclear\' to view transcript and analysis.';

  @override
  String get intensiveListenScopeLabel => 'Listening Scope';

  @override
  String get exitWithoutResumePointMessage =>
      'This practice scope keeps no resume point. Next time starts from the beginning.';

  @override
  String intensiveListenBriefingSentenceCount(int count) {
    return '$count sentences';
  }

  @override
  String get intensiveListenNoSubtitle => 'No Subtitles Available';

  @override
  String get intensiveListenNoSubtitleMessage =>
      'This audio has no subtitles. Please upload a subtitle file first.';

  @override
  String get practiceModeTitle => 'Practice mode';

  @override
  String get practiceModeDragHint => 'Slide to choose · Release to apply';

  @override
  String get practiceModeBlindListening => 'Listen Only';

  @override
  String get practiceModeFullDictation => 'Full Dictation';

  @override
  String get practiceModeTypedCloze => 'Gap-fill Dictation';

  @override
  String get practiceModeWordBankCloze => 'Word Bank Dictation';

  @override
  String get practiceModeBlindListeningDesc =>
      'Listen without the text. Peek whenever you need to.';

  @override
  String get practiceModeFullDictationDesc =>
      'Type the whole sentence. Playback stays on the current sentence.';

  @override
  String get practiceModeTypedClozeDesc =>
      'Type the missing words. Playback stays on the current sentence.';

  @override
  String get practiceModeWordBankClozeDesc =>
      'Pick the missing words. Playback stays on the current sentence.';

  @override
  String get practiceModeWordBankClozeCaution =>
      'Word bank dictation can give you a false sense of comprehension. Try gap-fill or full dictation instead.';

  @override
  String get dictationBlankRatio => 'Blank ratio';

  @override
  String dictationBlankRatioHint(int count) {
    return 'Up to $count blanks per sentence';
  }

  @override
  String get dictationInputHint => 'Type what you hear';

  @override
  String dictationBlankLabel(int index) {
    return 'Blank $index';
  }

  @override
  String get dictationCheck => 'Check';

  @override
  String get dictationShowAnswer => 'Show answer';

  @override
  String get dictationRestart => 'Redo';

  @override
  String dictationScore(int correct, int total) {
    return '$correct/$total words correct';
  }

  @override
  String get dictationAllCorrect => 'All correct';

  @override
  String get dictationYourAnswer => 'Your answer';

  @override
  String get dictationCorrectAnswer => 'Correct answer';

  @override
  String get dictationNoWords => 'No words to write in this sentence';

  @override
  String get intensiveListenSettings => 'Settings';

  @override
  String get intensiveListenRepeatCount => 'Repeat per sentence';

  @override
  String get intensiveListenAnnotationReplayUsesRepeatCount =>
      'Repeat on explanation page';

  @override
  String intensiveListenRepeatCountValue(int count) {
    return '$count time(s)';
  }

  @override
  String get intensiveListenPauseLabel => 'Pause between sentences';

  @override
  String get intensiveListenPauseSmart => 'Auto';

  @override
  String get intensiveListenPauseFixed => 'Fixed';

  @override
  String get intensiveListenPauseMultiplierMode => 'Multiplier';

  @override
  String get intensiveListenSettingsTemporaryHint =>
      'Settings are remembered for next time';

  @override
  String get intensiveListenPauseSmartDesc =>
      'Auto-adjusted based on difficulty, sentence length, and learning stage';

  @override
  String get intensiveListenControlModeAutoDesc =>
      'Auto-loop, auto-pause, auto-next';

  @override
  String get intensiveListenControlModeManualDesc =>
      'Repeat as configured, tap next';

  @override
  String intensiveListenPauseMultiplierValue(String value) {
    return '${value}x';
  }

  @override
  String get intensiveListenPauseMultiplierLabel => 'Multiplier';

  @override
  String difficultyRangeLabel(String min, String max) {
    return 'Difficulty level: $min to $max';
  }

  @override
  String communityCollectionVocabulary(String count) {
    return '$count words';
  }

  @override
  String difficultyLabel(String difficulty) {
    return 'Difficulty level: $difficulty';
  }

  @override
  String get completeFirstStudy => 'First Round Complete';

  @override
  String get completeReview => 'Review Complete';

  @override
  String stepProgressLabel(int current, int total, String stage) {
    return 'Stage $current/$total ($stage)';
  }

  @override
  String get manageTags => 'Manage Tags';

  @override
  String get noTagsYet => 'No tags yet';

  @override
  String get createTag => 'Create Tag';

  @override
  String get tagName => 'Tag Name';

  @override
  String get enterTagName => 'Enter tag name';

  @override
  String get selectColor => 'Select Color';

  @override
  String get deleteTag => 'Delete Tag';

  @override
  String deleteTagConfirm(String name) {
    return 'Are you sure you want to delete \"$name\"? It will be removed from all audio files.';
  }

  @override
  String get listenAndRepeatAppBarTitle => 'Listen & Repeat';

  @override
  String listenAndRepeatProgress(int current, int total) {
    return 'Sentence $current/$total';
  }

  @override
  String get listenAndRepeatListenHint => 'Listen, then repeat';

  @override
  String get listenAndRepeatRecordingInProgress => 'Recording...';

  @override
  String get listenAndRepeatAnalyzing => 'Analyzing...';

  @override
  String get listenAndRepeatRatingPerfect => 'Perfect!';

  @override
  String get listenAndRepeatRatingExcellent => 'Excellent';

  @override
  String get listenAndRepeatRatingGood => 'Good';

  @override
  String get listenAndRepeatRatingFair => 'Fair';

  @override
  String get listenAndRepeatRatingKeepGoing => 'Keep going';

  @override
  String get listenAndRepeatRecognitionNoEnglish =>
      'No spoken English detected';

  @override
  String get listenAndRepeatRecognitionPermissionDenied =>
      'Microphone or speech recognition permission is required.';

  @override
  String get listenAndRepeatRecognitionUnavailable =>
      'Speech recognition is unavailable on this device.';

  @override
  String get listenAndRepeatRecognitionError => 'Recognition error';

  @override
  String get recordingRatingFailed =>
      'Couldn\'t score this. Your recording is saved.';

  @override
  String get recordingFailedRetry => 'Recording failed. Please try again.';

  @override
  String get listenAndRepeatRecordingOnly => 'Recording';

  @override
  String get listenAndRepeatCompleteTitle => 'Listen & Repeat Complete';

  @override
  String get exitListenAndRepeatTitle => 'Exit Listen & Repeat?';

  @override
  String get exitListenAndRepeatMessage =>
      'Your progress will be saved. You can continue where you left off.';

  @override
  String get listenAndRepeatBriefingTitle => 'Listen & Repeat';

  @override
  String get listenAndRepeatBriefingTip =>
      'Listen first, then repeat during the pause. By default, each saved sentence will be played three times.';

  @override
  String get listenAndRepeatScopeLabel => 'Repeat Scope';

  @override
  String get listenAndRepeatScopeFullText => 'Full Text';

  @override
  String get listenAndRepeatScopeDifficultOnly => 'Saved Only';

  @override
  String get listenAndRepeatNoDifficultYetHint =>
      'No difficult sentences yet. Finish \"Listen sentence by sentence\" to mark some first, or set the repeat scope to \"Full Text\".';

  @override
  String get listenAndRepeatNoSavedSentencesNoNeed => 'No saved sentences';

  @override
  String listenAndRepeatBriefingSentenceCount(int count) {
    return '$count sentences';
  }

  @override
  String listenAndRepeatBriefingDifficultCount(int count) {
    return '$count saved sentences';
  }

  @override
  String listenAndRepeatBriefingPlayCount(int count) {
    return '$count plays per sentence';
  }

  @override
  String get listenAndRepeatSettings => 'Repeat Settings';

  @override
  String get listenAndRepeatSettingsTemporaryHint =>
      'Settings apply to this session only';

  @override
  String get listenAndRepeatControlModeLabel => 'Control Mode';

  @override
  String get listenAndRepeatControlModeAuto => 'Auto';

  @override
  String get listenAndRepeatControlModeManual => 'Manual';

  @override
  String get listenAndRepeatControlModeAutoDesc =>
      'Auto-record, auto-pause, auto-play next';

  @override
  String get listenAndRepeatControlModeManualDesc =>
      'Tap to record, tap to pause, tap to play the next sentence';

  @override
  String get listenAndRepeatPauseSmartDesc =>
      'Automatically adjusted based on difficulty, sentence length, and learning stage';

  @override
  String sentenceDuration(String duration) {
    return '${duration}s';
  }

  @override
  String difficultSentenceCount(int count) {
    return '$count challenging sentences';
  }

  @override
  String intensiveListenPassInfo(int count) {
    return 'Practiced ${count}x';
  }

  @override
  String shadowingPassInfo(int count) {
    return 'Practiced ${count}x';
  }

  @override
  String get retellBriefingTitle => 'Listen & Retell';

  @override
  String get retellBriefingSubtitle =>
      'Listen and retell segment by segment. Follow the original transcript or use your own words. Visible words help you recall what you heard.';

  @override
  String get retellBriefingSentenceLevel => 'Per Sentence';

  @override
  String get retellTitle => 'Listen & Retell';

  @override
  String retellParagraphProgress(int current, int total) {
    return 'Segment $current/$total';
  }

  @override
  String retellParagraphDuration(String duration) {
    return '${duration}s';
  }

  @override
  String durationMinutesSeconds(int minutes, int seconds) {
    return '${minutes}m ${seconds}s';
  }

  @override
  String get retellPreListenHint => 'Listen first, then retell';

  @override
  String get retellListeningPhase => 'Listen closely...';

  @override
  String get retellCompleteFreePlay => 'Practice Complete';

  @override
  String get retellCompleteTitle => 'Listen & Retell Complete';

  @override
  String get retellPracticeAgain => 'Practice Again';

  @override
  String get retellExitConfirmTitle => 'Exit Listen & Retell?';

  @override
  String get retellExitConfirmMessage =>
      'Current segment progress will be saved.';

  @override
  String get retellDisplayKeywordsOnly => 'Partial';

  @override
  String get retellDisplayShowAll => 'Visible';

  @override
  String get retellDisplayHideAll => 'Hidden';

  @override
  String get retellDisplayHide => 'Hidden';

  @override
  String get retellDisplayShow => 'Visible';

  @override
  String get retellDisplayOriginal => 'Original';

  @override
  String get retellDisplayTranslation => 'Translation';

  @override
  String get retellPromptLanguage => 'Retell with';

  @override
  String get retellPromptLanguageOriginal => 'English';

  @override
  String get retellPromptLanguageTranslation => 'Translation';

  @override
  String get retellPromptLanguageTranslationDesc =>
      'Shows the AI translation instead of the English text, so you can retell in English from the translation.';

  @override
  String get sentenceTranslationLoadFailed =>
      'Translation failed. Tap to retry.';

  @override
  String get sentenceTranslationQuotaExceeded =>
      'Not enough AI credits. Tap to upgrade.';

  @override
  String get retellSettingsTitle => 'Retell Settings';

  @override
  String get retellAutoPlaybackPromptTitle =>
      'Auto-play your recording after retelling?';

  @override
  String get retellAutoPlaybackPromptMessage =>
      'When enabled, your recording plays automatically after each retelling so you can review your pronunciation right away. You can change this anytime in Settings.';

  @override
  String get retellAutoPlaybackKeepOff => 'Not Now';

  @override
  String get retellAutoPlaybackEnable => 'Enable';

  @override
  String get listenAndRepeatAutoPlaybackPromptTitle =>
      'Auto-play your recording after shadowing?';

  @override
  String get listenAndRepeatAutoPlaybackPromptMessage =>
      'When enabled, your recording plays automatically after you repeat each sentence so you can review your pronunciation right away. You can change this anytime in Settings.';

  @override
  String get retellRepeatCount => 'Repeat per segment';

  @override
  String get retellPauseMode => 'Pause between segments';

  @override
  String retellPassInfo(int count) {
    return 'Practiced ${count}x';
  }

  @override
  String get retellKeywordMethod => 'Visible words';

  @override
  String get retellKeywordMethodOff => 'Off';

  @override
  String get retellKeywordMethodRandom => 'Random';

  @override
  String get retellKeywordMethodAi => 'AI';

  @override
  String get retellKeywordMethodAiComingSoon => 'Coming soon';

  @override
  String get retellKeywordRatio => 'Visible Words';

  @override
  String get pauseModeSmart => 'Auto';

  @override
  String get pauseModeFixed => 'Fixed';

  @override
  String get pauseModeMultiplier => 'Multiplier';

  @override
  String get fixedPauseSeconds => 'Fixed pause';

  @override
  String get pauseMultiplier => 'Multiplier';

  @override
  String get settingsSessionOnly => 'Settings apply to current session only';

  @override
  String get reviewDifficultPracticeTitle => 'Practice saved sentences';

  @override
  String get reviewBlindListenDesc =>
      'Listen again to feel how your comprehension has improved';

  @override
  String get reviewDifficultPracticeDesc =>
      'Relisten to saved sentences and repeat the ones you still struggle with';

  @override
  String get reviewRetellParagraphDesc =>
      'Retell again to improve comprehension and expression';

  @override
  String get reviewRetellSummaryDesc =>
      'Summarize the full text, grasp its overall flow, and check how well you have learned it.';

  @override
  String get reviewBriefingTipDifficultPractice =>
      'Listen without subtitles first, then practice the sentences you still struggle with.';

  @override
  String get reviewBriefingTipRetellSummary =>
      'Summarize the full audio in 3-5 sentences.';

  @override
  String reviewDifficultPracticeProgress(int current, int total) {
    return 'Sentence $current/$total';
  }

  @override
  String get reviewDifficultPracticeCompleteTitle =>
      'Saved Sentences Practice Complete';

  @override
  String get reviewDifficultPracticeNone =>
      'No saved sentences to practice. Auto-completed.';

  @override
  String get exitReviewDifficultPracticeTitle => 'Exit Practice?';

  @override
  String get exitReviewDifficultPracticeConfirmMessage =>
      'Your progress will be saved and you can continue next time.';

  @override
  String get downloadErrorStorage =>
      'Not enough storage. Free up space and retry.';

  @override
  String get downloadErrorNetwork =>
      'Network error. Check your connection and retry.';

  @override
  String get downloadErrorCorrupted =>
      'Downloaded file verification failed. Please retry.';

  @override
  String deleteModel(String size) {
    return 'Delete Model ($size)';
  }

  @override
  String get deleteModelAction => 'Delete Model';

  @override
  String get deleteModelConfirmTitle => 'Delete Model?';

  @override
  String deleteModelConfirmMessage(String size) {
    return 'This will free up $size of storage space.';
  }

  @override
  String get retryDownload => 'Retry';

  @override
  String get later => 'Later';

  @override
  String get developer => 'Developer';

  @override
  String get developerOptionsEnabled => 'Developer options enabled';

  @override
  String get developerOptionsDisable => 'Disable developer options';

  @override
  String get timeMachine => 'Time Machine';

  @override
  String get timeMachineUseSystemTime => 'Use system time';

  @override
  String get timeMachineCurrentTime => 'Debug time';

  @override
  String get timeMachineSelectDate => 'Select date';

  @override
  String get timeMachineSelectTime => 'Select time';

  @override
  String get timeMachineReset => 'Use system time';

  @override
  String get manageSubtitles => 'Manage Subtitles';

  @override
  String get localUpload => 'Local Upload';

  @override
  String get aiTranscription => 'Cloud Transcription';

  @override
  String get aiTranscriptionSubtitle => 'Higher accuracy';

  @override
  String get deleteSubtitle => 'Delete Subtitles';

  @override
  String get startTranscription => 'Start Transcription';

  @override
  String get alreadyTranscribedWithOption =>
      'Already transcribed with this option';

  @override
  String get transcriptionUploading => 'Uploading...';

  @override
  String get transcriptionCompressing => 'Compressing audio...';

  @override
  String get transcriptionProcessing => 'Transcribing...';

  @override
  String get transcriptionComplete => 'Complete!';

  @override
  String get transcriptionFailed => 'Transcription failed';

  @override
  String get realtimeAsrUnavailable =>
      'Real-time transcription could not connect. Please try again.';

  @override
  String get transcriptionErrorConnection => 'Unable to connect to server';

  @override
  String get transcriptionErrorTimeout => 'Request timed out, please retry';

  @override
  String get transcriptionErrorServer =>
      'Please check the audio and try again later';

  @override
  String get transcriptionErrorUnknown =>
      'Please check the audio and try again later';

  @override
  String get transcriptionErrorCompression =>
      'Audio compression failed. Please check the audio and try again.';

  @override
  String get transcriptionErrorCompressedFileTooLarge =>
      'Compressed file still exceeds 25MB';

  @override
  String get transcriptionErrorAudioNotFound =>
      'Uploaded audio was not found. Please retry.';

  @override
  String get transcriptionErrorAudioExpired =>
      'Uploaded audio has expired. Please retry.';

  @override
  String get transcriptionErrorRequestInvalid =>
      'The transcription request was invalid. Please update the app and retry.';

  @override
  String get transcriptionErrorApiDeprecated =>
      'This app version is no longer supported. Please update the app.';

  @override
  String get transcriptionEmptyResult => 'No speech detected';

  @override
  String get transcriptionEmptyResultHint =>
      'The audio may contain too much background noise.';

  @override
  String transcriptionErrorFileTooLarge(int maxMb) {
    return 'File too large (max ${maxMb}MB)';
  }

  @override
  String transcriptionErrorTooLong(int maxMin) {
    return 'Audio too long (max $maxMin minutes)';
  }

  @override
  String get deleteSubtitleConfirm =>
      'Are you sure you want to delete the subtitles?';

  @override
  String get deleteSubtitleWarning =>
      'Deleting the subtitles will also clear all saved sentences and learning progress of this audio.';

  @override
  String get languageAutoDetect => 'Auto Detect';

  @override
  String get mixedLanguageNotSupported =>
      'Mixed-language audio is not supported yet';

  @override
  String get selectLanguage => 'Select Language';

  @override
  String get autoMergeShortSentences => 'Merge short sentences';

  @override
  String get autoMergeShortSentencesHint => 'Targets 3-7s';

  @override
  String get overwriteExistingSubtitle => 'Overwrite existing subtitles?';

  @override
  String get overwriteExistingSubtitleMessage =>
      'This will replace the current subtitles. Continue?';

  @override
  String get overwrite => 'Overwrite';

  @override
  String get importCloudSubtitle => 'Import from cloud drive';

  @override
  String get downloadPodcastSubtitle => 'Download Podcast Subtitles';

  @override
  String get downloadPodcastSubtitleSubtitle =>
      'Provided by the podcast, no transcription needed';

  @override
  String get podcastTranscriptReminderTitle =>
      'Podcast subtitles may be inaccurate';

  @override
  String get podcastTranscriptReminderMessage =>
      'Subtitles provided by podcasts vary in quality and may not match the audio. If they are inaccurate, you can use cloud transcription to generate subtitles instead.';

  @override
  String get podcastTranscriptReminderConfirm => 'Got it';

  @override
  String get downloadSubtitle => 'Download Subtitles';

  @override
  String get downloadSubtitleFailed => 'Failed to download subtitles';

  @override
  String get audioContentEmptyWarning => 'Possibly empty';

  @override
  String get audioContentDamagedWarning => 'Audio issue';

  @override
  String get audioContentSilentWarning => 'Possibly silent';

  @override
  String get transcriptionDamagedConfirmTitle => 'Audio may be damaged';

  @override
  String get transcriptionDamagedConfirmMessage =>
      'This audio may be damaged or in an incompatible format. Transcribe anyway?';

  @override
  String get transcriptionSilentConfirmTitle => 'Audio may be empty';

  @override
  String get transcriptionSilentConfirmMessage =>
      'This audio appears to be silent with no speech. Transcribe anyway?';

  @override
  String get transcriptionSilentConfirmProceed => 'Transcribe anyway';

  @override
  String transcriptionAudioFileSize(Object size) {
    return 'File size: $size';
  }

  @override
  String transcriptionAudioDuration(Object duration) {
    return 'Duration: $duration';
  }

  @override
  String get transcriptionAudioUnknown => 'Not detected';

  @override
  String get selectCollection => 'Collection (Optional)';

  @override
  String get noCollection => 'None';

  @override
  String get addSubtitle => 'Add Subtitle';

  @override
  String get retryTranscription => 'Retry';

  @override
  String studyTimeMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String studyTimeHoursMinutes(int hours, int minutes) {
    return '${hours}h ${minutes}m';
  }

  @override
  String get studyTasks => 'Study Tasks';

  @override
  String get startButton => 'Start';

  @override
  String get continueButton => 'Continue';

  @override
  String streakDays(int count) {
    return '${count}d streak';
  }

  @override
  String get studyLookupEntry => 'Lookup';

  @override
  String get todayStudyTimeShort => 'Today';

  @override
  String get weekStudyTimeShort => 'This Week';

  @override
  String readyToReview(int count) {
    return 'Ready to Review ($count)';
  }

  @override
  String upcomingReviews(int count) {
    return 'Upcoming Reviews ($count)';
  }

  @override
  String get recommendedForYou => 'Recommended for you';

  @override
  String completedSection(int count) {
    return 'Completed Materials ($count)';
  }

  @override
  String get noStudyTasks => 'No study tasks yet';

  @override
  String get noStudyTasksHint => 'Import audio files to start practicing.';

  @override
  String get goToLibrary => 'Go to Library';

  @override
  String get allDoneTitle => 'All done for now!';

  @override
  String get allDoneHint => 'Well Done! Come back later for reviews.';

  @override
  String overdueDays(int count) {
    return 'Due ${count}d ago';
  }

  @override
  String overdueHours(int count) {
    return 'Due ${count}h ago';
  }

  @override
  String get reviewDue => 'Review due';

  @override
  String availableInDays(int count) {
    return 'in ${count}d';
  }

  @override
  String availableInHours(int count) {
    return 'in ${count}h';
  }

  @override
  String subStageLabelFirstLearn(String subStage) {
    return 'First Round - $subStage';
  }

  @override
  String subStageLabelReview(String reviewName, String subStage) {
    return '$reviewName - $subStage';
  }

  @override
  String get favoritesSentences => 'Sentences';

  @override
  String get favoritesVocabulary => 'Vocabulary';

  @override
  String get favoritesNoSentences => 'No saved sentences yet';

  @override
  String get favoritesNoSentencesHint =>
      'Bookmark challenging sentences during listening sentence by sentence or repeating';

  @override
  String get favoritesNoVocabulary => 'No saved vocabulary yet';

  @override
  String get favoritesNoVocabularyHint =>
      'Tap a word to look it up and save it';

  @override
  String get favoritesItemReview => 'Review';

  @override
  String favoritesBookmarkCount(int count) {
    return '$count sentences';
  }

  @override
  String get undo => 'Undo';

  @override
  String get favoritesSaveVocabulary => 'Save';

  @override
  String get favoritesUnsaveVocabulary => 'Unsave';

  @override
  String get favoritesEditVocabulary => 'Edit';

  @override
  String get favoritesEditVocabularyLabel => 'Display text';

  @override
  String get favoritesEditVocabularyEmpty => 'Text cannot be empty';

  @override
  String favoritesEditVocabularyTooLong(int max) {
    return 'Up to $max characters';
  }

  @override
  String get favoritesAiLookup => 'AI';

  @override
  String get bookmarkReviewTitle => 'Review Saved Sentences';

  @override
  String get bookmarkReviewStart => 'Start Review';

  @override
  String bookmarkReviewDueCount(int count) {
    return '$count due for review';
  }

  @override
  String get bookmarkReviewNothingToReview => 'All Done!';

  @override
  String favoriteVocabularyReviewDueCount(int count) {
    return '$count due for review';
  }

  @override
  String get favoriteReviewNothingToReview => 'All Done!';

  @override
  String get bookmarkReviewComplete => 'Review Complete';

  @override
  String get bookmarkReviewAudioSkipped =>
      'Audio unavailable, skip this sentence';

  @override
  String bookmarkReviewFromAudio(String name) {
    return 'From: $name';
  }

  @override
  String get favoriteSourceMaterialNotFound => 'Source material not found';

  @override
  String get bookmarkReviewUnsave => 'Unsave';

  @override
  String get bookmarkReviewTapReplay => 'Listen and recall';

  @override
  String get bookmarkReviewLoadingAudio => 'Loading audio…';

  @override
  String get bookmarkReviewPlaying => 'Playing';

  @override
  String get bookmarkReviewPlayOriginal => 'Listen again';

  @override
  String get bookmarkReviewTapRetry => 'Tap to retry';

  @override
  String get bookmarkReviewListenPrompt => 'Tap to replay from the beginning';

  @override
  String get bookmarkReviewReadyTitle => 'Show answer';

  @override
  String get bookmarkReviewCompleted => 'All Done!';

  @override
  String get bookmarkReviewUnsaveFailed =>
      'Couldn\'t unsave this sentence. Please try again.';

  @override
  String get bookmarkReviewSettingsTitle => 'Review settings';

  @override
  String get bookmarkReviewShowVideo => 'Show video';

  @override
  String get bookmarkReviewShowNextReviewTime => 'Show next review time';

  @override
  String get favoriteReviewAutoPlayFront => 'Auto-play front';

  @override
  String get favoriteReviewAutoPlayBack => 'Auto-play back';

  @override
  String get favoriteReviewAdvanceMode => 'Review mode';

  @override
  String get favoriteReviewAdvanceModeManual => 'Manual';

  @override
  String get favoriteReviewAdvanceModeAuto => 'Auto';

  @override
  String get favoriteReviewAutoAdvancePromptTitle =>
      'Auto-advance favorite reviews?';

  @override
  String get favoriteReviewAutoAdvancePromptMessage =>
      'When enabled, cards automatically flip and advance. You can adjust this anytime in Review Settings.';

  @override
  String get favoriteReviewAutoAdvanceDelay => 'Wait Time';

  @override
  String get favoriteReviewAutoAdvanceDelayHint =>
      'Delay before the next automatic action';

  @override
  String favoriteReviewAutoAdvanceDelaySeconds(int seconds) {
    return '${seconds}s';
  }

  @override
  String get favoriteReviewAutoAdvanceCountdown =>
      'Runs automatically when the countdown ends';

  @override
  String get favoriteReviewLearnAhead => 'Learn ahead';

  @override
  String get favoriteReviewLearnAheadHint =>
      'Review upcoming cards early after finishing other cards';

  @override
  String get favoriteReviewLearnAheadOff => 'Off';

  @override
  String favoriteReviewLearnAheadMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String get studyFavoriteSentences => 'Saved Sentences';

  @override
  String get studyFavoriteVocabulary => 'Saved Words';

  @override
  String get favoriteReviewStudyPageMinDueCount => 'Show on Study page';

  @override
  String get favoriteReviewStudyPageMinDueCountHint =>
      'Saved sentences and vocabulary each appear once this many are due';

  @override
  String favoriteReviewStudyPageMinDueCountValue(int count) {
    return '$count due';
  }

  @override
  String get favoriteReviewShowVocabularyOnFront => 'Show vocabulary on front';

  @override
  String get favoriteReviewShowWordDefinitionOnFront =>
      'Show definition on front';

  @override
  String get favoriteReviewShowWordDefinitionOnFrontHint => 'Words only';

  @override
  String get favoriteReviewSentenceSettings => 'Saved sentence review';

  @override
  String get favoriteReviewVocabularySettings => 'Saved vocabulary review';

  @override
  String get bookmarkReviewOrder => 'Review order';

  @override
  String get bookmarkReviewOrderSmart => 'Auto';

  @override
  String get bookmarkReviewOrderDueAt => 'Earliest due first';

  @override
  String get bookmarkReviewOrderRandom => 'Random';

  @override
  String get bookmarkReviewRatingAgain => 'Missed';

  @override
  String get bookmarkReviewRatingGood => 'Got it';

  @override
  String get favoriteVocabularyReviewTitle => 'Review Saved Vocabulary';

  @override
  String get favoriteVocabularyReviewCompleted => 'All Done!';

  @override
  String get favoriteVocabularyReviewTapReplay => 'Tap to replay';

  @override
  String get favoriteVocabularyReviewLoadingAudio => 'Loading audio…';

  @override
  String get favoriteVocabularyReviewPlaying => 'Playing';

  @override
  String get favoriteVocabularyReviewTapRetry => 'Tap to retry';

  @override
  String get favoriteVocabularyReviewAudioSkipped =>
      'Audio unavailable, tap to retry';

  @override
  String get favoriteVocabularyReviewReadyTitle => 'Show answer';

  @override
  String get bookmarkReviewRatingEasy => 'Easy';

  @override
  String get difficultPracticeSettings => 'Practice Settings';

  @override
  String get difficultPracticeSettingsHint =>
      'Settings apply to this session only';

  @override
  String get difficultPracticeBlindListenRepeat =>
      'Times to Listen without subtitles';

  @override
  String get difficultPracticeShadowReadingRepeat =>
      'Times to Listen and Repeat';

  @override
  String get inputWordsShort => 'Input';

  @override
  String get outputWordsShort => 'Output';

  @override
  String listenTimeWords(String time, String words) {
    return 'Listen: $time · $words';
  }

  @override
  String speakTimeWords(String time, String words) {
    return 'Speak: $time · $words';
  }

  @override
  String get learnedWordFormsShort => 'Vocab';

  @override
  String get learnedWordsEmptyHint =>
      'No words learned yet. Complete a listening session first.';

  @override
  String get learnedWordsSortTimeAsc => 'Oldest Learned';

  @override
  String get learnedWordsSortTimeDesc => 'Recently Learned';

  @override
  String get flashcardComplete => 'Review Complete';

  @override
  String get flashcardSortAlphaAsc => 'A → Z';

  @override
  String get flashcardSortAlphaDesc => 'Z → A';

  @override
  String get freePlay => 'Listen Your Way';

  @override
  String get wordAiAnalysis => 'AI Analysis';

  @override
  String get wordAiContextMeaning => 'Contextual Meaning';

  @override
  String get wordAiCollocations => 'Collocations';

  @override
  String get wordAiUsage => 'Usage Notes';

  @override
  String get wordAiWordFamily => 'Word Family';

  @override
  String get storage => 'Data & Storage';

  @override
  String get other => 'Other';

  @override
  String get aboutEchoLoop => 'About Echo Loop';

  @override
  String get helpAndSupport => 'Help & Support';

  @override
  String get appInformation => 'App Information';

  @override
  String get clearCache => 'Clear Cache';

  @override
  String get clearCacheConfirm =>
      'This clears temporary cache to free up space. Your learning records and favorites are not affected, and data is regenerated when needed. Continue?';

  @override
  String get clearCacheSuccess => 'Cache cleared';

  @override
  String clearCacheSuccessWithSize(String size) {
    return 'Cache cleared, freed $size';
  }

  @override
  String get clearCacheEmpty => 'Cache is already empty';

  @override
  String get confirm => 'Confirm';

  @override
  String get autoCompletedNoDifficultReview => '0 saved sentence, skipped';

  @override
  String get termsOfService => 'Terms of Service';

  @override
  String get privacyPolicy => 'Privacy Policy';

  @override
  String get feedback => 'Feedback & Suggestions';

  @override
  String get feedbackHint =>
      'Share your suggestions or describe any issues you\'ve encountered.';

  @override
  String get feedbackAdd => 'Add attachments';

  @override
  String get feedbackPrivacy => 'Up to 10 attachments, 100 MB in total.';

  @override
  String get feedbackLogin => 'Sign in to send feedback';

  @override
  String get feedbackSubmit => 'Send feedback';

  @override
  String get feedbackSubmitting => 'Submitting…';

  @override
  String get feedbackSuccess => 'Thanks for your feedback!';

  @override
  String get feedbackFailed => 'Submission failed. Please try again.';

  @override
  String get feedbackInvalid => 'Check file access, count and size.';

  @override
  String get feedbackEmailHint => 'You can also email us';

  @override
  String get rateOnAppStore => 'Rate on the App Store';

  @override
  String get rateOnGooglePlay => 'Rate on Google Play';

  @override
  String get joinCommunity => 'Join Community';

  @override
  String get aboutCommunity => 'Join Community';

  @override
  String get joinCommunityInviteSubtitle => 'Learn, ask, and share';

  @override
  String get viewSourceCode => 'Open Source Project';

  @override
  String updateAvailable(String version) {
    return 'New Version v$version';
  }

  @override
  String get updateNow => 'Update Now';

  @override
  String get updateLater => 'Later';

  @override
  String get forceUpdateTitle => 'Update Required';

  @override
  String get forceUpdateMessage =>
      'Your current version is no longer supported. Please update to continue.';

  @override
  String get releaseNotesTitle => 'What\'s New';

  @override
  String get copyDownloadLink => 'Copy Download Link';

  @override
  String get linkCopied => 'Link copied';

  @override
  String get checkForUpdate => 'Check for Updates';

  @override
  String get alreadyLatest => 'Already up to date';

  @override
  String get checkUpdateFailed => 'Check failed, please check your network';

  @override
  String get demoMode => 'Demo Mode';

  @override
  String get practiceRemoveMark => 'Unmark';

  @override
  String get practiceAddMark => 'Re-mark';

  @override
  String get blindListenListeningHint => 'Listen closely...';

  @override
  String get blindListenPreListenHint => 'Listen first, then recall';

  @override
  String get blindListenSettingsTitle => 'Listening Settings';

  @override
  String get blindListenPauseBetween => 'Pause between segments';

  @override
  String get blindListenTargetDuration => 'Segment length';

  @override
  String get blindListenDisplayHideAll => 'Hide Subtitles';

  @override
  String get blindListenRecallHint => 'Recall what you just heard';

  @override
  String get blindListenControlModeAutoDesc =>
      'Auto-repeat, auto-pause, auto-next';

  @override
  String get blindListenControlModeManualDesc => 'Tap to replay, tap next';

  @override
  String get blindListenNoParagraph => 'Unsegmented';

  @override
  String blindListenParagraphCount(int count) {
    return '$count segment';
  }

  @override
  String get resetLearningProgress => 'Reset Progress';

  @override
  String get resetLearningProgressConfirmTitle => 'Reset Learning Progress?';

  @override
  String resetLearningProgressConfirmMessage(String name) {
    return 'This will clear all learning progress for \"$name\". This action cannot be undone.';
  }

  @override
  String get resetLearningProgressDone => 'Learning progress has been reset';

  @override
  String get pauseLearning => 'Pause';

  @override
  String get resumeLearning => 'Resume Learning';

  @override
  String get pausedChipLabel => 'Paused';

  @override
  String get pauseLearningConfirmTitle => 'Pause Learning?';

  @override
  String get pauseLearningConfirmMessage =>
      'Review scheduling for this audio will stop. You can resume anytime.';

  @override
  String reviewReminderBody(String audioName, int round) {
    return '$audioName · Review round $round is ready';
  }

  @override
  String get reviewReminderSavedBody1 =>
      'Time to review your saved sentences and words';

  @override
  String get reviewReminderSavedBody2 =>
      'Listen to your saved sentences once more to lock them in';

  @override
  String get reviewReminderSavedBody3 => 'A few sentences in spare time add up';

  @override
  String get reviewReminderSavedBody4 =>
      'Your saved sentences are waiting for you';

  @override
  String get reviewReminderSavedBody5 =>
      'Repetition is how it sticks. Let\'s review';

  @override
  String get reviewReminderSavedBody6 =>
      'Listen a few more times and your saved sentences become yours';

  @override
  String get reviewReminderSavedBody7 =>
      'Spaced repetition is the key to memory. Let\'s do a round';

  @override
  String get reviewReminderSavedBody8 =>
      'Hear a familiar sentence again and you\'ll notice something new';

  @override
  String get reviewReminderSavedBody9 =>
      'Saved items need review, or they\'ll fade';

  @override
  String get reviewReminderSavedBody10 =>
      'Listening builds over time. Review your saved sentences';

  @override
  String get stageBlindListen => 'Listen without subtitles';

  @override
  String get stageIntensiveListen => 'Listen sentence by sentence';

  @override
  String get stageListenAndRepeat => 'Listen & Repeat';

  @override
  String get stageRetell => 'Listen & Retell';

  @override
  String get stageReviewDifficultPractice => 'Practice saved sentences';

  @override
  String get stageBookmarkReview => 'Sentence Review';

  @override
  String get stageFlashcard => 'Vocabulary Review';

  @override
  String stageBreakdownTitle(String date) {
    return '$date';
  }

  @override
  String get stageBreakdownToday => ' (Today)';

  @override
  String get stageBreakdownTotal => 'Total';

  @override
  String get stageBreakdownLessThanOneMin => '<1m';

  @override
  String get stageBreakdownListenShort => 'Listen';

  @override
  String get stageBreakdownSpeakShort => 'Speak';

  @override
  String get todayNewWordsShort => 'New words';

  @override
  String get stageBreakdownNoStageData =>
      'Detailed breakdown data starts recording from this version';

  @override
  String get stageBreakdownNoRecord => 'No study record for this day';

  @override
  String get chartLegendListening => 'Listening';

  @override
  String get chartLegendSpeaking => 'Speaking';

  @override
  String get chartLegendOther => 'Other';

  @override
  String get chartLegendOtherHint => 'Thinking, pauses, etc.';

  @override
  String get reminderSettings => 'Review Reminder';

  @override
  String get savedReviewReminderSection => 'Favorites Review';

  @override
  String get savedReviewReminderToggle => 'Daily Reminder';

  @override
  String get savedReviewReminderTime => 'Daily Reminder Time';

  @override
  String get savedReviewReminderDescription =>
      'Get a daily reminder to review your saved sentences and words.';

  @override
  String get audioReviewReminderSection => 'Audio & Video Review';

  @override
  String get audioReviewReminderToggle => 'Due Reminder';

  @override
  String get audioReviewReminderDescription =>
      'Get notified when an audio or video is due for review.';

  @override
  String get notificationPromptTitle => 'Lock in what you\'ve learned';

  @override
  String get notificationPromptBody =>
      'Memory sticks when you review at the right moments. We\'ll nudge you only when it matters.';

  @override
  String get notificationPromptTitleLearning => 'Review while it\'s fresh';

  @override
  String get notificationPromptBodyLearning =>
      'Turn on reminders — we\'ll nudge you at the right time to reinforce what you just learned.';

  @override
  String get notificationPromptTitleBookmark =>
      'Don\'t forget your saved items';

  @override
  String get notificationPromptBodyBookmark =>
      'Turn on reminders to review your saved content on a regular schedule.';

  @override
  String get notificationPromptCtaGrant => 'Turn on reminders';

  @override
  String get notificationPromptCtaDismiss => 'Maybe later';

  @override
  String get notificationDisabledBanner =>
      'Notifications are off. You won\'t receive review reminders.';

  @override
  String get notificationDisabledBannerCta => 'Open Settings';

  @override
  String get notificationNotGrantedBanner =>
      'Allow notifications to receive daily review reminders.';

  @override
  String get notificationNotGrantedBannerCta => 'Turn on';

  @override
  String recentCompletions(int count) {
    return 'Recently Completed Tasks ($count)';
  }

  @override
  String get timeAgoJustNow => 'Just now';

  @override
  String timeAgoMinutes(int minutes) {
    return '${minutes}m ago';
  }

  @override
  String timeAgoHours(int hours) {
    return '${hours}h ago';
  }

  @override
  String timeFromNowSeconds(int seconds) {
    return 'in $seconds seconds';
  }

  @override
  String get exportAudio => 'Export Audio';

  @override
  String get exportAudioFile => 'Audio';

  @override
  String get exportVideo => 'Export Video';

  @override
  String get exportVideoFile => 'Video';

  @override
  String get exportSubtitleFile => 'Subtitles';

  @override
  String get exportSelectFiles => 'Select files to export';

  @override
  String get exportPdf => 'Export PDF';

  @override
  String get pdfExporting => 'Generating PDF…';

  @override
  String pdfExportFailed(String error) {
    return 'Failed to export PDF: $error';
  }

  @override
  String pdfMetaDuration(String duration) {
    return 'Duration $duration';
  }

  @override
  String pdfMetaSentences(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sentences',
      one: '1 sentence',
    );
    return '$_temp0';
  }

  @override
  String pdfMetaWords(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count words',
      one: '1 word',
    );
    return '$_temp0';
  }

  @override
  String get pdfAppendixTitle => 'Appendix · Sentence Analysis';

  @override
  String get pdfPreviewTitle => 'Export Preview';

  @override
  String get pdfShare => 'Share';

  @override
  String get pdfOptionTranslation => 'Translations of saved sentences';

  @override
  String get pdfOptionVocab => 'meanings of saved words';

  @override
  String get pdfOptionAnalysis => 'Key Sentence Analysis';

  @override
  String get pdfExportReminderTitle => 'The PDF is your review notes';

  @override
  String get pdfExportReminderMessage =>
      'We recommend exporting the PDF after completing your First Round.\n\n listening sentence by sentence, repeating, and listening without subtitles help you master what you heard, and the PDF collects the translations and analysis of saved sentences, and saved words for later review.';

  @override
  String get pdfExportReminderConfirm => 'Got it';

  @override
  String get exportSuccess => 'Export complete';

  @override
  String get activityCalendar => 'Activity Calendar';

  @override
  String get studyDurationNoRecords => 'No study records';

  @override
  String monthlySummaryTitle(String month) {
    return '$month Statistics';
  }

  @override
  String get unitMinute => 'min';

  @override
  String get unitHour => 'h';

  @override
  String get unitDay => 'd';

  @override
  String hourMinuteUnit(int minutes) {
    return 'h ${minutes}m';
  }

  @override
  String get unitSecond => 's';

  @override
  String get unitItem => 'items';

  @override
  String get monthlyTotal => 'Total';

  @override
  String get monthlyActiveDays => 'Active days';

  @override
  String get monthlyAvgPerDay => 'Avg/day';

  @override
  String get monthlyBestStreak => 'Best streak';

  @override
  String get senseGroupSplit => 'Split into Chunks';

  @override
  String get senseGroupLoading => 'Chunking...';

  @override
  String get senseGroupSingleGroup => 'This sentence is a single chunk';

  @override
  String get senseGroupSave => 'Save';

  @override
  String get senseGroupSaved => 'Saved';

  @override
  String get annotationBtnSenseGroup => 'Chunks';

  @override
  String get annotationBtnSenseGroupMedium => 'Major Chunks';

  @override
  String get annotationBtnSenseGroupFine => 'Minor Chunks';

  @override
  String get annotationBtnTranslation => 'Translation';

  @override
  String get annotationBtnAnalysis => 'Analysis';

  @override
  String get senseGroupLoadFailed => 'Chunking failed, please retry';

  @override
  String get senseGroupSignInRequiredTitle => 'Sign in to use AI features';

  @override
  String get senseGroupSignInRequiredMessage =>
      'Please sign in before using AI features.';

  @override
  String get pronunciationSignInRequiredTitle => 'Sign in to play audio';

  @override
  String get pronunciationSignInRequiredMessage =>
      'Please sign in to play word or sentence audio.';

  @override
  String get lookupSignInRequiredTitle => 'Sign in to look up words';

  @override
  String get lookupSignInRequiredMessage =>
      'Dictionary lookup requires an account. Please sign in first.';

  @override
  String get senseGroupWordTimestampsMissing =>
      'The imported subtitles have no word-level timestamps, so chunks can\'t be played. Try cloud transcription.';

  @override
  String get transcriptionSignInRequiredTitle =>
      'Sign in to use AI transcription';

  @override
  String get transcriptionSignInRequiredMessage =>
      'AI transcription uses the cloud transcription service. Sign in to transcribe audio with AI.';

  @override
  String get senseGroupNotAvailable =>
      'Chunk playback isn\'t available for this audio yet';

  @override
  String get wordTimestampsNotFound =>
      'Word-level timestamps not found. Please restart the app to retry.';

  @override
  String get recycleBinTitle => 'Recycle Bin';

  @override
  String get reviewStatisticsTitle => 'Review statistics';

  @override
  String get reviewStatisticsAll => 'All';

  @override
  String get reviewStatisticsSentences => 'Sentences';

  @override
  String get reviewStatisticsVocabulary => 'Vocabulary';

  @override
  String get reviewStatisticsTodayOverview => 'Today at a glance';

  @override
  String get reviewStatisticsTodayCompleted => 'Completed today';

  @override
  String get reviewCompletionReviewed => 'Reviewed';

  @override
  String get reviewStatusRemaining => 'Remaining';

  @override
  String get reviewStatisticsDuration => 'Review time';

  @override
  String reviewStatisticsCurrentDue(String count) {
    return '$count ready to review';
  }

  @override
  String reviewStatisticsCurrentDueBreakdown(Object overdue, Object today) {
    return '$overdue overdue, $today due today';
  }

  @override
  String get reviewStatisticsStreak => 'Review streak';

  @override
  String reviewStatisticsStreakExplanation(int count) {
    return 'Reviewed on $count consecutive days';
  }

  @override
  String get reviewStatisticsLearningRhythm => 'Learning rhythm';

  @override
  String get reviewStatisticsTrend => 'Last 30 days';

  @override
  String get reviewStatisticsTrendExplanation =>
      'Distinct saved items completed each day';

  @override
  String get reviewStatisticsReviewPlan => 'Review plan';

  @override
  String get reviewStatisticsUpcoming => 'Next 7 days, including today';

  @override
  String get reviewStatisticsUpcomingExplanation =>
      'Saved items due on each day';

  @override
  String get reviewStatisticsTodayShort => 'Today';

  @override
  String get reviewStatisticsRecentPerformance => 'Recent performance';

  @override
  String get reviewStatisticsRatings => '30-day retention rate';

  @override
  String get reviewStatisticsRetentionRate => 'Retention';

  @override
  String get reviewStatisticsRetentionExplanation =>
      'Based on each item\'s first review in the last 30 days.\nRetention rate = (Got it + Easy) / Total';

  @override
  String get reviewStatisticsEmptyRatings => 'No ratings yet';

  @override
  String get reviewStatisticsContent => 'Reviewed content';

  @override
  String get reviewStatisticsContentExplanation =>
      'Completed at least one review';

  @override
  String get reviewStatisticsHistory => 'History';

  @override
  String reviewStatisticsItemCount(int count) {
    return '$count items';
  }

  @override
  String get reviewStatisticsLoadError => 'Could not load statistics';

  @override
  String get recycleBinEmpty => 'No removed items';

  @override
  String get recycleBinClearAll => 'Clear All';

  @override
  String recycleBinClearAllConfirm(int count) {
    return 'Permanently delete all $count items? This cannot be undone.';
  }

  @override
  String get recycleBinSortTimeDesc => 'Recently Removed';

  @override
  String get recycleBinSortTimeAsc => 'Oldest Removed';

  @override
  String recycleBinItemCount(int count) {
    return '$count items';
  }

  @override
  String filesSelected(int count) {
    return '$count files selected';
  }

  @override
  String processingFileOf(int current, int total) {
    return 'Processing $current of $total...';
  }

  @override
  String importingFileProgress(int current, int total, String name) {
    return 'Importing $current/$total: $name';
  }

  @override
  String multipleAudioAdded(int count) {
    return '$count items added';
  }

  @override
  String audioImportedCount(int count) {
    return '$count items imported';
  }

  @override
  String audioImportedWithSubtitleCount(int count) {
    return '$count with subtitles';
  }

  @override
  String duplicatesSkipped(int count) {
    return 'Skipped $count duplicates';
  }

  @override
  String importFailedCount(int count) {
    return '$count failed';
  }

  @override
  String get duplicatesSkippedDetail =>
      'The following files have identical content to items already in this collection and were skipped:';

  @override
  String duplicateExistingFileName(String name) {
    return 'Duplicate file name: $name';
  }

  @override
  String duplicateOfExisting(String name) {
    return 'Same content as \"$name\"';
  }

  @override
  String get removeFile => 'Remove';

  @override
  String get dictionaryLookupFailed =>
      'Lookup failed. Check your network and try again';

  @override
  String dictionaryBaseFormHint(String lemma) {
    return 'Showing results for base form “$lemma”';
  }

  @override
  String get download => 'Download';

  @override
  String get retry => 'Retry';

  @override
  String get mediaPreparingHint => 'Downloading audio and subtitles…';

  @override
  String get guideNext => 'Next';

  @override
  String get guideDone => 'Done';

  @override
  String get guideSkip => 'Skip';

  @override
  String get guideLibraryCreateCollectionDescription =>
      'Tap here to create a new collection.';

  @override
  String get guideCollectionAudioMenuDescription =>
      'Tap here to manage this audio\'s subtitles, the collection it belongs to, tags, and more.';

  @override
  String get guideCollectionUploadDescription =>
      'Tap here to upload your own audio.';

  @override
  String get guidePlanAddSubtitleTitle => 'Add subtitles';

  @override
  String get guidePlanAddSubtitleDescription =>
      'Generate subtitles with AI in one tap, or upload a local subtitle file. You can start practicing this audio right after.';

  @override
  String get guidePlanFreePlayTitle => 'Listen Your Way';

  @override
  String get guidePlanFreePlayDescription =>
      'A flexible, all-in-one audio player for listening in your own way and at your own pace.';

  @override
  String get guidePlanStartLearningTitle => 'Follow the default practice plan';

  @override
  String get guidePlanStartLearningDescription =>
      'Tap here to follow the default practice plan step by step. Echo Loop will guide you and remind you to review at the right time.';

  @override
  String get guidePlanPauseLearningTitle => 'Pause';

  @override
  String get guidePlanPauseLearningDescription =>
      'If you no longer want to practice this audio, tap here to pause anytime. Review reminders will stop, and you can resume with one tap later.';

  @override
  String get guideRetellSkipTitle => 'Skip retelling this time';

  @override
  String get guideRetellSkipDescription =>
      'Retelling builds spoken English fast. If you want to focus on listening for now, tap here to skip this step.';

  @override
  String get learningProgressLoadFailed =>
      'Failed to load learning progress. Please try again later.';

  @override
  String get guideStudyStatsHeaderTitle => 'Today at a glance';

  @override
  String get guideStudyStatsHeaderDescription =>
      'Your listening time, speaking practice time, and new vocabulary for today are all summarized here. Tap a card or bar for a more detailed breakdown.';

  @override
  String get guideStudyStreakDescription =>
      'Tap here to view your learning calendar.';

  @override
  String get guideFavoritesSentencesListDescription =>
      'Your saved sentences, grouped by source.';

  @override
  String get guideFavoritesVocabularyListDescription =>
      'Your saved words, phrases, and chunks.';

  @override
  String get guideSentenceTileBodyDescription =>
      'Tap the sentence to play from here.';

  @override
  String get guideSentenceTileExplanationDescription =>
      'Tap the explanation icon on the left to view this sentence\'s explanation.';

  @override
  String get viewSentenceExplanation => 'View sentence explanation';

  @override
  String get guideSubtitleEditorBoundaryHandleDescription =>
      'Drag the red or green handles on the waveform to adjust the current sentence\'s start and end time.';

  @override
  String get guideSubtitleEditorSentencePlayDescription =>
      'Tap the play button on the left to play this sentence.';

  @override
  String get guideSubtitleEditorSentenceMenuDescription =>
      'Tap the menu on the right to merge or delete this sentence.';

  @override
  String get guideSentenceAnnotationSentenceDescription =>
      'Tap or press and hold to select text and look up words.';

  @override
  String get guideSentenceAnnotationSenseGroupDescription =>
      'Break the sentence into chunks to make long, complex lines easier to follow.';

  @override
  String get guideSentenceAnnotationAnalysisDescription =>
      'Check the grammar, key phrases and listening tips for this sentence.';

  @override
  String get resetNewUserGuide => 'Reset New User Guide';

  @override
  String get resetNewUserGuideDone => 'New user guide has been reset';

  @override
  String get resetOnboarding => 'Reset Onboarding Survey';

  @override
  String get resetOnboardingDone =>
      'Onboarding reset; please restart the app to retake the survey';

  @override
  String get discoverCommunityCollections => 'Discover Resources';

  @override
  String get discoverCategoryAll => 'All';

  @override
  String get discoverEmpty => 'No curated collections yet';

  @override
  String get discoverLoadFailed => 'Failed to load, tap to retry';

  @override
  String get discoverRetry => 'Retry';

  @override
  String get discoverPodcastEntryTitle => 'Apple Podcasts';

  @override
  String get discoverPodcastEmpty => 'No curated podcasts yet';

  @override
  String get podcastSignInRequiredMessage =>
      'Sign in to add curated podcasts to My Collections and keep learning future episodes.';

  @override
  String get podcastPreviewSubscribeFailed =>
      'Failed to add. Some RSS feeds or Apple Podcasts may be unavailable on the current network. Try again later or switch networks.';

  @override
  String get podcastEnrollNeededTitle => 'Add Podcast First';

  @override
  String get podcastEnrollNeededMessage =>
      'Add this podcast to My Collections, then you can download and learn this episode.';

  @override
  String get podcastPreviewNetworkFailed =>
      'Could not fetch podcast content. Apple Podcasts or some RSS feeds may be unavailable on the current network. Try again later or switch networks.';

  @override
  String get podcastPreviewAppleFailed =>
      'Could not recognize the Apple Podcast link. The current network may not reach Apple\'s podcast lookup service. Try again later or switch networks.';

  @override
  String get podcastPreviewParseFailed =>
      'This podcast feed format is not supported, so the episode list could not be read.';

  @override
  String get podcastFeedBlocked =>
      'This podcast source is blocking automated access on the current network. Try again later or switch to a different network.';

  @override
  String get podcastPreviewEmpty => 'No episodes were found yet.';

  @override
  String get localCollectionBadge => 'Local';

  @override
  String get communityBadge => 'Shared';

  @override
  String get communityDeprecatedBadge => 'Removed';

  @override
  String get podcastCollectionBadge => 'Podcast';

  @override
  String get addToMyCollections => 'Add to My Collections';

  @override
  String get communityCollectionSignInRequiredTitle =>
      'Sign in to add collections';

  @override
  String get communityCollectionSignInRequiredMessage =>
      'Sign in to add shared collections to My Collections and sync new files.';

  @override
  String get favoriteSignInRequiredTitle => 'Sign in to save favorites';

  @override
  String get favoriteSignInRequiredMessage =>
      'Favorites sync to your account. Sign in to save them.';

  @override
  String get goLearn => 'Start Practicing';

  @override
  String get communityCollectionAdded => 'Added';

  @override
  String get removeCollection => 'Remove';

  @override
  String get enrollSucceeded => 'Added to My Collections';

  @override
  String get enrollFailed =>
      'Failed to add, please check your network and retry';

  @override
  String removeCollectionConfirmTitle(String name) {
    return 'Remove \"$name\"?';
  }

  @override
  String get deleteLearningDataHint =>
      'Learning records and saved sentences and vocabulary will also be deleted. This cannot be undone.';

  @override
  String get communityCollectionDeprecated =>
      'This collection has been removed. You can still use the local copy.';

  @override
  String get communityCollectionRefreshFailed =>
      'Sync failed. Pull down to retry.';

  @override
  String get communityFileUnavailable =>
      'This file was removed from the shared collection';

  @override
  String communityFilesRemoved(int count) {
    return '$count files were removed from shared collections';
  }

  @override
  String get downloadCancel => 'Cancel Download';

  @override
  String downloadFailed(String name) {
    return '$name download failed, please retry';
  }

  @override
  String get updateCommunitySubtitle => 'Update Subtitles';

  @override
  String get communitySubtitleUpdated => 'Subtitles updated';

  @override
  String get communitySubtitleUpdateFailed =>
      'Subtitles update failed, please retry';

  @override
  String get downloadLoading => 'Loading';

  @override
  String get backgroundDownloadRunningTitle => 'Downloading';

  @override
  String get backgroundDownloadCompleteTitle => 'Download complete';

  @override
  String get backgroundDownloadFailedTitle => 'Download failed';

  @override
  String get onboardingBack => 'Back';

  @override
  String get onboardingContinue => 'Continue';

  @override
  String get onboardingExamPrompt =>
      'Which exam are you currently preparing for?';

  @override
  String get onboardingExamGaokao => 'China\'s Gaokao';

  @override
  String get onboardingExamCet => 'CET-4 / CET-6';

  @override
  String get onboardingExamTem => 'TEM-4 / TEM-8';

  @override
  String get onboardingExamIelts => 'IELTS';

  @override
  String get onboardingExamToefl => 'TOEFL';

  @override
  String get onboardingExamOther => 'Other';

  @override
  String get onboardingSummaryEyebrow => 'Did you know?';

  @override
  String get onboardingSummaryHeadline =>
      'Improving listening & speaking\nisn\'t about practicing with more materials,\nit\'s about practicing more thoroughly.';

  @override
  String get onboardingSummaryPoint1 =>
      'Practice with audio that matches your level';

  @override
  String get onboardingSummaryPoint2 =>
      'Understand what you hear in chunks and master vocabulary in context.';

  @override
  String get onboardingSummaryPoint3 =>
      'Develop a natural feel for English through extensive close listening and repetition.';

  @override
  String get onboardingSummaryPoint4 =>
      'Practice speaking through retelling, and turn what you hear into what you can say.';

  @override
  String get onboardingStart => 'Start Practicing';

  @override
  String get onboardingQ1Prompt =>
      'What\'s your main goal for improving your listening and speaking?';

  @override
  String get onboardingQ1OptionExam => 'For an exam';

  @override
  String get onboardingQ1OptionDaily => 'Daily conversation';

  @override
  String get onboardingQ1OptionWork => 'Work';

  @override
  String get onboardingQ1OptionTravel => 'Travel abroad';

  @override
  String get onboardingQ1OptionContent => 'Videos and podcasts';

  @override
  String get onboardingQ1OptionOther => 'Other';

  @override
  String get onboardingQ2Prompt => 'How long do you plan to practice each day?';

  @override
  String get onboardingQ2Option5 => 'About 5 minutes';

  @override
  String get onboardingQ2Option10 => 'About 10 minutes';

  @override
  String get onboardingQ2Option20 => 'About 20 minutes';

  @override
  String get onboardingQ2Option30 => '30+ minutes';

  @override
  String get onboardingQ3Prompt => 'How did you hear about us?';

  @override
  String get onboardingQ3OptionAppStore => 'App Store';

  @override
  String get onboardingQ3OptionYoutube => 'YouTube';

  @override
  String get onboardingQ3OptionReddit => 'Reddit';

  @override
  String get onboardingQ3OptionXTwitter => 'X / Twitter';

  @override
  String get onboardingQ3OptionXiaohongshu => 'Xiaohongshu';

  @override
  String get onboardingQ3OptionWechat => 'WeChat';

  @override
  String get onboardingQ3OptionBilibili => 'Bilibili';

  @override
  String get onboardingQ3OptionGithub => 'GitHub';

  @override
  String get onboardingQ3OptionFriend => 'Friends';

  @override
  String get onboardingQ3OptionOther => 'Other';

  @override
  String get onboardingQ3OptionShortVideo => 'Short videos';

  @override
  String get onboardingQ3OptionSearchEngine => 'Search engine';

  @override
  String get onboardingQ3OptionAiAssistant => 'AI Assistant';

  @override
  String get onboardingQ3OptionTeacherSchool => 'Teacher or school';

  @override
  String get onboardingQ3OtherHint => 'Optional: where did you hear about us?';

  @override
  String get onboardingPermissionsHint =>
      'To ensure the best experience, we\'ll request these permissions';

  @override
  String get onboardingPermissionsNotification => 'Notifications';

  @override
  String get onboardingPermissionsMicrophone => 'Microphone';

  @override
  String get playbackSection => 'Playback';

  @override
  String get learningSection => 'Learning';

  @override
  String get learningSettings => 'Learning Settings';

  @override
  String get dailyGoalSetting => 'Daily study goal';

  @override
  String get dailyGoalSettingSubtitle => 'How long you plan to study each day';

  @override
  String dailyGoalMinutesValue(int minutes) {
    return '$minutes min';
  }

  @override
  String get activityDayCheckedInSemantics => ', daily goal completed';

  @override
  String get dailyGoalTodayTitle => 'Today\'s goal';

  @override
  String dailyGoalStudiedLabel(int minutes) {
    return '$minutes min studied';
  }

  @override
  String dailyGoalTargetLabel(int minutes) {
    return 'Goal $minutes min';
  }

  @override
  String get dailyGoalTodayCheckedIn => 'Checked in today';

  @override
  String get monthlyCheckInDays => 'Check-in days';

  @override
  String get activityLegendCheckedIn => 'Daily goal completed';

  @override
  String get dailyGoalAchievedTitle => 'Daily goal achieved!';

  @override
  String dailyGoalCompletedToast(int minutes) {
    return 'Today\'s $minutes-minute study goal is complete!';
  }

  @override
  String get showRecommendationToggle => 'Show recommendation card';

  @override
  String get showRecommendationSubtitle =>
      'Show the \"Recommended for you\" card on the Study page';

  @override
  String get hideRecommendationTooltip => 'Hide recommendation';

  @override
  String get hideRecommendationTitle => 'Hide recommendation card?';

  @override
  String get hideRecommendationMessage =>
      'The Study page will stop showing recommendations. To bring it back, turn it on again in Profile › Display Settings.';

  @override
  String get showWeeklyChartToggle => 'Show weekly study chart';

  @override
  String get showWeeklyChartSubtitle =>
      'Show the weekly study time chart on the Study page';

  @override
  String get showPlaybackSpeedButtonToggle => 'Show playback speed button';

  @override
  String get showPlaybackSpeedButtonSubtitle =>
      'Show the playback speed button in the playback controls of learning tasks.';

  @override
  String get playbackSpeedDragHint => 'Slide up or down · release to apply';

  @override
  String get hideWeeklyChartTooltip => 'Hide weekly chart';

  @override
  String get hideWeeklyChartTitle => 'Hide weekly study chart?';

  @override
  String get hideWeeklyChartMessage =>
      'The Study page will stop showing the weekly study chart. To bring it back, turn it on again in Profile › Display Settings.';

  @override
  String get speakingPracticeSection => 'Speaking practice';

  @override
  String get autoSkipRetellToggle => 'Auto-skip retelling practice';

  @override
  String get autoSkipRetellSubtitle =>
      'Auto-skip retelling tasks in your learning plan';

  @override
  String get autoShowAiExplanationToggle => 'Auto-show AI explanation';

  @override
  String get autoShowAiExplanationSubtitle =>
      'Automatically show selected AI help when you enter sentence explanations';

  @override
  String get autoShowAiAnalysisToggle => 'AI Analysis';

  @override
  String get autoShowAiTranslationToggle => 'AI Translation';

  @override
  String get autoShowAiSenseGroupsToggle => 'AI Chunking';

  @override
  String get autoPlayRetellRecordingToggle => 'Auto-play retelling recording';

  @override
  String get autoPlayRetellRecordingSubtitle =>
      'After each retelling, automatically play your recording for pronunciation review';

  @override
  String get autoPlayListenAndRepeatRecordingToggle =>
      'Auto-play shadowing recording';

  @override
  String get autoPlayListenAndRepeatRecordingSubtitle =>
      'After you repeat a sentence, automatically play your recording for pronunciation review';

  @override
  String get autoSaveOnUnclearToggle => 'Auto-save when marked Unclear';

  @override
  String get autoSaveOnUnclearSubtitle =>
      'When on, tapping \"Unclear\" in intensive listening saves the sentence';

  @override
  String get unclearAutoSaveDialogTitle => 'Auto-save unclear sentences';

  @override
  String get unclearAutoSaveDialogMessage =>
      'When you tap \"Unclear\", the sentence is saved automatically so you can review it later.';

  @override
  String get unclearAutoSaveSwitchOn => 'On';

  @override
  String get unclearAutoSaveSwitchOff => 'Off';

  @override
  String get unclearAutoSaveDialogHint =>
      'You can change this anytime in Me → Learning Settings.';

  @override
  String get unclearAutoSaveDialogConfirm => 'Got it';

  @override
  String get retellSkip => 'Skip';

  @override
  String get retellSkippedSuffix => 'Skipped';

  @override
  String get skipSilenceTitle => 'Auto-skip Silence';

  @override
  String get skipSilenceDescription => 'Skip long silences between sentences';

  @override
  String get playGapTitle => 'Play Gaps Between Sentences';

  @override
  String get playGapDescription =>
      'Play the picture and sound between sentences so the video does not jump';

  @override
  String get playGapVideoTitle => 'Video materials';

  @override
  String get playGapAudioTitle => 'Audio materials';

  @override
  String get skipSilenceTakenOverByPlayGap =>
      'Replaced by gap playback for video and audio, so silence is not skipped';

  @override
  String get wordHighlightTitle => 'Highlight Words During Playback';

  @override
  String get wordHighlightDescription =>
      'Highlight each word as it is spoken in the original audio';

  @override
  String get resumeFromSentenceStartTitle => 'Replay from Sentence Start';

  @override
  String get resumeFromSentenceStartEnabledDescription =>
      'When replaying the current sentence, playback will start from its beginning';

  @override
  String get resumeFromSentenceStartDisabledDescription =>
      'When replaying the current sentence, playback will resume from where you paused';

  @override
  String get silenceThreshold => 'Silence Threshold';

  @override
  String silenceThresholdValue(int seconds) {
    return '${seconds}s';
  }

  @override
  String silenceSkipped(int seconds) {
    return 'Skipped ${seconds}s of silence';
  }

  @override
  String get speechPermDialogTitleRequest => 'Permissions Required';

  @override
  String get speechPermDialogTitleDenied => 'Permissions Denied';

  @override
  String get speechPermDialogTitleRestricted => 'Device Restricted';

  @override
  String get speechPermItemMic => 'Microphone';

  @override
  String get speechPermItemMicDesc =>
      'Record your speech for pronunciation evaluation';

  @override
  String get speechPermStatusPending => 'Not granted';

  @override
  String get speechPermStatusDenied => 'Denied';

  @override
  String get speechPermDeniedHint =>
      'You once denied access. Please enable it in System Settings.';

  @override
  String get speechPermRestrictedHint =>
      'Recording is restricted on this device by parental controls or MDM.';

  @override
  String get speechPermActionGrant => 'Grant';

  @override
  String get speechPermActionOpenSettings => 'Open Settings';

  @override
  String get speechPermUnsupportedToast =>
      'Recording is not supported on this platform';

  @override
  String get authSignInTitle => 'Sign in to Echo Loop';

  @override
  String get authBrowserSignInPending => 'Finish signing in with your browser';

  @override
  String get authContinueWithEmail => 'Continue with Email Code';

  @override
  String get authContinueWithApple => 'Continue with Apple';

  @override
  String get authContinueWithGoogle => 'Continue with Google';

  @override
  String get authGoogleUnavailable =>
      'Google sign-in is unavailable on this device. Use an email code instead.';

  @override
  String get authGoogleServicesOutdated =>
      'Google services are outdated. Please update and try again.';

  @override
  String get authEmailOtpDescription =>
      'Enter your email and we will send a one-time code.';

  @override
  String get authEmailOtpAutoCreateHint =>
      'First-time use will create your account automatically.';

  @override
  String get authEmailLabel => 'Email';

  @override
  String get authOtpLabel => '6-digit code';

  @override
  String get authOtpRequired => 'Enter the 6-digit code';

  @override
  String get authOtpInvalid => 'Enter a valid 6-digit code';

  @override
  String get authOtpIncorrectOrExpired =>
      'Verification code is incorrect or expired.';

  @override
  String get authOtpHelpText => 'Check spam if you do not see the email.';

  @override
  String get authSendOtpButton => 'Send Code';

  @override
  String get authSendingOtp => 'Sending code';

  @override
  String get authVerifyOtpButton => 'Continue';

  @override
  String get authVerifyingOtp => 'Verifying';

  @override
  String get authResendOtpButton => 'Resend code';

  @override
  String authResendOtpCountdown(int seconds) {
    return '${seconds}s until resend';
  }

  @override
  String get authOtpResent => 'A new code has been sent.';

  @override
  String get authPasswordLabel => 'Password';

  @override
  String get authSignInButton => 'Sign In';

  @override
  String get authSigningIn => 'Signing in';

  @override
  String get authCheckEmailTitle => 'Check your email';

  @override
  String authCheckEmailMessage(String email) {
    return 'We sent a 6-digit code to $email.';
  }

  @override
  String get authEmailRequired => 'Enter your email';

  @override
  String get authEmailInvalid => 'Enter a valid email';

  @override
  String get authPasswordRequired => 'Enter your password';

  @override
  String get authPasswordTooShort => 'Password must be at least 6 characters';

  @override
  String get authUnavailable => 'Authentication is not configured yet.';

  @override
  String get authUnknownError => 'Something went wrong. Try again.';

  @override
  String get authTermsAgreementPrefix => 'I have read and agree to the';

  @override
  String get authTermsContinuationPrefix => 'By continuing, you agree to the';

  @override
  String get authTermsJoiner => ' and ';

  @override
  String get authTermsOfService => 'Terms of Service';

  @override
  String get authPrivacyPolicy => 'Privacy Policy';

  @override
  String get authSignedInStatus => 'Signed in';

  @override
  String get authSignedOutStatus => 'Signed out';

  @override
  String get authSignedInWithApple => 'Signed in with Apple';

  @override
  String get authSignedInWithGoogle => 'Signed in with Google';

  @override
  String get authAppleAccount => 'Apple account';

  @override
  String get authEmailUnavailable => 'Email unavailable';

  @override
  String get authGoogleAccount => 'Google account';

  @override
  String get authSignOut => 'Sign Out';

  @override
  String get editSubtitles => 'Edit subtitles';

  @override
  String get mergeWithNextSentence => 'Merge with next';

  @override
  String get deleteSentence => 'Delete sentence';

  @override
  String get playSentence => 'Play sentence';

  @override
  String get stopPlayback => 'Stop playback';

  @override
  String get editWord => 'Edit word';

  @override
  String get splitSentenceHere => 'Split sentence here';

  @override
  String get wordEditAction => 'Edit';

  @override
  String get wordSplitBeforeAction => 'Split';

  @override
  String get redo => 'Redo';

  @override
  String get mergeWithPreviousSentence => 'Merge with previous';

  @override
  String get subtitleEditSentenceText => 'Edit text';

  @override
  String get subtitleInsertSentenceAbove => 'Insert sentence above';

  @override
  String get subtitleInsertSentenceBelow => 'Insert sentence below';

  @override
  String get subtitleInsertSentenceNoGap =>
      'No gap here. Drag boundaries to make room first.';

  @override
  String get subtitleAddSentenceHere => 'Add sentence';

  @override
  String get subtitleNewSentenceHint => 'Type the new sentence';

  @override
  String get subtitleTextEditHint => 'Enter to save · Esc to cancel';

  @override
  String get subtitleSplitAtCursor => 'Split at cursor';

  @override
  String get insertWordBefore => 'Insert word before';

  @override
  String get insertWordAfter => 'Insert word after';

  @override
  String get deleteWord => 'Delete word';

  @override
  String get subtitleNewWordHint => 'New word';

  @override
  String get subtitleEditsSaved => 'Subtitle changes saved.';

  @override
  String get discardSubtitleEditsTitle => 'Discard changes?';

  @override
  String get discardSubtitleEditsMessage =>
      'Your subtitle changes have not been saved.';

  @override
  String get discard => 'Discard';

  @override
  String get importAudio => 'Import Media';

  @override
  String get importAudioFromFile => 'Import from Files';

  @override
  String get importVideoFromGallery => 'Import from Gallery';

  @override
  String get selectVideo => 'Select Video';

  @override
  String get pickVideoFailed =>
      'Could not read the video. Check photo library access and try again.';

  @override
  String get importAudioFromCloudDrive => 'Import from Cloud Drive';

  @override
  String get cloudBadge => 'Cloud';

  @override
  String get cloudConnectHint =>
      'Choose a folder to create a collection. New audio and video appear automatically. Files download only when you tap them.';

  @override
  String get cloudCreate => 'Create from Cloud Drive';

  @override
  String get cloudSubscribe => 'Subscribe to this folder';

  @override
  String get cloudRefreshHint => 'Double-click the title to refresh';

  @override
  String get cloudEmpty => 'No audio or video in this folder yet';

  @override
  String get cloudError => 'Could not read the cloud folder. Try again later.';

  @override
  String get cloudConnected => 'Connected';

  @override
  String get cloudDisconnected => 'Disconnected';

  @override
  String get cloudBoundAccount => 'Linked account';

  @override
  String get cloudLoginHint =>
      'Sign in to Baidu Netdisk with the account below. A different account cannot replace it.';

  @override
  String get cloudDisconnectHint =>
      'All Baidu Netdisk collections on this device will stop syncing. Downloaded files will stay on this device.';

  @override
  String get cloudDisconnectFailed => 'Could not disconnect. Try again.';

  @override
  String get cloudWrongLogin =>
      'Wrong account. Sign in with the account below.';

  @override
  String get cloudReconnect =>
      'Connect the Baidu Netdisk account used to create this collection.';

  @override
  String get cloudNetwork =>
      'Could not connect to the drive. Check your network and retry.';

  @override
  String get cloudMissingFolder =>
      'Folder not found. Check whether it was moved or deleted.';

  @override
  String get cloudRateLimited => 'Too many requests. Try again later.';

  @override
  String get cloudAccountChanged =>
      'Switch back to the account used to create this collection.';

  @override
  String get cloudAuthFailed =>
      'Authorization incomplete. Reconnect Baidu Netdisk.';

  @override
  String get removeCloudCollectionHint =>
      'Learning records and saved sentences and vocabulary will also be deleted. This cannot be undone. Files in your cloud drive won\'t be affected.';

  @override
  String get baiduNetdisk => 'Baidu Netdisk';

  @override
  String get baiduNetdiskAllFiles => 'All Files';

  @override
  String get baiduNetdiskWaitingAuthorization =>
      'Waiting for Baidu authorization...';

  @override
  String get baiduNetdiskLoadingFiles => 'Loading Baidu Netdisk files...';

  @override
  String get baiduNetdiskImportFailed => 'Baidu Netdisk import failed.';

  @override
  String get baiduNetdiskConnectTitle => 'Connect Baidu Netdisk';

  @override
  String get baiduNetdiskConnectDescription =>
      'Authorize Echo Loop to browse your Baidu Netdisk and import selected media files.';

  @override
  String get baiduNetdiskConnectAction => 'Connect Baidu Netdisk';

  @override
  String get baiduNetdiskSelectAllAction => 'Select';

  @override
  String get baiduNetdiskClearSelectionAction => 'Clear';

  @override
  String get baiduNetdiskAccountTooltip => 'Baidu Netdisk account';

  @override
  String get baiduNetdiskAccountTitle => 'Baidu Netdisk account';

  @override
  String get baiduNetdiskUsername => 'Baidu username';

  @override
  String get baiduNetdiskNetdiskName => 'Netdisk nickname';

  @override
  String get baiduNetdiskMembership => 'Membership';

  @override
  String get baiduNetdiskUnavailable => 'Not provided';

  @override
  String get baiduNetdiskDisconnect => 'Disconnect Baidu Netdisk';

  @override
  String get importAudioShort => 'Import';

  @override
  String get cancelImport => 'Cancel Import';

  @override
  String get cancelingImport => 'Canceling Import…';

  @override
  String importAudioAndSubtitleCount(int audioCount, int subtitleCount) {
    String _temp0 = intl.Intl.pluralLogic(
      audioCount,
      locale: localeName,
      other: '$audioCount items',
      one: '1 item',
      zero: '',
    );
    String _temp1 = intl.Intl.pluralLogic(
      subtitleCount,
      locale: localeName,
      other: ', $subtitleCount subtitles',
      one: ', 1 subtitle',
      zero: '',
    );
    return 'Import ($_temp0$_temp1)';
  }

  @override
  String get audioUrlUnsupported => 'This link is not a supported audio format';

  @override
  String get audioDownloadFailed => 'Failed to download audio';

  @override
  String get audioDownloadInProgress => 'Downloading';

  @override
  String get audioQueued => 'Queued';

  @override
  String get audioNotDownloaded => 'Not downloaded';

  @override
  String get audioDownloading => 'Downloading';

  @override
  String get baiduImportedToLibrary => 'Imported to library';

  @override
  String baiduImportedToCollections(String names) {
    return 'Imported to: $names';
  }

  @override
  String get baiduImportDuplicate => 'Already exists';

  @override
  String get baiduSubtitleUnmatched => 'No matching audio file';

  @override
  String get baiduDisconnectActiveTitle => 'Imports in progress';

  @override
  String baiduDisconnectActiveMessage(int count) {
    return '$count file(s) are downloading or queued. Disconnecting will cancel them.';
  }

  @override
  String get mediaQueued => 'Queued...';

  @override
  String get mediaNotDownloadedTapToDownload =>
      'Not downloaded yet. Tap here to download.';

  @override
  String get mediaFailedTapToRetry => 'Download failed. Tap here to retry.';

  @override
  String get audioImportComplete => 'Import complete';

  @override
  String get audioImportCanceled => 'Audio import canceled';

  @override
  String get cancelDownload => 'Cancel Download';

  @override
  String get subscribePodcast => 'Subscribe Podcast';

  @override
  String get podcastUrlLabel => 'Apple Podcasts or RSS URL';

  @override
  String get podcastUrlHint =>
      'https://podcasts.apple.com/... or https://…/feed.xml';

  @override
  String get podcastSearchHint => 'Search podcasts or paste a link';

  @override
  String get podcastSearchEmpty => 'No podcasts found';

  @override
  String get podcastSearchFailed => 'Search failed, please try again';

  @override
  String get podcastSubscribeThisLink => 'Subscribe to this link';

  @override
  String get podcastSubscribing => 'Fetching podcast feed…';

  @override
  String podcastSubscribeFailed(String error) {
    return 'Failed to subscribe: $error';
  }

  @override
  String podcastRefreshFailed(String error) {
    return 'Failed to refresh: $error';
  }

  @override
  String podcastAlreadySubscribed(String name) {
    return 'Already subscribed — see Collection \"$name\"';
  }

  @override
  String get podcastRefreshFeed => 'Refresh Feed';

  @override
  String get podcastFeedInfo => 'Feed Info';

  @override
  String get podcastDetails => 'Details';

  @override
  String get podcastEpisodeMeta => 'Episode Info';

  @override
  String get podcastShowMore => 'More';

  @override
  String get podcastShowLess => 'Less';

  @override
  String get podcastTitle => 'Title';

  @override
  String get podcastAuthor => 'Author';

  @override
  String get podcastFeedUrl => 'RSS URL';

  @override
  String get podcastAppleLink => 'Apple Podcasts';

  @override
  String get podcastOriginalLink => 'Link';

  @override
  String get podcastAudioType => 'Audio Type';

  @override
  String get podcastOpenLinkFailed => 'Could not open link';

  @override
  String podcastLastRefreshed(String time) {
    return 'Last refreshed: $time';
  }

  @override
  String get podcastEpisodeGuid => 'GUID';

  @override
  String get podcastEnclosureUrl => 'Audio URL';

  @override
  String get soundEffects => 'Sound Effects';

  @override
  String get soundSettings => 'Sound';

  @override
  String get edgeTtsUnavailableTitle => 'Edge Online Voice unavailable';

  @override
  String get edgeTtsUnavailableNetworkMessage =>
      'You\'re offline. Edge Online Voice needs an internet connection. Check your network and try again, or choose another speech engine in Settings.';

  @override
  String get edgeTtsUnavailableServiceMessage =>
      'Edge Online Voice is temporarily unavailable. You can choose another speech engine in Settings.';

  @override
  String get edgeTtsUnavailableDismiss => 'OK';

  @override
  String asrDownloadedModelsDesc(String size) {
    return 'Not in use · $size';
  }

  @override
  String get dictionarySettings => 'Dictionary Settings';

  @override
  String get dictionaryDefault => 'Default Dictionary';

  @override
  String get dictionaryDefaultDescription =>
      'Dictionary shown by default when looking up a word';

  @override
  String get dictionarySources => 'Dictionary Sources';

  @override
  String get dictionarySourcesDescription =>
      'Disabled dictionaries won\'t appear in the lookup switcher';

  @override
  String get dictionaryAutoSpeakOnLookup => 'Auto-play Pronunciation';

  @override
  String get dictionaryAutoShowAiOnLookup => 'Auto-show AI Lookup';

  @override
  String get lookupSettingsTitle => 'Lookup Settings';

  @override
  String get lookupSettingsTooltip => 'Lookup settings';

  @override
  String get lookupAutoSpeak => 'Auto-play pronunciation';

  @override
  String get lookupSearchHint => 'Enter an English word or phrase';

  @override
  String get lookupRecentTitle => 'Recent';

  @override
  String get lookupClearHistory => 'Clear';

  @override
  String get lookupClearHistoryConfirm => 'Clear all lookup history?';

  @override
  String get lookupHistoryEmpty => 'Words you look up will appear here';

  @override
  String get lookupWordlistUnavailable =>
      'Word list unavailable. You can still look up words directly.';

  @override
  String get dictionaryAdFilterTitle => 'Block ads in web dictionaries';

  @override
  String get dictSourceLocal => 'Basic Dictionary';

  @override
  String get dictSourceAi => 'AI Dictionary';

  @override
  String get dictSourceAlwaysOn => 'Always on';

  @override
  String dictSourceCannotDisable(String name) {
    return '$name is a base source and can\'t be disabled';
  }

  @override
  String get dictDefaultBadge => 'Default';

  @override
  String dictSwitcherSemantics(String name) {
    return 'Switch dictionary, currently $name';
  }

  @override
  String get dictCambridgeOpenInBrowser => 'Open in browser';

  @override
  String get aiNoAnalysis => 'No AI analysis available';

  @override
  String get aiSignInRequired => 'Sign in to use the AI dictionary';

  @override
  String get dictPhraseTooLong =>
      'The selected text is too long to look up. Try a shorter selection.';

  @override
  String get dictAiSynonyms => 'Synonyms';

  @override
  String get dictAiAntonyms => 'Antonyms';

  @override
  String get dictAiExpressions => 'collocation ';

  @override
  String get dictAiWordFamily => 'Word Family';

  @override
  String get dictAiForms => 'Word Forms';

  @override
  String get dictAiEtymology => 'Etymology';

  @override
  String get dictAiTips => 'Learning Tips';

  @override
  String get dictAiMultiKeyPoints => 'Study Notes';

  @override
  String get dictAiMultiMeanings => 'Meanings & Examples';

  @override
  String get dictAiMultiNaturalness => 'Correction';

  @override
  String get dictAiMultiPronunciationTips => 'Pronunciation';

  @override
  String get dictAiMultiSimilarExpressions => 'Similar Expressions';

  @override
  String get dictAiMultiBackground => 'Background Knowledge';

  @override
  String get chatOpenTooltip => 'Ask AI';

  @override
  String get chatSentenceTitle => 'AI Tutor';

  @override
  String get chatInputPlaceholder => 'Ask anything…';

  @override
  String get chatSend => 'Send';

  @override
  String get chatStop => 'Stop';

  @override
  String get chatClear => 'Clear chat';

  @override
  String get chatNewChat => 'New chat';

  @override
  String get chatRegenerate => 'Regenerate';

  @override
  String get chatEdit => 'Edit';

  @override
  String get chatEditTitle => 'Edit message';

  @override
  String get chatCopy => 'Copy';

  @override
  String get chatCopied => 'Copied';

  @override
  String chatContextLabel(String summary) {
    return 'Discussing: $summary';
  }

  @override
  String get chatEmptyGreeting => 'Ask me anything about this sentence.';

  @override
  String get chatErrorNetwork => 'Network unavailable. Tap to retry.';

  @override
  String get chatErrorGenerate => 'Generation failed. Tap to retry.';

  @override
  String get chatSignInTitle => 'Sign in required';

  @override
  String get chatSignInMessage => 'Sign in to use the AI Assistant.';

  @override
  String get chatScrollToBottom => 'Scroll to bottom';

  @override
  String get chatThinking => 'Thinking…';

  @override
  String get chatFollowUp => 'Ask AI';

  @override
  String get chatFollowUpExplain => 'Explain';

  @override
  String get chatFollowUpTranslate => 'Translate';

  @override
  String get chatFollowUpExample => 'Example';

  @override
  String get chatFollowUpInstruction =>
      'Answer the question based strictly on the quoted text below.';

  @override
  String get chatQuoteRemove => 'Remove quote';

  @override
  String get retellAiReviewTooltip => 'AI review';

  @override
  String get retellAiReviewTitle => 'AI Retell Review';

  @override
  String get retellAiReviewKeyPoints => 'Key point coverage';

  @override
  String get retellAiReviewLabelOriginal => 'Original';

  @override
  String get retellAiReviewLabelYouSaid => 'You said';

  @override
  String get retellAiReviewLabelTip => 'Tip';

  @override
  String get retellAiReviewSuggestion => 'Suggestion';

  @override
  String get retellAiReviewStatusCovered => 'Covered';

  @override
  String get retellAiReviewStatusPartial => 'Partial';

  @override
  String get retellAiReviewStatusMissed => 'Missed';

  @override
  String get retellAiReviewStatusDistorted => 'Distorted';

  @override
  String get retellAiReviewStatusAdded => 'Added';

  @override
  String get retellAiReviewCorrections => 'Expression corrections';

  @override
  String get retellAiReviewCorrectionTypeGrammar => 'Grammar';

  @override
  String get retellAiReviewCorrectionTypeWordChoice => 'Word choice';

  @override
  String get retellAiReviewCorrectionTypeRedundancy => 'Wordy';

  @override
  String get retellAiReviewCorrectionTypePhrasing => 'Phrasing';

  @override
  String get retellAiReviewCorrectionTypeCohesion => 'Cohesion';

  @override
  String get retellAiReviewEvaluating => 'Evaluating…';

  @override
  String get retellAiReviewGenerating => 'Generating…';

  @override
  String get retellAiReviewRetry => 'Retry';

  @override
  String get retellAiReviewError =>
      'The AI review could not be completed. Please try again.';

  @override
  String get retellAiReviewAudioPreparationError =>
      'Couldn\'t prepare the recording for AI review.';

  @override
  String get retellAiReviewAudioTooLarge =>
      'The prepared recording exceeds the 2 MB limit.';

  @override
  String get retellAiReviewSignInRequiredTitle =>
      'Sign in to use AI retell review';

  @override
  String get retellAiReviewSignInRequiredMessage =>
      'AI retell review uses the cloud AI service. Sign in to get feedback on your retelling.';

  @override
  String get retellAiReviewPlayRecording => 'Play recording';

  @override
  String get retellAiReviewStopRecording => 'Stop recording';

  @override
  String get videoHideTrack => 'Hide video';

  @override
  String get mediaShowVisualTrack => 'Show video';

  @override
  String get mediaEnterFullscreen => 'Fullscreen';

  @override
  String get mediaExitFullscreen => 'Exit fullscreen';

  @override
  String get mediaHideVideoSubtitles => 'Hide video subtitles';

  @override
  String get mediaShowVideoSubtitles => 'Show video subtitles';

  @override
  String get mediaShowSubtitleMask => 'Cover on-screen subtitles';

  @override
  String get mediaHideSubtitleMask => 'Remove subtitle cover';

  @override
  String get mediaSubtitleMaskLabel =>
      'Subtitle cover. Drag to move, pinch or drag an edge handle to resize';

  @override
  String get videoLoopWhole => 'Loop all';

  @override
  String get videoLoopSentence => 'Sentence loop';

  @override
  String get videoLoading => 'Loading video…';

  @override
  String get videoLoadFailed => 'Failed to load video';

  @override
  String get videoNoTranscript => 'No transcript';

  @override
  String get videoRetry => 'Retry';

  @override
  String get pronunciationPlay => 'Play pronunciation';

  @override
  String get audioDetailTitle => 'File details';

  @override
  String get audioDetailDescription => 'Description';

  @override
  String get communityTagFilterTitle => 'Filter by tag';

  @override
  String get audioDetailKeyVocabulary => 'Key vocabulary';

  @override
  String get audioDetailNoDescription => 'No description yet';

  @override
  String learningPlanFromCollection(String collections) {
    return 'From $collections';
  }

  @override
  String get profileNickname => 'Nickname';

  @override
  String get profileNicknameHint => '1–30 characters';

  @override
  String get profileNicknameEmpty => 'Nickname can\'t be empty';

  @override
  String get profileNicknameTooLong => 'Nickname can be up to 30 characters';

  @override
  String get profileNicknameInvalid =>
      'Nickname can\'t contain line breaks or control characters';

  @override
  String get profileSection => 'Profile';

  @override
  String get signInSection => 'Sign-in';

  @override
  String get profileAvatar => 'Avatar';

  @override
  String get profileChangeAvatar => 'Change avatar';

  @override
  String get profileRemoveAvatar => 'Remove avatar';

  @override
  String get profileCropTitle => 'Crop avatar';

  @override
  String get profileSaveFailed =>
      'Couldn\'t save your profile. Please try again.';

  @override
  String get profileImageUnsupported =>
      'This image can\'t be used. Try a JPEG, PNG or WebP photo.';

  @override
  String get profileLoadFailed => 'Couldn\'t load your profile. Tap to retry.';

  @override
  String get autoShowDailyShareToggle => 'Auto-show Today’s Moment';

  @override
  String get autoShowDailyShareSubtitle =>
      'Automatically show your card when returning to Study after reaching your daily goal';

  @override
  String get shareCardTitle => 'Today’s Moment';

  @override
  String get shareCardPreparing =>
      'Your card is being prepared. Please try again shortly.';

  @override
  String get shareCardPreparationFailed =>
      'Could not prepare your card. Retrying; please try again shortly.';

  @override
  String get shareCardNoCards =>
      'No share cards are available right now. Please try again later.';

  @override
  String get shareCardNoAlternative => 'No other cards are available.';

  @override
  String get shareCardSave => 'Save';

  @override
  String get shareCardSaveDesktop => 'Save image';

  @override
  String get shareCardShare => 'Share';

  @override
  String get shareCardChange => 'Try another';

  @override
  String get shareCardSaved => 'Image saved';

  @override
  String get shareCardActionFailed =>
      'Could not complete the action. Please try again.';

  @override
  String get shareCardPermissionDenied =>
      'Allow photo access in system settings to save your card.';

  @override
  String get shareCardNotSignedIn => 'Sign in to share your card.';

  @override
  String get favoritesExportMenu => 'Export PDF';

  @override
  String get favoritesExportDialogTitle => 'Export saved items';

  @override
  String favoritesExportSentencesOption(int count) {
    return 'Saved sentences ($count)';
  }

  @override
  String favoritesExportWordsOption(int count) {
    return 'Saved vocabulary ($count)';
  }

  @override
  String get favoritesExportConfirm => 'Export';

  @override
  String get favoritesExportTitle => 'Saved Items';

  @override
  String get favoritesExportSentencesSection => 'Sentences';

  @override
  String get favoritesExportWordsSection => 'Vocabulary';

  @override
  String get favoritesExportUnknownSource => 'Unknown source';

  @override
  String get mediaTrimMenu => 'Trim';

  @override
  String get mediaTrimTitle => 'Trim';

  @override
  String mediaTrimSaveCount(int count) {
    return 'Save ($count)';
  }

  @override
  String get mediaTrimPlay => 'Play (Space)';

  @override
  String get mediaTrimPause => 'Pause (Space)';

  @override
  String get mediaTrimPreviewClip => 'Play clip';

  @override
  String get mediaTrimStopPreview => 'Stop';

  @override
  String get mediaTrimZoomIn => 'Zoom in';

  @override
  String get mediaTrimZoomOut => 'Zoom out';

  @override
  String get mediaTrimZoomFit => 'Show all';

  @override
  String get mediaTrimZoomToClip => 'Zoom to clip';

  @override
  String get mediaTrimHideVideo => 'Hide video';

  @override
  String get mediaTrimShowVideo => 'Show video';

  @override
  String get mediaTrimClips => 'Clips';

  @override
  String get mediaTrimAddClip => 'New clip';

  @override
  String get mediaTrimAddClipTooltip => 'New clip at playhead (N)';

  @override
  String get mediaTrimAutoSplit => 'Auto split';

  @override
  String get mediaTrimEmptyTitle => 'No clips yet';

  @override
  String get mediaTrimEmptyBodySentences =>
      'Tap a sentence to play it and move the playhead there, then tap “New clip”. Drag the ends on the waveform to adjust. “Auto split” cuts everything at once.';

  @override
  String get mediaTrimEmptyBodyFree =>
      'Tap the waveform to move the playhead, then tap “New clip”. “Auto split” cuts everything into equal parts.';

  @override
  String get mediaTrimStart => 'Start';

  @override
  String get mediaTrimEnd => 'End';

  @override
  String get mediaTrimEarlier => 'Earlier';

  @override
  String get mediaTrimLater => 'Later';

  @override
  String get mediaTrimEditTime => 'Enter time';

  @override
  String get mediaTrimRename => 'Rename';

  @override
  String get mediaTrimDelete => 'Delete';

  @override
  String get mediaTrimClipName => 'Clip name';

  @override
  String mediaTrimSentenceCount(int count) {
    return '$count sentences';
  }

  @override
  String get mediaTrimTranscript => 'Transcript';

  @override
  String get mediaTrimTranscriptHint =>
      'Tap a sentence to play it and move the playhead there';

  @override
  String mediaTrimWaveformLoading(int percent) {
    return 'Generating waveform $percent%';
  }

  @override
  String get mediaTrimWaveformFailed => 'Couldn\'t generate the waveform';

  @override
  String get mediaTrimStartTime => 'Start time';

  @override
  String get mediaTrimEndTime => 'End time';

  @override
  String get mediaTrimTimeHint => 'm:ss.mmm, e.g. 1:05.250';

  @override
  String get mediaTrimTimeInvalid => 'Invalid time';

  @override
  String get mediaTrimTimeSnapNote =>
      'The time snaps to the nearest gap between sentences.';

  @override
  String get mediaTrimAutoSplitTitle => 'Auto split';

  @override
  String get mediaTrimAutoSplitTarget => 'Length of each clip';

  @override
  String mediaTrimMinutes(int count) {
    return '$count min';
  }

  @override
  String mediaTrimAutoSplitPreview(int count) {
    return 'Creates $count clips';
  }

  @override
  String get mediaTrimAutoSplitBySentence => 'Cuts only between sentences.';

  @override
  String get mediaTrimAutoSplitEqual => 'Splits into parts of equal length.';

  @override
  String mediaTrimAutoSplitTooShort(int minutes) {
    return 'This item is $minutes min or shorter, so there is nothing to auto split. Tap “New clip” to cut it manually.';
  }

  @override
  String mediaTrimAutoSplitReplace(int count) {
    return 'Replaces the current $count clips.';
  }

  @override
  String get mediaTrimApply => 'Apply';

  @override
  String mediaTrimSaveTitle(int count) {
    return 'Save $count clips';
  }

  @override
  String get mediaTrimSaveTo => 'Save to';

  @override
  String get mediaTrimNewCollection => 'New collection';

  @override
  String get mediaTrimCollectionName => 'Collection name';

  @override
  String mediaTrimDefaultCollectionName(String name) {
    return '$name · Clips';
  }

  @override
  String get mediaTrimNoGapForClip =>
      'Not enough free space for a new clip. Shorten or delete a clip first.';

  @override
  String get mediaTrimSaveLocalOnly =>
      'This item comes from a podcast or shared collection, which is maintained by its source. Clips can only be saved to your own local collections.';

  @override
  String get mediaTrimSaveNote =>
      'The original stays unchanged. Clips are saved together once all of them are ready.';

  @override
  String mediaTrimSaving(int current, int total) {
    return 'Creating clip $current of $total';
  }

  @override
  String get mediaTrimCancelling => 'Cancelling…';

  @override
  String mediaTrimSaved(int count) {
    return 'Saved $count clips';
  }

  @override
  String mediaTrimSavedWithReused(int created, int reused) {
    return 'Saved $created clips. $reused matched existing items and were added to the collection.';
  }

  @override
  String get mediaTrimDiscardTitle => 'Discard these clips?';

  @override
  String get mediaTrimDiscardBody =>
      'Clips that haven\'t been saved will be lost.';

  @override
  String get mediaTrimKeepEditing => 'Keep editing';

  @override
  String get mediaTrimDiscard => 'Discard';

  @override
  String get mediaTrimLoadFailed => 'Couldn\'t open the trim editor';

  @override
  String get mediaTrimFailureSourceMissing =>
      'The media file is missing. Download it first.';

  @override
  String get mediaTrimFailureTranscriptNotReady =>
      'The transcript isn\'t ready yet. Try again later.';

  @override
  String get mediaTrimFailureTranscriptInvalid =>
      'The transcript is invalid. Check it in the subtitle editor first.';

  @override
  String get mediaTrimFailureTranscriptOutOfRange =>
      'Transcript times exceed the media length. Check the transcript first.';

  @override
  String get mediaTrimFailureDuration => 'Couldn\'t read the media length';

  @override
  String get mediaTrimFailureClipTooShort => 'The clip is too short';

  @override
  String get mediaTrimFailureClipOutOfRange => 'The time is outside the media';

  @override
  String get mediaTrimFailureSplitsSentence =>
      'Clips can\'t cut through a sentence';

  @override
  String get mediaTrimFailureNoClips => 'Add a clip first';

  @override
  String get mediaTrimFailureInvalidCollection =>
      'That collection is no longer available. Choose another one.';

  @override
  String get mediaTrimFailureCollectionName => 'Enter a collection name';

  @override
  String get mediaTrimFailureEncode =>
      'Encoding failed. This device may not support the format.';

  @override
  String get mediaTrimFailureOutput =>
      'A clip failed verification. Please try again.';

  @override
  String get mediaTrimFailurePlayback => 'Playback failed';

  @override
  String get mediaTrimFailureCancelled => 'Saving cancelled';

  @override
  String get mediaTrimFailureUnexpected =>
      'Something went wrong. Please try again.';

  @override
  String get audioMenuExport => 'Export';

  @override
  String get audioMenuMoreActions => 'More';

  @override
  String get listenAndRepeatRecognitionQuotaExceeded =>
      'Not enough AI credits. Recording saved.';

  @override
  String get listenAndRepeatRecognitionAuthRequired =>
      'Sign in to use cloud recognition. Recording saved.';

  @override
  String get listenAndRepeatSignInRequiredTitle =>
      'Sign in to use cloud recognition';

  @override
  String get listenAndRepeatSignInRequiredMessage =>
      'Shadowing and retelling scores use cloud recognition. Sign in to get your score.';

  @override
  String get aiQuotaFeatureListenRepeat => 'Cloud recognition';

  @override
  String get userSyncTitle => 'Enable sync';

  @override
  String get userSyncDeferredSetupHint => 'Continue later from Settings.';

  @override
  String get userSyncStartFromSettings => 'Start sync';

  @override
  String get userSyncResetStateTitle => 'Reset sync state';

  @override
  String get userSyncResetStateMessage =>
      'This clears sync progress and pending uploads on this device, keeps local data, and starts sync setup again. Changes that have not reached the cloud will be lost.';

  @override
  String userSyncResetStatePending(int count) {
    return '$count unsent changes will be discarded.';
  }

  @override
  String get userSyncResetStateConfirm => 'Reset';

  @override
  String get userSyncResetStateDone =>
      'Sync state reset. Sync is initializing again.';

  @override
  String get userSyncResetStateFailed =>
      'Could not reset sync state. Check the logs.';

  @override
  String get userSyncScope =>
      'Subscriptions and learning data for shared collections, podcasts, and cloud drive collections sync; local collections do not. Connect the cloud drive on each device to download its files.';

  @override
  String get favoriteSentenceTextPending =>
      'Open and download the material and its subtitles to show this sentence';

  @override
  String get userSyncCloud => 'Use cloud subscriptions';

  @override
  String get userSyncMerge => 'Merge both';

  @override
  String get userSyncLocal => 'Use this device';

  @override
  String get userSyncStart => 'Start syncing';

  @override
  String get userSyncLater => 'Later';

  @override
  String get userSyncFailed =>
      'Sync failed. Retry, or update the app if the protocol is unsupported.';

  @override
  String get userSyncCollectionPending => 'Shared collection (details pending)';

  @override
  String get userSyncSettingsTitle => 'Multi-device sync';

  @override
  String get userSyncSettingsOn => 'On';

  @override
  String get userSyncSettingsOff => 'Off';

  @override
  String get userSyncMasterSwitchTitle => 'Sync across devices';

  @override
  String get userSyncMasterSwitchSubtitle =>
      'Sync data across devices signed in to the same account';

  @override
  String get userSyncMembersOnlySubtitle =>
      'A Plus feature. Upgrade to sync across your devices';

  @override
  String get userSyncMembersOnlyTitle => 'Multi-device sync is a Plus feature';

  @override
  String get userSyncMembersOnlyMessage =>
      'Upgrade to Plus to sync subscriptions, favorites, learning progress, and study time across your devices.';

  @override
  String get userSyncViewMembership => 'See Plus';

  @override
  String get userSyncSignInRequiredTitle => 'Sign in to sync';

  @override
  String get userSyncSignInRequiredMessage =>
      'Multi-device sync requires an account.';

  @override
  String get userSyncMembershipPaused =>
      'Your Plus membership has ended, so sync is paused. It resumes when you renew.';

  @override
  String get userSyncContentSection => 'What to sync';

  @override
  String get userSyncCategoryCollections => 'Subscribed collections';

  @override
  String get userSyncCategoryCollectionsSubtitle =>
      'Shared collections, podcasts, and cloud drive collections';

  @override
  String get userSyncCategoryFavorites => 'Favorites';

  @override
  String get userSyncCategoryFavoritesSubtitle =>
      'Sentences, words, phrases, and their review progress';

  @override
  String get userSyncCategoryLearningProgress => 'Learning progress';

  @override
  String get userSyncCategoryStudyTime => 'Study time';

  @override
  String get userSyncContentFooter =>
      'Audio and saved sentences in local collections are not synced.';

  @override
  String get userSyncStatusSection => 'Status';

  @override
  String get userSyncNeverSynced => 'Not synced yet';

  @override
  String get userSyncNow => 'Sync now';

  @override
  String get userSyncSyncingNow => 'Syncing…';

  @override
  String get userSyncRetrying => 'Sync failed. Retrying automatically.';

  @override
  String get userSyncIdentityHalted =>
      'Sync is paused because this device\'s sync records do not match the cloud. Local data and unsent changes are kept.';

  @override
  String get userSyncSignInExpired =>
      'Your sign-in has expired. Please sign in again.';

  @override
  String get userSyncSignOutPendingMessage =>
      'Some learning data hasn\'t synced to the cloud yet. We recommend syncing before you sign out.';

  @override
  String get userSyncSyncAndSignOut => 'Sync and sign out';

  @override
  String get userSyncSignOutDirectly => 'Sign out anyway';

  @override
  String get userSyncSignOutSyncFailed =>
      'Sync didn\'t finish. Check your connection and try again.';

  @override
  String get authWelcomeBackTitle => 'Welcome back';

  @override
  String get authWelcomeBackSubtitle => 'Sign in to continue learning English';

  @override
  String get authLastSignedInAccount => 'Last signed-in account';

  @override
  String get authContinueSignIn => 'Continue';

  @override
  String get authUseAnotherAccount => 'Use another account';

  @override
  String get authSwitchAccountTitle => 'Sign in with another account';

  @override
  String get authSwitchAccountMessage =>
      'Continuing will clear all learning data on this device. Any data not synced to the cloud will be permanently lost. This action cannot be undone. You can then sign in with another account.';

  @override
  String get authSwitchAccountConfirm => 'Erase and continue';

  @override
  String get authEraseLocalDataFailed =>
      'Couldn\'t erase data on this device. Please try again.';

  @override
  String get authAccountMismatchTitle => 'Switch account';

  @override
  String authAccountMismatchMessage(String account) {
    return 'This account is different from the one you last signed in with ($account). Continuing will erase all learning data on this device and restore it to a fresh install. This cannot be undone.';
  }

  @override
  String get authAccountMismatchConfirm => 'Erase and continue';

  @override
  String get authAccountMismatchCancel => 'Cancel sign-in';

  @override
  String get authResettingLocalData => 'Erasing data on this device…';

  @override
  String get authResetLocalDataDone =>
      'Switched accounts. Data on this device was erased.';

  @override
  String get authResetLocalDataFailed =>
      'Couldn\'t erase data on this device. Signed out of the new account; please try again.';

  @override
  String userSyncLastSynced(String time) {
    return 'Last synced: $time';
  }

  @override
  String get englishLevelTitle => 'English level';

  @override
  String englishLevelRange(String low, String high) {
    return '$low–$high';
  }

  @override
  String get englishLevelCurrent => 'Current level';

  @override
  String get englishLevelNotSet => 'Not set';

  @override
  String get englishLevelNotSetTitle => 'No English level yet';

  @override
  String get englishLevelNotSetHint =>
      'Test your listening level to find material that suits you.';

  @override
  String get englishLevelSourceAssessment => 'From your listening test';

  @override
  String get englishLevelSourceManual => 'Set by you';

  @override
  String get englishLevelSourceSelfAssessment => 'Based on your own estimate';

  @override
  String englishLevelLastAssessed(String date) {
    return 'Last tested: $date';
  }

  @override
  String get englishLevelSetManually => 'Set manually';

  @override
  String get englishLevelManualTitle => 'Choose your level';

  @override
  String get englishLevelManualHint =>
      'Pick the description closest to what you can understand by ear.';

  @override
  String englishLevelUpdated(String level) {
    return 'English level set to $level';
  }

  @override
  String get englishLevelTakeTest => 'Take the test';

  @override
  String get englishLevelPreA1Description =>
      'Can barely understand spoken English';

  @override
  String get englishLevelA1Description =>
      'Can only understand simple words and short sentences';

  @override
  String get englishLevelA2Description =>
      'Can understand slow, simple everyday conversations';

  @override
  String get englishLevelB1Description =>
      'Can understand the main points of familiar topics';

  @override
  String get englishLevelB2Description =>
      'Can understand fairly complex conversations and extended speech';

  @override
  String get englishLevelC1PlusDescription =>
      'Can understand complex and unfamiliar topics, including details and implied meanings';

  @override
  String get levelAssessmentTitle => 'Listening test';

  @override
  String get levelAssessmentStart => 'Start test';

  @override
  String get levelAssessmentDurationShort => '3–5 min';

  @override
  String get levelAssessmentRestart => 'Retake test';

  @override
  String get levelAssessmentSelfRatingTitle => 'First, rate your own listening';

  @override
  String get levelAssessmentSelfRatingHint =>
      'How much spoken English do you usually understand? Pick the closest option.';

  @override
  String get levelAssessmentSelfRatingNext => 'Continue';

  @override
  String get levelAssessmentIntroTitle => 'How the test works';

  @override
  String get levelAssessmentIntroListen => 'Listen without subtitles';

  @override
  String get levelAssessmentIntroListenDetail =>
      'Clips are about 5–20 seconds. You can play each one twice.';

  @override
  String get levelAssessmentIntroAnswer => 'Answer one question';

  @override
  String get levelAssessmentIntroAnswerDetail =>
      'Didn’t understand? Choose “I didn’t catch it” instead of guessing.';

  @override
  String get levelAssessmentIntroTime => 'Takes about 3–5 minutes';

  @override
  String get levelAssessmentExampleLabel => 'Sample question';

  @override
  String get levelAssessmentExampleQuestion =>
      'How is the speaker getting to work today?';

  @override
  String get levelAssessmentExampleOptionWalk => 'On foot';

  @override
  String get levelAssessmentExampleOptionBus => 'By bus';

  @override
  String get levelAssessmentExampleOptionCar => 'By car';

  @override
  String get levelAssessmentRatingUnsure => 'I’m not sure about my level';

  @override
  String get levelAssessmentUsePreA1 => 'Use this level';

  @override
  String get levelAssessmentTestAnyway => 'Take the test anyway';

  @override
  String get levelAssessmentPlay => 'Play audio';

  @override
  String get levelAssessmentPlaying => 'Playing…';

  @override
  String levelAssessmentPlaysLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count plays left',
      one: '1 play left',
    );
    return '$_temp0';
  }

  @override
  String get levelAssessmentPlaysUsed => 'No plays left';

  @override
  String get levelAssessmentPlaybackFailed =>
      'Couldn’t play the audio. Tap to try again; this play wasn’t counted.';

  @override
  String get levelAssessmentListenFirst =>
      'The question appears after you’ve listened once.';

  @override
  String get levelAssessmentUnsure => 'I didn’t catch it';

  @override
  String get levelAssessmentNext => 'Next';

  @override
  String get levelAssessmentLoading => 'Loading question';

  @override
  String get levelAssessmentLoadFailed =>
      'Couldn’t load the question. Check your connection and try again.';

  @override
  String get levelAssessmentViewResult => 'See result';

  @override
  String get levelAssessmentKeepGoing => 'Keep going';

  @override
  String get levelAssessmentOfferTitle => 'Your result is ready';

  @override
  String get levelAssessmentOfferMessage =>
      'Answer a few more questions for a more accurate result.';

  @override
  String get levelAssessmentExitTitle => 'Leave the test?';

  @override
  String get levelAssessmentExitMessage =>
      'The test isn’t finished, so you won’t get a result yet.';

  @override
  String get levelAssessmentExitWithResultMessage =>
      'Your result so far will be saved.';

  @override
  String get levelAssessmentExitResultSaved => 'Test result saved';

  @override
  String get levelAssessmentExitLevelKept =>
      'Test not finished. Your level is unchanged.';

  @override
  String get levelAssessmentExitNotFinished =>
      'Test not finished. Your level isn’t set yet.';

  @override
  String get levelAssessmentResultTitle => 'Your listening level';

  @override
  String get levelAssessmentMoreAccurate =>
      'Answer a few more questions for a more accurate result.';

  @override
  String get levelAssessmentSavedNote =>
      'Saved as your English level. You can change it anytime in Me.';

  @override
  String get levelAssessmentContinue => 'Answer a few more';

  @override
  String get levelAssessmentReminderTitle =>
      'Find your English listening level';

  @override
  String get levelAssessmentReminderMessage =>
      'Listen to a few short clips and answer multiple-choice questions. It takes about 3–5 minutes.';

  @override
  String get guidedLessonTitle => 'Listen closely';

  @override
  String get guidedLessonPreparing =>
      'Finding a sentence worth another listen…';

  @override
  String get guidedLessonOfferTitle => 'Replay a sentence you missed';

  @override
  String get guidedLessonOfferMessage => 'Take 1 minute to understand it fully';

  @override
  String get guidedLessonListenTitle => 'Listen Without Text';

  @override
  String get guidedLessonListenHint =>
      'Try to understand the sentence without reading.';

  @override
  String get guidedLessonShowGroupsTitle => 'Break it into chunks';

  @override
  String get guidedLessonShowGroupsHint =>
      'Tap “Chunks” to split the sentence into short parts.';

  @override
  String get guidedLessonGroupTitle => 'Listen one chunk at a time';

  @override
  String get guidedLessonGroupHint => 'Tap this chunk to hear just that part.';

  @override
  String get guidedLessonPlayGroup => 'Play this chunk';

  @override
  String get guidedLessonGroupNoteUnderstood => 'Got it, continue';

  @override
  String get guidedLessonAnalysisTitle => 'View Analysis';

  @override
  String get guidedLessonAnalysisHint =>
      'Explore key vocabulary, listening challenges, and grammar.';

  @override
  String get guidedLessonUnderstood => 'Got it';

  @override
  String get guidedLessonPlaybackFailed => 'Couldn’t play the audio.';

  @override
  String get guidedLessonContinueWithoutAudio => 'Continue without audio';

  @override
  String get guidedLessonCannotSkip =>
      'Just a few taps left. Finish this sentence first.';

  @override
  String get guidedLessonDoneTitle => 'You’ve cracked this sentence!';

  @override
  String get guidedLessonDoneMessage =>
      'You can work through any long sentence this way.';

  @override
  String get guidedLessonMethodsTitle =>
      'From one sentence to fluent conversation';

  @override
  String get guidedLessonMethodListenTitle => 'Listen closely';

  @override
  String get guidedLessonMethodListenBody =>
      'Break down long sentences and hear every part.';

  @override
  String get guidedLessonMethodSpeakTitle => 'Repeat and retell';

  @override
  String get guidedLessonMethodSpeakBody =>
      'Turn what you understand into what you can say.';

  @override
  String get guidedLessonMethodReviewTitle => 'Spaced review';

  @override
  String get guidedLessonMethodReviewBody =>
      'Review just before you forget, so it sticks.';

  @override
  String get guidedLessonStartJourney => 'Start Your Learning Journey';

  @override
  String get guidedLessonDoneEncouragement =>
      'A little practice each day steadily builds your listening and speaking.';
}
