import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('zh'),
  ];

  /// No description provided for @pushSection.
  ///
  /// In en, this message translates to:
  /// **'Push notifications on this device'**
  String get pushSection;

  /// No description provided for @pushToggle.
  ///
  /// In en, this message translates to:
  /// **'Receive push notifications'**
  String get pushToggle;

  /// No description provided for @pushDescription.
  ///
  /// In en, this message translates to:
  /// **'Allow study reminders and special offers on this device.'**
  String get pushDescription;

  /// No description provided for @pushPending.
  ///
  /// In en, this message translates to:
  /// **'Change pending. Tap to retry.'**
  String get pushPending;

  /// No description provided for @startupLocalDataErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Sorry, something went wrong'**
  String get startupLocalDataErrorTitle;

  /// No description provided for @startupLocalDataErrorMessage.
  ///
  /// In en, this message translates to:
  /// **'Your data couldn\'t load normally. Please retry. If the problem persists, contact us.'**
  String get startupLocalDataErrorMessage;

  /// No description provided for @startupLocalDataContactUs.
  ///
  /// In en, this message translates to:
  /// **'Contact us'**
  String get startupLocalDataContactUs;

  /// No description provided for @startupLocalDataViewLogs.
  ///
  /// In en, this message translates to:
  /// **'View logs'**
  String get startupLocalDataViewLogs;

  /// No description provided for @playbackFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Playback failed'**
  String get playbackFailedTitle;

  /// No description provided for @playbackFailedMessage.
  ///
  /// In en, this message translates to:
  /// **'Please try again later.'**
  String get playbackFailedMessage;

  /// No description provided for @premiumTitle.
  ///
  /// In en, this message translates to:
  /// **'Echo Loop Premium'**
  String get premiumTitle;

  /// No description provided for @premiumTagline.
  ///
  /// In en, this message translates to:
  /// **'Enjoy AI. Learn worry-free.'**
  String get premiumTagline;

  /// No description provided for @premiumFairUseNote.
  ///
  /// In en, this message translates to:
  /// **'Fair use limits apply to prevent abuse and ensure a reliable experience for everyone. Normal learning is unaffected.'**
  String get premiumFairUseNote;

  /// No description provided for @aiQuotaExceededGenericTitle.
  ///
  /// In en, this message translates to:
  /// **'Not enough AI credits'**
  String get aiQuotaExceededGenericTitle;

  /// No description provided for @aiQuotaFeatureTranslation.
  ///
  /// In en, this message translates to:
  /// **'AI translation'**
  String get aiQuotaFeatureTranslation;

  /// No description provided for @aiQuotaFeatureAnalysis.
  ///
  /// In en, this message translates to:
  /// **'AI sentence analysis'**
  String get aiQuotaFeatureAnalysis;

  /// No description provided for @aiQuotaFeatureSenseGroup.
  ///
  /// In en, this message translates to:
  /// **'AI sentence chunking'**
  String get aiQuotaFeatureSenseGroup;

  /// No description provided for @aiQuotaFeatureWordAnalysis.
  ///
  /// In en, this message translates to:
  /// **'AI word analysis'**
  String get aiQuotaFeatureWordAnalysis;

  /// No description provided for @aiQuotaFeatureTranscription.
  ///
  /// In en, this message translates to:
  /// **'AI subtitle transcription'**
  String get aiQuotaFeatureTranscription;

  /// No description provided for @aiQuotaFeatureChat.
  ///
  /// In en, this message translates to:
  /// **'AI assistant'**
  String get aiQuotaFeatureChat;

  /// No description provided for @aiQuotaFeatureRetellReview.
  ///
  /// In en, this message translates to:
  /// **'AI retell review'**
  String get aiQuotaFeatureRetellReview;

  /// No description provided for @aiQuotaExceededMessage.
  ///
  /// In en, this message translates to:
  /// **'Upgrade to continue using this AI feature.'**
  String get aiQuotaExceededMessage;

  /// No description provided for @aiQuotaCurrentPlan.
  ///
  /// In en, this message translates to:
  /// **'Current plan'**
  String get aiQuotaCurrentPlan;

  /// No description provided for @aiQuotaPlusPlan.
  ///
  /// In en, this message translates to:
  /// **'Plus plan'**
  String get aiQuotaPlusPlan;

  /// No description provided for @aiQuotaFreePlan.
  ///
  /// In en, this message translates to:
  /// **'Free plan'**
  String get aiQuotaFreePlan;

  /// No description provided for @aiQuotaPlanUnknown.
  ///
  /// In en, this message translates to:
  /// **'Plan unconfirmed'**
  String get aiQuotaPlanUnknown;

  /// No description provided for @aiQuotaNextReset.
  ///
  /// In en, this message translates to:
  /// **'Next reset'**
  String get aiQuotaNextReset;

  /// No description provided for @aiQuotaFreePlanLimitMessage.
  ///
  /// In en, this message translates to:
  /// **'Upgrade to Plus for more AI credits.'**
  String get aiQuotaFreePlanLimitMessage;

  /// No description provided for @aiQuotaWaitForResetMessage.
  ///
  /// In en, this message translates to:
  /// **'You can use AI again after your credits reset.'**
  String get aiQuotaWaitForResetMessage;

  /// No description provided for @aiQuotaPaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Use AI explanations on demand'**
  String get aiQuotaPaceTitle;

  /// No description provided for @aiQuotaPaceBody.
  ///
  /// In en, this message translates to:
  /// **'AI assistance has been used frequently lately. Turn off automatic display for items you use less often to reduce AI requests. You can still open them manually.'**
  String get aiQuotaPaceBody;

  /// No description provided for @aiQuotaPaceHint.
  ///
  /// In en, this message translates to:
  /// **'Automatic display is off in Learning Settings. You can still open AI explanations manually.'**
  String get aiQuotaPaceHint;

  /// No description provided for @aiQuotaPauseTitle.
  ///
  /// In en, this message translates to:
  /// **'AI assistance is taking a short break'**
  String get aiQuotaPauseTitle;

  /// No description provided for @aiQuotaPauseBody.
  ///
  /// In en, this message translates to:
  /// **'AI assistance has been paused due to frequent use. It will resume automatically.'**
  String get aiQuotaPauseBody;

  /// No description provided for @aiQuotaResumeAt.
  ///
  /// In en, this message translates to:
  /// **'Resumes at'**
  String get aiQuotaResumeAt;

  /// No description provided for @aiQuotaPauseMessage.
  ///
  /// In en, this message translates to:
  /// **'AI assistance is temporarily paused and will resume automatically.'**
  String get aiQuotaPauseMessage;

  /// No description provided for @aiQuotaPausedRecording.
  ///
  /// In en, this message translates to:
  /// **'Cloud recognition is paused. Your recording has been saved.'**
  String get aiQuotaPausedRecording;

  /// No description provided for @aiQuotaPaidMessage.
  ///
  /// In en, this message translates to:
  /// **'Please try again later.'**
  String get aiQuotaPaidMessage;

  /// No description provided for @aiQuotaPaidResetMessage.
  ///
  /// In en, this message translates to:
  /// **'AI assistance is paused until {resetDate}.'**
  String aiQuotaPaidResetMessage(String resetDate);

  /// No description provided for @aiQuotaUnsupportedGenericTitle.
  ///
  /// In en, this message translates to:
  /// **'The free plan doesn\'t support this AI feature'**
  String get aiQuotaUnsupportedGenericTitle;

  /// No description provided for @aiQuotaUnsupportedTitle.
  ///
  /// In en, this message translates to:
  /// **'The free plan doesn\'t support {feature}'**
  String aiQuotaUnsupportedTitle(String feature);

  /// No description provided for @aiQuotaUnsupportedMessage.
  ///
  /// In en, this message translates to:
  /// **'Upgrade to unlock this feature and more AI features.'**
  String get aiQuotaUnsupportedMessage;

  /// No description provided for @aiQuotaFeatureDisabledTitle.
  ///
  /// In en, this message translates to:
  /// **'This AI feature is currently disabled'**
  String get aiQuotaFeatureDisabledTitle;

  /// No description provided for @aiQuotaFeatureDisabledMessage.
  ///
  /// In en, this message translates to:
  /// **'This feature is temporarily unavailable.'**
  String get aiQuotaFeatureDisabledMessage;

  /// No description provided for @aiQuotaExceededCta.
  ///
  /// In en, this message translates to:
  /// **'Upgrade to Premium'**
  String get aiQuotaExceededCta;

  /// No description provided for @aiQuotaExceededDismiss.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get aiQuotaExceededDismiss;

  /// No description provided for @aiQuotaExceededSubscribe.
  ///
  /// In en, this message translates to:
  /// **'Upgrade Now'**
  String get aiQuotaExceededSubscribe;

  /// No description provided for @premiumEntryTitle.
  ///
  /// In en, this message translates to:
  /// **'Subscription'**
  String get premiumEntryTitle;

  /// No description provided for @premiumUnavailableOnPlatform.
  ///
  /// In en, this message translates to:
  /// **'Subscriptions are not yet available on this platform'**
  String get premiumUnavailableOnPlatform;

  /// No description provided for @premiumEntryBadgeActive.
  ///
  /// In en, this message translates to:
  /// **'Premium'**
  String get premiumEntryBadgeActive;

  /// No description provided for @premiumEntryBadgeUpgrade.
  ///
  /// In en, this message translates to:
  /// **'Upgrade'**
  String get premiumEntryBadgeUpgrade;

  /// No description provided for @premiumActive.
  ///
  /// In en, this message translates to:
  /// **'You\'re already on the Premium plan.'**
  String get premiumActive;

  /// No description provided for @premiumBenefitTranslation.
  ///
  /// In en, this message translates to:
  /// **'AI Translation'**
  String get premiumBenefitTranslation;

  /// No description provided for @premiumBenefitAnalysis.
  ///
  /// In en, this message translates to:
  /// **'AI Sentence Analysis'**
  String get premiumBenefitAnalysis;

  /// No description provided for @premiumBenefitWordAnalysis.
  ///
  /// In en, this message translates to:
  /// **'AI Vocabulary Explanation'**
  String get premiumBenefitWordAnalysis;

  /// No description provided for @premiumBenefitTranscription.
  ///
  /// In en, this message translates to:
  /// **'AI Subtitle Generation'**
  String get premiumBenefitTranscription;

  /// No description provided for @premiumBenefitAiAssistant.
  ///
  /// In en, this message translates to:
  /// **'AI Chat Assistant'**
  String get premiumBenefitAiAssistant;

  /// No description provided for @premiumBenefitPrioritySupport.
  ///
  /// In en, this message translates to:
  /// **'Priority Support'**
  String get premiumBenefitPrioritySupport;

  /// No description provided for @premiumBenefitMultiDeviceSync.
  ///
  /// In en, this message translates to:
  /// **'Multi-device sync'**
  String get premiumBenefitMultiDeviceSync;

  /// No description provided for @premiumBenefitSenseGroups.
  ///
  /// In en, this message translates to:
  /// **'AI Sentence Chunking'**
  String get premiumBenefitSenseGroups;

  /// No description provided for @premiumBenefitRetellReview.
  ///
  /// In en, this message translates to:
  /// **'AI Retelling Assessment'**
  String get premiumBenefitRetellReview;

  /// No description provided for @premiumBenefitRealtimeSpeechRecognition.
  ///
  /// In en, this message translates to:
  /// **'Real-Time Speech Recognition'**
  String get premiumBenefitRealtimeSpeechRecognition;

  /// No description provided for @premiumBenefitPronunciationEvaluation.
  ///
  /// In en, this message translates to:
  /// **'AI Shadowing Assessment'**
  String get premiumBenefitPronunciationEvaluation;

  /// No description provided for @premiumSubscribe.
  ///
  /// In en, this message translates to:
  /// **'Subscribe'**
  String get premiumSubscribe;

  /// No description provided for @premiumBuyOneYear.
  ///
  /// In en, this message translates to:
  /// **'Buy one year'**
  String get premiumBuyOneYear;

  /// No description provided for @premiumStartTrial.
  ///
  /// In en, this message translates to:
  /// **'Start {days}-day free trial'**
  String premiumStartTrial(int days);

  /// No description provided for @premiumRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore Purchases'**
  String get premiumRestore;

  /// No description provided for @premiumManage.
  ///
  /// In en, this message translates to:
  /// **'Manage Subscription'**
  String get premiumManage;

  /// No description provided for @cancellationSurveyTitle.
  ///
  /// In en, this message translates to:
  /// **'Why did you turn off auto-renewal?'**
  String get cancellationSurveyTitle;

  /// No description provided for @cancellationSurveyBody.
  ///
  /// In en, this message translates to:
  /// **'Your membership stays active until {date}.'**
  String cancellationSurveyBody(String date);

  /// No description provided for @cancellationSurveyAvoidAutoRenew.
  ///
  /// In en, this message translates to:
  /// **'I just don\'t want auto-renewal'**
  String get cancellationSurveyAvoidAutoRenew;

  /// No description provided for @cancellationSurveyTooExpensive.
  ///
  /// In en, this message translates to:
  /// **'It\'s too expensive'**
  String get cancellationSurveyTooExpensive;

  /// No description provided for @cancellationSurveyLowUsage.
  ///
  /// In en, this message translates to:
  /// **'I haven\'t been using it much'**
  String get cancellationSurveyLowUsage;

  /// No description provided for @cancellationSurveyMissingFeature.
  ///
  /// In en, this message translates to:
  /// **'It\'s missing features or content I need'**
  String get cancellationSurveyMissingFeature;

  /// No description provided for @cancellationSurveyBadExperience.
  ///
  /// In en, this message translates to:
  /// **'I ran into problems or it\'s hard to use'**
  String get cancellationSurveyBadExperience;

  /// No description provided for @cancellationSurveyOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get cancellationSurveyOther;

  /// No description provided for @cancellationSurveyCommentHint.
  ///
  /// In en, this message translates to:
  /// **'Anything to add? (optional)'**
  String get cancellationSurveyCommentHint;

  /// No description provided for @cancellationSurveySkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get cancellationSurveySkip;

  /// No description provided for @cancellationSurveySubmit.
  ///
  /// In en, this message translates to:
  /// **'Submit'**
  String get cancellationSurveySubmit;

  /// No description provided for @premiumCurrentPlan.
  ///
  /// In en, this message translates to:
  /// **'Current plan'**
  String get premiumCurrentPlan;

  /// No description provided for @premiumPlanMonthly.
  ///
  /// In en, this message translates to:
  /// **'Monthly membership'**
  String get premiumPlanMonthly;

  /// No description provided for @premiumPlanYearly.
  ///
  /// In en, this message translates to:
  /// **'Annual membership'**
  String get premiumPlanYearly;

  /// No description provided for @premiumPlanYearlyOneTime.
  ///
  /// In en, this message translates to:
  /// **'One-year membership'**
  String get premiumPlanYearlyOneTime;

  /// No description provided for @premiumPlanLifetime.
  ///
  /// In en, this message translates to:
  /// **'Lifetime membership'**
  String get premiumPlanLifetime;

  /// No description provided for @premiumPlanGeneric.
  ///
  /// In en, this message translates to:
  /// **'Membership'**
  String get premiumPlanGeneric;

  /// No description provided for @premiumStatusActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get premiumStatusActive;

  /// No description provided for @premiumStatusExpiring.
  ///
  /// In en, this message translates to:
  /// **'Expiring'**
  String get premiumStatusExpiring;

  /// No description provided for @premiumStatusFixedTerm.
  ///
  /// In en, this message translates to:
  /// **'One-time purchase'**
  String get premiumStatusFixedTerm;

  /// No description provided for @premiumStatusLifetime.
  ///
  /// In en, this message translates to:
  /// **'Lifetime'**
  String get premiumStatusLifetime;

  /// No description provided for @premiumRenewsOn.
  ///
  /// In en, this message translates to:
  /// **'Renews on {date}'**
  String premiumRenewsOn(String date);

  /// No description provided for @premiumExpiresOn.
  ///
  /// In en, this message translates to:
  /// **'Expires on {date}'**
  String premiumExpiresOn(String date);

  /// No description provided for @premiumValidUntil.
  ///
  /// In en, this message translates to:
  /// **'Valid until {date}'**
  String premiumValidUntil(String date);

  /// No description provided for @premiumLifetimeAccessNote.
  ///
  /// In en, this message translates to:
  /// **'Lifetime access, no renewal needed'**
  String get premiumLifetimeAccessNote;

  /// No description provided for @premiumNoPlans.
  ///
  /// In en, this message translates to:
  /// **'No plans available right now. Please try again later.'**
  String get premiumNoPlans;

  /// No description provided for @premiumLoginRequired.
  ///
  /// In en, this message translates to:
  /// **'Please sign in before subscribing.'**
  String get premiumLoginRequired;

  /// No description provided for @premiumPurchaseLoginRequired.
  ///
  /// In en, this message translates to:
  /// **'Please sign in before purchasing.'**
  String get premiumPurchaseLoginRequired;

  /// No description provided for @premiumRestoreLoginRequired.
  ///
  /// In en, this message translates to:
  /// **'Please sign in before restoring purchases.'**
  String get premiumRestoreLoginRequired;

  /// No description provided for @premiumPurchaseFailed.
  ///
  /// In en, this message translates to:
  /// **'Purchase failed. Please try again.'**
  String get premiumPurchaseFailed;

  /// No description provided for @premiumRestoreAccountMismatch.
  ///
  /// In en, this message translates to:
  /// **'This subscription is linked to another Echo Loop account. Sign in to the original account and try again.'**
  String get premiumRestoreAccountMismatch;

  /// No description provided for @premiumRestoreNone.
  ///
  /// In en, this message translates to:
  /// **'No purchases found to restore.'**
  String get premiumRestoreNone;

  /// No description provided for @premiumRestored.
  ///
  /// In en, this message translates to:
  /// **'Purchases restored.'**
  String get premiumRestored;

  /// No description provided for @premiumWebCheckoutCta.
  ///
  /// In en, this message translates to:
  /// **'Continue to secure checkout'**
  String get premiumWebCheckoutCta;

  /// No description provided for @premiumUseWebCheckoutFallback.
  ///
  /// In en, this message translates to:
  /// **'Store payment not working? Use web checkout'**
  String get premiumUseWebCheckoutFallback;

  /// No description provided for @premiumUseStoreCheckout.
  ///
  /// In en, this message translates to:
  /// **'Continue with store payment'**
  String get premiumUseStoreCheckout;

  /// No description provided for @premiumWebVerifying.
  ///
  /// In en, this message translates to:
  /// **'Waiting for payment to be confirmed…'**
  String get premiumWebVerifying;

  /// No description provided for @premiumWebConfirmTimeout.
  ///
  /// In en, this message translates to:
  /// **'Payment not confirmed yet. If you\'ve paid, your membership will activate shortly. Please don\'t pay again.'**
  String get premiumWebConfirmTimeout;

  /// No description provided for @premiumWebOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the checkout page. Please try again.'**
  String get premiumWebOpenFailed;

  /// No description provided for @premiumRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get premiumRefresh;

  /// No description provided for @premiumRefreshStatus.
  ///
  /// In en, this message translates to:
  /// **'Refresh premium status'**
  String get premiumRefreshStatus;

  /// No description provided for @premiumPurchasePendingSync.
  ///
  /// In en, this message translates to:
  /// **'Purchase successful. Your membership is syncing and will activate shortly.'**
  String get premiumPurchasePendingSync;

  /// No description provided for @premiumCheckingEntitlement.
  ///
  /// In en, this message translates to:
  /// **'Checking your membership status…'**
  String get premiumCheckingEntitlement;

  /// No description provided for @premiumEntitlementCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t confirm your membership status. Retry before purchasing.'**
  String get premiumEntitlementCheckFailed;

  /// No description provided for @premiumEntitlementUpdated.
  ///
  /// In en, this message translates to:
  /// **'Your membership status has been updated.'**
  String get premiumEntitlementUpdated;

  /// No description provided for @premiumAlreadyEntitledSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'An active subscription was found, but syncing failed. Tap Restore Purchases in the top-right corner.'**
  String get premiumAlreadyEntitledSyncFailed;

  /// No description provided for @premiumPeriodMonthly.
  ///
  /// In en, this message translates to:
  /// **'Monthly'**
  String get premiumPeriodMonthly;

  /// No description provided for @premiumPeriodYearly.
  ///
  /// In en, this message translates to:
  /// **'Yearly'**
  String get premiumPeriodYearly;

  /// No description provided for @premiumPeriodYearlyOneTime.
  ///
  /// In en, this message translates to:
  /// **'1 year · One-time'**
  String get premiumPeriodYearlyOneTime;

  /// No description provided for @premiumPeriodLifetime.
  ///
  /// In en, this message translates to:
  /// **'Lifetime'**
  String get premiumPeriodLifetime;

  /// No description provided for @premiumPriceSuffixMonth.
  ///
  /// In en, this message translates to:
  /// **'/mo'**
  String get premiumPriceSuffixMonth;

  /// No description provided for @premiumPriceSuffixYear.
  ///
  /// In en, this message translates to:
  /// **'/yr'**
  String get premiumPriceSuffixYear;

  /// No description provided for @premiumPriceSuffixFirstYear.
  ///
  /// In en, this message translates to:
  /// **'/first yr'**
  String get premiumPriceSuffixFirstYear;

  /// No description provided for @premiumPriceSuffixFirstMonth.
  ///
  /// In en, this message translates to:
  /// **'/first mo'**
  String get premiumPriceSuffixFirstMonth;

  /// No description provided for @premiumPriceSuffixLifetime.
  ///
  /// In en, this message translates to:
  /// **'One-time'**
  String get premiumPriceSuffixLifetime;

  /// No description provided for @premiumOneTimeYearAccess.
  ///
  /// In en, this message translates to:
  /// **'One payment, 1 year of access, no auto-renewal'**
  String get premiumOneTimeYearAccess;

  /// No description provided for @premiumSavePercent.
  ///
  /// In en, this message translates to:
  /// **'Save {percent}%'**
  String premiumSavePercent(int percent);

  /// No description provided for @premiumPerMonthEquivalent.
  ///
  /// In en, this message translates to:
  /// **'≈ {price}/mo'**
  String premiumPerMonthEquivalent(String price);

  /// No description provided for @premiumIntroFirstYear.
  ///
  /// In en, this message translates to:
  /// **'First year {price}'**
  String premiumIntroFirstYear(String price);

  /// No description provided for @premiumIntroFirstMonth.
  ///
  /// In en, this message translates to:
  /// **'First month {price}'**
  String premiumIntroFirstMonth(String price);

  /// No description provided for @premiumRenewalPricePerYear.
  ///
  /// In en, this message translates to:
  /// **'{price}/yr'**
  String premiumRenewalPricePerYear(String price);

  /// No description provided for @premiumRenewalPricePerMonth.
  ///
  /// In en, this message translates to:
  /// **'{price}/mo'**
  String premiumRenewalPricePerMonth(String price);

  /// No description provided for @premiumRenewalPricePerPeriod.
  ///
  /// In en, this message translates to:
  /// **'{price}'**
  String premiumRenewalPricePerPeriod(String price);

  /// No description provided for @premiumTryFreeThen.
  ///
  /// In en, this message translates to:
  /// **'Try free for {days} days, then {renewal}'**
  String premiumTryFreeThen(int days, String renewal);

  /// No description provided for @premiumOfferThen.
  ///
  /// In en, this message translates to:
  /// **'{intro}, then {renewal}'**
  String premiumOfferThen(String intro, String renewal);

  /// No description provided for @premiumSpecialOfferPercent.
  ///
  /// In en, this message translates to:
  /// **'Early-bird offer: {percent}% off your first {period}'**
  String premiumSpecialOfferPercent(int percent, String period);

  /// No description provided for @premiumSpecialOfferIntro.
  ///
  /// In en, this message translates to:
  /// **'Early-bird offer: {intro}, then {renewal}'**
  String premiumSpecialOfferIntro(String intro, String renewal);

  /// No description provided for @premiumOfferPeriodYear.
  ///
  /// In en, this message translates to:
  /// **'year'**
  String get premiumOfferPeriodYear;

  /// No description provided for @premiumOfferPeriodMonth.
  ///
  /// In en, this message translates to:
  /// **'month'**
  String get premiumOfferPeriodMonth;

  /// No description provided for @premiumTermsShort.
  ///
  /// In en, this message translates to:
  /// **'Terms'**
  String get premiumTermsShort;

  /// No description provided for @premiumPrivacyShort.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get premiumPrivacyShort;

  /// No description provided for @practiceControlModeAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get practiceControlModeAuto;

  /// No description provided for @practiceControlModeManual.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get practiceControlModeManual;

  /// No description provided for @player.
  ///
  /// In en, this message translates to:
  /// **'Player'**
  String get player;

  /// No description provided for @account.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get account;

  /// No description provided for @chinaRoutingIndicatorTooltip.
  ///
  /// In en, this message translates to:
  /// **'Using China region service routing'**
  String get chinaRoutingIndicatorTooltip;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @addAudio.
  ///
  /// In en, this message translates to:
  /// **'Add Audio'**
  String get addAudio;

  /// No description provided for @added.
  ///
  /// In en, this message translates to:
  /// **'Added'**
  String get added;

  /// No description provided for @transcript.
  ///
  /// In en, this message translates to:
  /// **'subtitles'**
  String get transcript;

  /// No description provided for @playing.
  ///
  /// In en, this message translates to:
  /// **'Last'**
  String get playing;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @deleteAudio.
  ///
  /// In en, this message translates to:
  /// **'Delete Audio'**
  String get deleteAudio;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @add.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get add;

  /// No description provided for @selectAudioFile.
  ///
  /// In en, this message translates to:
  /// **'Select Audio File'**
  String get selectAudioFile;

  /// No description provided for @subtitlePairedBadge.
  ///
  /// In en, this message translates to:
  /// **'Subtitle matched, imported together'**
  String get subtitlePairedBadge;

  /// No description provided for @selectTranscript.
  ///
  /// In en, this message translates to:
  /// **'Select Subtitles (Optional)'**
  String get selectTranscript;

  /// No description provided for @noTranscript.
  ///
  /// In en, this message translates to:
  /// **'No subtitles available'**
  String get noTranscript;

  /// No description provided for @playbackMode.
  ///
  /// In en, this message translates to:
  /// **'Playback Mode'**
  String get playbackMode;

  /// No description provided for @singleSentence.
  ///
  /// In en, this message translates to:
  /// **'Single Sentence'**
  String get singleSentence;

  /// No description provided for @playbackSettings.
  ///
  /// In en, this message translates to:
  /// **'Playback Settings'**
  String get playbackSettings;

  /// No description provided for @waveformZoom.
  ///
  /// In en, this message translates to:
  /// **'Zoom'**
  String get waveformZoom;

  /// No description provided for @waveformZoomIn.
  ///
  /// In en, this message translates to:
  /// **'Zoom in'**
  String get waveformZoomIn;

  /// No description provided for @waveformZoomOut.
  ///
  /// In en, this message translates to:
  /// **'Zoom out'**
  String get waveformZoomOut;

  /// No description provided for @subtitleEditorVideoLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the video. You can still edit subtitles.'**
  String get subtitleEditorVideoLoadFailed;

  /// No description provided for @waveformLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading waveform {progress}%'**
  String waveformLoading(int progress);

  /// No description provided for @waveformLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Waveform unavailable. You can still edit subtitles below.'**
  String get waveformLoadFailed;

  /// No description provided for @waveformAudioMissing.
  ///
  /// In en, this message translates to:
  /// **'No audio found. You can still edit subtitles below.'**
  String get waveformAudioMissing;

  /// No description provided for @waveformRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get waveformRetry;

  /// No description provided for @playbackSpeed.
  ///
  /// In en, this message translates to:
  /// **'Playback Speed'**
  String get playbackSpeed;

  /// No description provided for @loopCount.
  ///
  /// In en, this message translates to:
  /// **'Loop Count'**
  String get loopCount;

  /// No description provided for @pauseInterval.
  ///
  /// In en, this message translates to:
  /// **'Pause Interval'**
  String get pauseInterval;

  /// No description provided for @play.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get play;

  /// No description provided for @pause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get pause;

  /// No description provided for @stop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get stop;

  /// No description provided for @previousSentence.
  ///
  /// In en, this message translates to:
  /// **'Previous Sentence'**
  String get previousSentence;

  /// No description provided for @nextSentence.
  ///
  /// In en, this message translates to:
  /// **'Next Sentence'**
  String get nextSentence;

  /// No description provided for @removeBookmark.
  ///
  /// In en, this message translates to:
  /// **'Remove bookmark'**
  String get removeBookmark;

  /// No description provided for @addBookmark.
  ///
  /// In en, this message translates to:
  /// **'Add bookmark'**
  String get addBookmark;

  /// No description provided for @appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance & Sound'**
  String get appearance;

  /// Settings entry and page title for learning-content text size and weight
  ///
  /// In en, this message translates to:
  /// **'Subtitle Text'**
  String get subtitleTextSettings;

  /// No description provided for @subtitleTextPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get subtitleTextPreview;

  /// No description provided for @subtitleFontSize.
  ///
  /// In en, this message translates to:
  /// **'Text size'**
  String get subtitleFontSize;

  /// No description provided for @subtitleFontSizeDecrease.
  ///
  /// In en, this message translates to:
  /// **'Smaller text'**
  String get subtitleFontSizeDecrease;

  /// No description provided for @subtitleFontSizeIncrease.
  ///
  /// In en, this message translates to:
  /// **'Larger text'**
  String get subtitleFontSizeIncrease;

  /// No description provided for @subtitleFontWeight.
  ///
  /// In en, this message translates to:
  /// **'Weight'**
  String get subtitleFontWeight;

  /// No description provided for @subtitleFontWeightDecrease.
  ///
  /// In en, this message translates to:
  /// **'Lighter'**
  String get subtitleFontWeightDecrease;

  /// No description provided for @subtitleFontWeightIncrease.
  ///
  /// In en, this message translates to:
  /// **'Bolder'**
  String get subtitleFontWeightIncrease;

  /// No description provided for @themeMode.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get themeMode;

  /// No description provided for @themeModeSystem.
  ///
  /// In en, this message translates to:
  /// **'Follow System'**
  String get themeModeSystem;

  /// No description provided for @themeModeLight.
  ///
  /// In en, this message translates to:
  /// **'Light Mode'**
  String get themeModeLight;

  /// No description provided for @themeModeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark Mode'**
  String get themeModeDark;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'App Language'**
  String get language;

  /// No description provided for @languageDescription.
  ///
  /// In en, this message translates to:
  /// **'Language used for the app interface'**
  String get languageDescription;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'Follow System'**
  String get languageSystem;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @languageChinese.
  ///
  /// In en, this message translates to:
  /// **'简体中文'**
  String get languageChinese;

  /// No description provided for @nativeLanguage.
  ///
  /// In en, this message translates to:
  /// **'Native Language'**
  String get nativeLanguage;

  /// No description provided for @nativeLanguageDescription.
  ///
  /// In en, this message translates to:
  /// **'translations & analysis language'**
  String get nativeLanguageDescription;

  /// No description provided for @about.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get about;

  /// No description provided for @version.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get version;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @loopSettings.
  ///
  /// In en, this message translates to:
  /// **'Loop Settings'**
  String get loopSettings;

  /// No description provided for @wholeTextLoop.
  ///
  /// In en, this message translates to:
  /// **'loop entire media'**
  String get wholeTextLoop;

  /// No description provided for @singleSentenceLoop.
  ///
  /// In en, this message translates to:
  /// **'Single-sentence loop'**
  String get singleSentenceLoop;

  /// No description provided for @displaySettings.
  ///
  /// In en, this message translates to:
  /// **'Display Settings'**
  String get displaySettings;

  /// No description provided for @showTranscript.
  ///
  /// In en, this message translates to:
  /// **'Show subtitles'**
  String get showTranscript;

  /// No description provided for @hideTranscript.
  ///
  /// In en, this message translates to:
  /// **'Hide subtitles'**
  String get hideTranscript;

  /// No description provided for @shortcutKey.
  ///
  /// In en, this message translates to:
  /// **'Shortcut'**
  String get shortcutKey;

  /// No description provided for @seconds.
  ///
  /// In en, this message translates to:
  /// **'seconds'**
  String get seconds;

  /// No description provided for @singleSentenceMode.
  ///
  /// In en, this message translates to:
  /// **'Sentence Mode'**
  String get singleSentenceMode;

  /// No description provided for @singleSentenceModeDesc.
  ///
  /// In en, this message translates to:
  /// **'Show only current sentence'**
  String get singleSentenceModeDesc;

  /// No description provided for @repeatCount.
  ///
  /// In en, this message translates to:
  /// **'Repeat Count'**
  String get repeatCount;

  /// No description provided for @infiniteRepeat.
  ///
  /// In en, this message translates to:
  /// **'Infinite ∞'**
  String get infiniteRepeat;

  /// No description provided for @intervalTime.
  ///
  /// In en, this message translates to:
  /// **'Interval Duration'**
  String get intervalTime;

  /// No description provided for @times.
  ///
  /// In en, this message translates to:
  /// **'times'**
  String get times;

  /// No description provided for @loopCountValue.
  ///
  /// In en, this message translates to:
  /// **'{count}x'**
  String loopCountValue(int count);

  /// No description provided for @loopIntervalValue.
  ///
  /// In en, this message translates to:
  /// **'{seconds}s'**
  String loopIntervalValue(int seconds);

  /// No description provided for @sleepTimer.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer'**
  String get sleepTimer;

  /// No description provided for @sleepTimerMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count} min'**
  String sleepTimerMinutes(int count);

  /// No description provided for @miniPlayerOpen.
  ///
  /// In en, this message translates to:
  /// **'Mini Player'**
  String get miniPlayerOpen;

  /// No description provided for @miniPlayerOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t switch to the mini player. Try again.'**
  String get miniPlayerOpenFailed;

  /// No description provided for @miniPlayerRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore Window'**
  String get miniPlayerRestore;

  /// No description provided for @miniPlayerSettings.
  ///
  /// In en, this message translates to:
  /// **'Mini player settings'**
  String get miniPlayerSettings;

  /// No description provided for @miniPlayerShowControls.
  ///
  /// In en, this message translates to:
  /// **'Show playback controls'**
  String get miniPlayerShowControls;

  /// No description provided for @miniPlayerCloseSettings.
  ///
  /// In en, this message translates to:
  /// **'Close mini player settings'**
  String get miniPlayerCloseSettings;

  /// No description provided for @miniPlayerShowSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Subtitles'**
  String get miniPlayerShowSubtitle;

  /// No description provided for @miniPlayerShowVideo.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get miniPlayerShowVideo;

  /// No description provided for @miniPlayerOpacity.
  ///
  /// In en, this message translates to:
  /// **'Opacity'**
  String get miniPlayerOpacity;

  /// No description provided for @miniPlayerSubtitleSize.
  ///
  /// In en, this message translates to:
  /// **'Text size'**
  String get miniPlayerSubtitleSize;

  /// No description provided for @miniPlayerAutoSize.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get miniPlayerAutoSize;

  /// No description provided for @miniPlayerLoopSettings.
  ///
  /// In en, this message translates to:
  /// **'Loop settings'**
  String get miniPlayerLoopSettings;

  /// No description provided for @miniPlayerRewind.
  ///
  /// In en, this message translates to:
  /// **'Back 10 seconds'**
  String get miniPlayerRewind;

  /// No description provided for @miniPlayerFastForward.
  ///
  /// In en, this message translates to:
  /// **'Forward 10 seconds'**
  String get miniPlayerFastForward;

  /// No description provided for @miniPlayerSubtitleColor.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get miniPlayerSubtitleColor;

  /// No description provided for @miniPlayerStyle.
  ///
  /// In en, this message translates to:
  /// **'Style'**
  String get miniPlayerStyle;

  /// No description provided for @miniPlayerStyleLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get miniPlayerStyleLight;

  /// No description provided for @miniPlayerStyleDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get miniPlayerStyleDark;

  /// No description provided for @miniPlayerStyleAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get miniPlayerStyleAuto;

  /// No description provided for @miniPlayerColorDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get miniPlayerColorDefault;

  /// No description provided for @miniPlayerColorYellow.
  ///
  /// In en, this message translates to:
  /// **'Yellow'**
  String get miniPlayerColorYellow;

  /// No description provided for @miniPlayerColorGreen.
  ///
  /// In en, this message translates to:
  /// **'Green'**
  String get miniPlayerColorGreen;

  /// No description provided for @miniPlayerColorBlue.
  ///
  /// In en, this message translates to:
  /// **'Blue'**
  String get miniPlayerColorBlue;

  /// No description provided for @miniPlayerColorOrange.
  ///
  /// In en, this message translates to:
  /// **'Orange'**
  String get miniPlayerColorOrange;

  /// No description provided for @miniPlayerColorPink.
  ///
  /// In en, this message translates to:
  /// **'Pink'**
  String get miniPlayerColorPink;

  /// No description provided for @sleepTimerRemaining.
  ///
  /// In en, this message translates to:
  /// **'Time remaining'**
  String get sleepTimerRemaining;

  /// No description provided for @sleepTimerOff.
  ///
  /// In en, this message translates to:
  /// **'Turn off timer'**
  String get sleepTimerOff;

  /// No description provided for @sleepTimerA11yActive.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer, {time} remaining, tap to adjust'**
  String sleepTimerA11yActive(String time);

  /// No description provided for @fullText.
  ///
  /// In en, this message translates to:
  /// **'full playback'**
  String get fullText;

  /// No description provided for @bookmarked.
  ///
  /// In en, this message translates to:
  /// **'saved'**
  String get bookmarked;

  /// No description provided for @savedOnly.
  ///
  /// In en, this message translates to:
  /// **'Saved Only'**
  String get savedOnly;

  /// No description provided for @noBookmarkedSentences.
  ///
  /// In en, this message translates to:
  /// **'No saved sentences'**
  String get noBookmarkedSentences;

  /// No description provided for @tapBookmarkIcon.
  ///
  /// In en, this message translates to:
  /// **'Tap bookmark icon to save'**
  String get tapBookmarkIcon;

  /// No description provided for @noBookmarksHint.
  ///
  /// In en, this message translates to:
  /// **'No bookmarked sentences yet. Tap the bookmark icon beside a sentence to add one.'**
  String get noBookmarksHint;

  /// No description provided for @bookmarksEmptyReturned.
  ///
  /// In en, this message translates to:
  /// **'No bookmarked sentences remain. Switched to Full Text.'**
  String get bookmarksEmptyReturned;

  /// No description provided for @listMode.
  ///
  /// In en, this message translates to:
  /// **'Full Text Mode'**
  String get listMode;

  /// No description provided for @copy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copy;

  /// No description provided for @copied.
  ///
  /// In en, this message translates to:
  /// **'Copied to clipboard'**
  String get copied;

  /// No description provided for @sentenceMenuSave.
  ///
  /// In en, this message translates to:
  /// **'Save sentence'**
  String get sentenceMenuSave;

  /// No description provided for @sentenceMenuUnsave.
  ///
  /// In en, this message translates to:
  /// **'Unsave sentence'**
  String get sentenceMenuUnsave;

  /// No description provided for @sentenceMenuExplain.
  ///
  /// In en, this message translates to:
  /// **'AI explanation'**
  String get sentenceMenuExplain;

  /// No description provided for @sentenceMenuSaved.
  ///
  /// In en, this message translates to:
  /// **'Sentence saved'**
  String get sentenceMenuSaved;

  /// No description provided for @sentenceMenuUnsaved.
  ///
  /// In en, this message translates to:
  /// **'Sentence unsaved'**
  String get sentenceMenuUnsaved;

  /// No description provided for @sentenceMenuActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t complete this action. Please try again.'**
  String get sentenceMenuActionFailed;

  /// No description provided for @sentenceAudioUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The audio file is unavailable, so it can\'t be played.'**
  String get sentenceAudioUnavailable;

  /// No description provided for @sentenceDetailLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the transcript. Please try again.'**
  String get sentenceDetailLoadFailed;

  /// No description provided for @sentenceDetailRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get sentenceDetailRetry;

  /// No description provided for @enableAutoScroll.
  ///
  /// In en, this message translates to:
  /// **'Enable auto-scroll'**
  String get enableAutoScroll;

  /// No description provided for @audioFileNotFound.
  ///
  /// In en, this message translates to:
  /// **'Audio file not found. The file may have been deleted.'**
  String get audioFileNotFound;

  /// No description provided for @pickAudioFileFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to select audio file'**
  String get pickAudioFileFailed;

  /// No description provided for @addAudioFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to add audio'**
  String get addAudioFailed;

  /// No description provided for @audioUnsupportedFormat.
  ///
  /// In en, this message translates to:
  /// **'Unsupported audio format: {ext}. Only MP3, WAV, M4A, AAC, FLAC, OPUS, OGG are supported.'**
  String audioUnsupportedFormat(String ext);

  /// No description provided for @audioErrorUnsupportedTitle.
  ///
  /// In en, this message translates to:
  /// **'Unsupported audio format'**
  String get audioErrorUnsupportedTitle;

  /// No description provided for @audioErrorNoAudioTitle.
  ///
  /// In en, this message translates to:
  /// **'No audio file selected'**
  String get audioErrorNoAudioTitle;

  /// No description provided for @audioNoAudioSelected.
  ///
  /// In en, this message translates to:
  /// **'Subtitles are imported together with their audio. Select the audio file too — MP3, WAV, M4A, AAC, FLAC, OPUS, OGG.'**
  String get audioNoAudioSelected;

  /// No description provided for @audioErrorGenericTitle.
  ///
  /// In en, this message translates to:
  /// **'Failed to add audio'**
  String get audioErrorGenericTitle;

  /// No description provided for @pickTranscriptFileFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to select subtitle file'**
  String get pickTranscriptFileFailed;

  /// No description provided for @subtitleUnsupportedFormat.
  ///
  /// In en, this message translates to:
  /// **'Unsupported subtitle format: .{ext}. Only SRT and VTT files are supported.'**
  String subtitleUnsupportedFormat(String ext);

  /// No description provided for @subtitleFormatInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid subtitle format. Only standard SRT and VTT files are supported.'**
  String get subtitleFormatInvalid;

  /// No description provided for @subtitleFileEmpty.
  ///
  /// In en, this message translates to:
  /// **'Subtitle file is empty or corrupted — no subtitle entries found.'**
  String get subtitleFileEmpty;

  /// No description provided for @subtitleErrorUnsupportedTitle.
  ///
  /// In en, this message translates to:
  /// **'Unsupported subtitle format'**
  String get subtitleErrorUnsupportedTitle;

  /// No description provided for @subtitleErrorInvalidTitle.
  ///
  /// In en, this message translates to:
  /// **'Invalid subtitle format'**
  String get subtitleErrorInvalidTitle;

  /// No description provided for @subtitleErrorEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No subtitle entries found'**
  String get subtitleErrorEmptyTitle;

  /// No description provided for @subtitleErrorGenericTitle.
  ///
  /// In en, this message translates to:
  /// **'Upload failed'**
  String get subtitleErrorGenericTitle;

  /// No description provided for @fileExists.
  ///
  /// In en, this message translates to:
  /// **'File Already Exists'**
  String get fileExists;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @ok.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get ok;

  /// No description provided for @addedOn.
  ///
  /// In en, this message translates to:
  /// **'Added: {date}'**
  String addedOn(String date);

  /// No description provided for @updatedOn.
  ///
  /// In en, this message translates to:
  /// **'Updated {date}'**
  String updatedOn(String date);

  /// No description provided for @collections.
  ///
  /// In en, this message translates to:
  /// **'Collections'**
  String get collections;

  /// No description provided for @collection.
  ///
  /// In en, this message translates to:
  /// **'Collection'**
  String get collection;

  /// No description provided for @createCollection.
  ///
  /// In en, this message translates to:
  /// **'Create Collection'**
  String get createCollection;

  /// No description provided for @newCollectionOptionTitle.
  ///
  /// In en, this message translates to:
  /// **'New Local Collection'**
  String get newCollectionOptionTitle;

  /// No description provided for @collectionName.
  ///
  /// In en, this message translates to:
  /// **'Collection Name'**
  String get collectionName;

  /// No description provided for @enterCollectionName.
  ///
  /// In en, this message translates to:
  /// **'Enter collection name'**
  String get enterCollectionName;

  /// No description provided for @noCollectionsYet.
  ///
  /// In en, this message translates to:
  /// **'No collections yet'**
  String get noCollectionsYet;

  /// No description provided for @tapToCreateCollection.
  ///
  /// In en, this message translates to:
  /// **'Tap + to create your first collection'**
  String get tapToCreateCollection;

  /// No description provided for @renameCollection.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get renameCollection;

  /// No description provided for @editCollection.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get editCollection;

  /// No description provided for @editCollectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Collection'**
  String get editCollectionTitle;

  /// No description provided for @collectionCoverAdd.
  ///
  /// In en, this message translates to:
  /// **'Add cover'**
  String get collectionCoverAdd;

  /// No description provided for @collectionCoverChange.
  ///
  /// In en, this message translates to:
  /// **'Change image'**
  String get collectionCoverChange;

  /// No description provided for @collectionCoverRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove cover'**
  String get collectionCoverRemove;

  /// No description provided for @collectionCoverCropTitle.
  ///
  /// In en, this message translates to:
  /// **'Crop Cover'**
  String get collectionCoverCropTitle;

  /// No description provided for @collectionSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save. Please try again.'**
  String get collectionSaveFailed;

  /// No description provided for @pinCollection.
  ///
  /// In en, this message translates to:
  /// **'Pin to Top'**
  String get pinCollection;

  /// No description provided for @unpinCollection.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get unpinCollection;

  /// No description provided for @pinAudio.
  ///
  /// In en, this message translates to:
  /// **'Pin to Top'**
  String get pinAudio;

  /// No description provided for @unpinAudio.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get unpinAudio;

  /// No description provided for @sortByNameAsc.
  ///
  /// In en, this message translates to:
  /// **'Name (A-Z)'**
  String get sortByNameAsc;

  /// No description provided for @sortByNameDesc.
  ///
  /// In en, this message translates to:
  /// **'Name (Z-A)'**
  String get sortByNameDesc;

  /// No description provided for @sortByDateAsc.
  ///
  /// In en, this message translates to:
  /// **'oldest First'**
  String get sortByDateAsc;

  /// No description provided for @sortByDateDesc.
  ///
  /// In en, this message translates to:
  /// **'Newest First'**
  String get sortByDateDesc;

  /// No description provided for @sortDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get sortDefault;

  /// No description provided for @sortByOriginalDateAsc.
  ///
  /// In en, this message translates to:
  /// **'Oldest Released'**
  String get sortByOriginalDateAsc;

  /// No description provided for @sortByOriginalDateDesc.
  ///
  /// In en, this message translates to:
  /// **'Latest Released'**
  String get sortByOriginalDateDesc;

  /// No description provided for @sortManual.
  ///
  /// In en, this message translates to:
  /// **'Manual Order'**
  String get sortManual;

  /// No description provided for @dragToReorder.
  ///
  /// In en, this message translates to:
  /// **'Drag to reorder'**
  String get dragToReorder;

  /// No description provided for @manualOrderSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the new order. Please try again.'**
  String get manualOrderSaveFailed;

  /// No description provided for @publishedOn.
  ///
  /// In en, this message translates to:
  /// **'Released {date}'**
  String publishedOn(String date);

  /// No description provided for @discoverEntryTitleA.
  ///
  /// In en, this message translates to:
  /// **'Discover Resources'**
  String get discoverEntryTitleA;

  /// No description provided for @discoverEntrySubtitleA.
  ///
  /// In en, this message translates to:
  /// **'Podcasts, TOEFL, IELTS, CET-4/6, Interpreting...'**
  String get discoverEntrySubtitleA;

  /// No description provided for @communityCollectionEmpty.
  ///
  /// In en, this message translates to:
  /// **'This collection has no audio yet'**
  String get communityCollectionEmpty;

  /// No description provided for @collectionContentLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading content…'**
  String get collectionContentLoading;

  /// No description provided for @collectionContentLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load content. Pull down to retry.'**
  String get collectionContentLoadFailed;

  /// No description provided for @collectionContentLoadFailedBadge.
  ///
  /// In en, this message translates to:
  /// **'Load failed'**
  String get collectionContentLoadFailedBadge;

  /// No description provided for @podcastRefreshFailedBadge.
  ///
  /// In en, this message translates to:
  /// **'Refresh failed'**
  String get podcastRefreshFailedBadge;

  /// No description provided for @communityCollectionAuthor.
  ///
  /// In en, this message translates to:
  /// **'By {nickname}'**
  String communityCollectionAuthor(String nickname);

  /// No description provided for @communityCollectionUnknownAuthor.
  ///
  /// In en, this message translates to:
  /// **'Unknown author'**
  String get communityCollectionUnknownAuthor;

  /// No description provided for @communityCollectionUploader.
  ///
  /// In en, this message translates to:
  /// **'Uploaded by {nickname}'**
  String communityCollectionUploader(String nickname);

  /// No description provided for @communityCollectionUnknownUploader.
  ///
  /// In en, this message translates to:
  /// **'Unknown uploader'**
  String get communityCollectionUnknownUploader;

  /// No description provided for @communityCollectionShowMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get communityCollectionShowMore;

  /// No description provided for @communityCollectionShowLess.
  ///
  /// In en, this message translates to:
  /// **'Less'**
  String get communityCollectionShowLess;

  /// No description provided for @sortCollections.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get sortCollections;

  /// No description provided for @listView.
  ///
  /// In en, this message translates to:
  /// **'List View'**
  String get listView;

  /// No description provided for @audioCount.
  ///
  /// In en, this message translates to:
  /// **'{count} items'**
  String audioCount(int count);

  /// No description provided for @collectionNameEmpty.
  ///
  /// In en, this message translates to:
  /// **'Collection name cannot be empty'**
  String get collectionNameEmpty;

  /// No description provided for @collectionNameExists.
  ///
  /// In en, this message translates to:
  /// **'A collection with this name already exists'**
  String get collectionNameExists;

  /// No description provided for @addAudioToCollection.
  ///
  /// In en, this message translates to:
  /// **'Add Audio or Video'**
  String get addAudioToCollection;

  /// No description provided for @removeFromCollection.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get removeFromCollection;

  /// No description provided for @deleteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete \"{name}\"?'**
  String deleteConfirmTitle(String name);

  /// No description provided for @selectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String selectedCount(int count);

  /// No description provided for @selectAll.
  ///
  /// In en, this message translates to:
  /// **'Select All'**
  String get selectAll;

  /// No description provided for @deselectAll.
  ///
  /// In en, this message translates to:
  /// **'Deselect All'**
  String get deselectAll;

  /// No description provided for @removeFromCollectionBatchConfirm.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Delete 1 item?} other{Delete {count} items?}}'**
  String removeFromCollectionBatchConfirm(int count);

  /// No description provided for @emptyCollection.
  ///
  /// In en, this message translates to:
  /// **'This collection has no content yet'**
  String get emptyCollection;

  /// No description provided for @collectionSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search this collection'**
  String get collectionSearchHint;

  /// No description provided for @collectionSearchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No matching content'**
  String get collectionSearchEmpty;

  /// No description provided for @collectionSearchTooltip.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get collectionSearchTooltip;

  /// No description provided for @collectionSearchClearTooltip.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get collectionSearchClearTooltip;

  /// No description provided for @librarySearchTooltip.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get librarySearchTooltip;

  /// No description provided for @librarySearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search collections and audio'**
  String get librarySearchHint;

  /// No description provided for @librarySearchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No matching collections or audio'**
  String get librarySearchEmpty;

  /// No description provided for @renameAudio.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get renameAudio;

  /// No description provided for @audioName.
  ///
  /// In en, this message translates to:
  /// **'Audio Name'**
  String get audioName;

  /// No description provided for @study.
  ///
  /// In en, this message translates to:
  /// **'Study'**
  String get study;

  /// No description provided for @favorites.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get favorites;

  /// No description provided for @profile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profile;

  /// No description provided for @studyComingSoon.
  ///
  /// In en, this message translates to:
  /// **'Study features coming soon'**
  String get studyComingSoon;

  /// No description provided for @firstStudy.
  ///
  /// In en, this message translates to:
  /// **'First Round'**
  String get firstStudy;

  /// No description provided for @review.
  ///
  /// In en, this message translates to:
  /// **'Review'**
  String get review;

  /// No description provided for @stepProgress.
  ///
  /// In en, this message translates to:
  /// **'{completed}/{total}'**
  String stepProgress(int completed, int total);

  /// No description provided for @stepBlindListening.
  ///
  /// In en, this message translates to:
  /// **'Listen without subtitles'**
  String get stepBlindListening;

  /// No description provided for @stepBlindListeningDesc.
  ///
  /// In en, this message translates to:
  /// **'Listen to the entire audio/video without subtitles.Get the gist.'**
  String get stepBlindListeningDesc;

  /// No description provided for @stepIntensiveListening.
  ///
  /// In en, this message translates to:
  /// **'Listen sentence by sentence'**
  String get stepIntensiveListening;

  /// No description provided for @stepIntensiveListeningDesc.
  ///
  /// In en, this message translates to:
  /// **'Listen sentence by sentence with automatic pauses.For challenging sentences, tap “Unclear” to save them and view AI analysis.'**
  String get stepIntensiveListeningDesc;

  /// No description provided for @stepShadowing.
  ///
  /// In en, this message translates to:
  /// **'Listen & Repeat'**
  String get stepShadowing;

  /// No description provided for @stepShadowingDesc.
  ///
  /// In en, this message translates to:
  /// **'Repeat your saved sentences.By default, each sentence is played three times.'**
  String get stepShadowingDesc;

  /// No description provided for @stepRetelling.
  ///
  /// In en, this message translates to:
  /// **'Listen & Retell'**
  String get stepRetelling;

  /// No description provided for @stepRetellingDesc.
  ///
  /// In en, this message translates to:
  /// **'Listen and Retell segment by segment. Follow the original transcript or retell it in your own words'**
  String get stepRetellingDesc;

  /// No description provided for @stepFullTextRetelling.
  ///
  /// In en, this message translates to:
  /// **'Full Text Retelling'**
  String get stepFullTextRetelling;

  /// The warm-up listening button above the First Round section, guiding users to free-listen before intensive listening
  ///
  /// In en, this message translates to:
  /// **'Warm-up Listening'**
  String get warmUpCardTitle;

  /// Warm-up listening button description, telling users to just grab the gist on a free listening
  ///
  /// In en, this message translates to:
  /// **'Listen once to get the main idea. You don\'t need to catch every word.'**
  String get warmUpCardSubtitle;

  /// Badge on the warm-up listening button, marking it as recommended to do first
  ///
  /// In en, this message translates to:
  /// **'Recommended First'**
  String get warmUpCardBadge;

  /// No description provided for @reviewRound0.
  ///
  /// In en, this message translates to:
  /// **'Review 1'**
  String get reviewRound0;

  /// No description provided for @reviewRound1.
  ///
  /// In en, this message translates to:
  /// **'Review 2'**
  String get reviewRound1;

  /// No description provided for @reviewRound2.
  ///
  /// In en, this message translates to:
  /// **'Review 3'**
  String get reviewRound2;

  /// No description provided for @reviewRound4.
  ///
  /// In en, this message translates to:
  /// **'Review 4'**
  String get reviewRound4;

  /// No description provided for @reviewRound7.
  ///
  /// In en, this message translates to:
  /// **'Review 5'**
  String get reviewRound7;

  /// No description provided for @reviewRound14.
  ///
  /// In en, this message translates to:
  /// **'Review 6'**
  String get reviewRound14;

  /// No description provided for @reviewRound28.
  ///
  /// In en, this message translates to:
  /// **'Review 7'**
  String get reviewRound28;

  /// No description provided for @reviewUnlockIn.
  ///
  /// In en, this message translates to:
  /// **'Unlocks in {days} days'**
  String reviewUnlockIn(int days);

  /// No description provided for @reviewUnlockInHours.
  ///
  /// In en, this message translates to:
  /// **'Unlocks in {hours} hours'**
  String reviewUnlockInHours(int hours);

  /// Button on the learning plan page to immediately unlock the locked current review round
  ///
  /// In en, this message translates to:
  /// **'Unlock now'**
  String get unlockReviewNow;

  /// No description provided for @startLearning.
  ///
  /// In en, this message translates to:
  /// **'Start practicing'**
  String get startLearning;

  /// No description provided for @continueLearning.
  ///
  /// In en, this message translates to:
  /// **'Continue practicing'**
  String get continueLearning;

  /// No description provided for @learningInProgress.
  ///
  /// In en, this message translates to:
  /// **'In Progress'**
  String get learningInProgress;

  /// No description provided for @learningCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get learningCompleted;

  /// No description provided for @learningNotStarted.
  ///
  /// In en, this message translates to:
  /// **'Not started'**
  String get learningNotStarted;

  /// No description provided for @reviewReady.
  ///
  /// In en, this message translates to:
  /// **'Ready to review'**
  String get reviewReady;

  /// No description provided for @blindListenBriefingTitle.
  ///
  /// In en, this message translates to:
  /// **'Listen without subtitles'**
  String get blindListenBriefingTitle;

  /// No description provided for @blindListenBriefingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'First Round - Listen without subtitles'**
  String get blindListenBriefingSubtitle;

  /// No description provided for @blindListenBriefingReviewSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Review {round} - Listen without subtitles'**
  String blindListenBriefingReviewSubtitle(int round);

  /// No description provided for @blindListenBriefingTip.
  ///
  /// In en, this message translates to:
  /// **'Challenge yourself: listen without subtitles and get the gist'**
  String get blindListenBriefingTip;

  /// No description provided for @startPractice.
  ///
  /// In en, this message translates to:
  /// **'Start Practicing'**
  String get startPractice;

  /// No description provided for @blindListenAppBarTitle.
  ///
  /// In en, this message translates to:
  /// **'Listen without subtitles'**
  String get blindListenAppBarTitle;

  /// No description provided for @blindListenComplete.
  ///
  /// In en, this message translates to:
  /// **'Listening without subtitles Complete'**
  String get blindListenComplete;

  /// No description provided for @blindListenPassInfo.
  ///
  /// In en, this message translates to:
  /// **'Listened {count} time(s)'**
  String blindListenPassInfo(int count);

  /// No description provided for @selectDifficulty.
  ///
  /// In en, this message translates to:
  /// **'How difficult was this?'**
  String get selectDifficulty;

  /// No description provided for @selectDifficultyRequired.
  ///
  /// In en, this message translates to:
  /// **'Select a difficulty to continue'**
  String get selectDifficultyRequired;

  /// No description provided for @listenAgain.
  ///
  /// In en, this message translates to:
  /// **'Listen Again'**
  String get listenAgain;

  /// No description provided for @practiceAgain.
  ///
  /// In en, this message translates to:
  /// **'Practice Again'**
  String get practiceAgain;

  /// No description provided for @nextStage.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get nextStage;

  /// No description provided for @skipCountdown.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get skipCountdown;

  /// No description provided for @audioDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration: {duration}'**
  String audioDuration(String duration);

  /// No description provided for @estimatedMinutes.
  ///
  /// In en, this message translates to:
  /// **'Est. {minutes} min'**
  String estimatedMinutes(int minutes);

  /// No description provided for @estimatedLessThanOneMinute.
  ///
  /// In en, this message translates to:
  /// **'Est. < 1 min'**
  String get estimatedLessThanOneMinute;

  /// No description provided for @exitBlindListenTitle.
  ///
  /// In en, this message translates to:
  /// **'Exit Listening?'**
  String get exitBlindListenTitle;

  /// No description provided for @exitBlindListenMessage.
  ///
  /// In en, this message translates to:
  /// **'Audio is still playing. Are you sure you want to exit?'**
  String get exitBlindListenMessage;

  /// No description provided for @confirmExit.
  ///
  /// In en, this message translates to:
  /// **'Exit'**
  String get confirmExit;

  /// No description provided for @library.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get library;

  /// No description provided for @myLibrary.
  ///
  /// In en, this message translates to:
  /// **'My Library'**
  String get myLibrary;

  /// No description provided for @collectionsTab.
  ///
  /// In en, this message translates to:
  /// **'Collections'**
  String get collectionsTab;

  /// No description provided for @audioTab.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get audioTab;

  /// No description provided for @manageCollections.
  ///
  /// In en, this message translates to:
  /// **'Manage Collections'**
  String get manageCollections;

  /// No description provided for @noAudioItems.
  ///
  /// In en, this message translates to:
  /// **'No audio files yet'**
  String get noAudioItems;

  /// No description provided for @noAudioItemsHint.
  ///
  /// In en, this message translates to:
  /// **'Import audio files to start practicing'**
  String get noAudioItemsHint;

  /// No description provided for @done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// No description provided for @sortAudio.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get sortAudio;

  /// No description provided for @deleteLearningDataKeepFileHint.
  ///
  /// In en, this message translates to:
  /// **'Learning records and saved sentences and vocabulary will also be deleted. This cannot be undone. The media file will be kept.'**
  String get deleteLearningDataKeepFileHint;

  /// No description provided for @uploadTranscript.
  ///
  /// In en, this message translates to:
  /// **'Upload Subtitles'**
  String get uploadTranscript;

  /// No description provided for @replaceTranscriptTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace Subtitles'**
  String get replaceTranscriptTitle;

  /// No description provided for @replaceTranscriptMessage.
  ///
  /// In en, this message translates to:
  /// **'A subtitle file already exists. Do you want to replace it?'**
  String get replaceTranscriptMessage;

  /// No description provided for @replace.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get replace;

  /// No description provided for @sentenceCountLabel.
  ///
  /// In en, this message translates to:
  /// **'{count} sentences'**
  String sentenceCountLabel(int count);

  /// No description provided for @wordCountLabel.
  ///
  /// In en, this message translates to:
  /// **'{count} words'**
  String wordCountLabel(int count);

  /// No description provided for @noTranscriptWarning.
  ///
  /// In en, this message translates to:
  /// **'This audio has no subtitles yet'**
  String get noTranscriptWarning;

  /// No description provided for @intensiveListenAppBarTitle.
  ///
  /// In en, this message translates to:
  /// **'Listen sentence by sentence'**
  String get intensiveListenAppBarTitle;

  /// No description provided for @intensiveListenProgress.
  ///
  /// In en, this message translates to:
  /// **'Sentence {current}/{total}'**
  String intensiveListenProgress(int current, int total);

  /// No description provided for @intensiveListenPeek.
  ///
  /// In en, this message translates to:
  /// **'Peek at subtitles'**
  String get intensiveListenPeek;

  /// No description provided for @intensiveListenHideSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Hide subtitles'**
  String get intensiveListenHideSubtitle;

  /// No description provided for @intensiveListenUnclear.
  ///
  /// In en, this message translates to:
  /// **'Unclear'**
  String get intensiveListenUnclear;

  /// No description provided for @intensiveListenAutoMarkedDifficult.
  ///
  /// In en, this message translates to:
  /// **'Auto-save, tap to undo'**
  String get intensiveListenAutoMarkedDifficult;

  /// No description provided for @intensiveListenMarkedDifficult.
  ///
  /// In en, this message translates to:
  /// **'Unsave'**
  String get intensiveListenMarkedDifficult;

  /// No description provided for @intensiveListenNotDifficult.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get intensiveListenNotDifficult;

  /// No description provided for @aiTranslation.
  ///
  /// In en, this message translates to:
  /// **'Translation'**
  String get aiTranslation;

  /// No description provided for @aiAnalysis.
  ///
  /// In en, this message translates to:
  /// **'Analysis'**
  String get aiAnalysis;

  /// No description provided for @aiLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load, tap to retry'**
  String get aiLoadFailed;

  /// No description provided for @aiTranslationFailed.
  ///
  /// In en, this message translates to:
  /// **'Translation failed, please retry'**
  String get aiTranslationFailed;

  /// No description provided for @aiAnalysisFailed.
  ///
  /// In en, this message translates to:
  /// **'Analysis failed, please retry'**
  String get aiAnalysisFailed;

  /// No description provided for @aiRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get aiRetry;

  /// No description provided for @aiGrammar.
  ///
  /// In en, this message translates to:
  /// **'Grammar'**
  String get aiGrammar;

  /// No description provided for @aiVocabulary.
  ///
  /// In en, this message translates to:
  /// **'Key Vocabulary'**
  String get aiVocabulary;

  /// No description provided for @aiListening.
  ///
  /// In en, this message translates to:
  /// **'Listening tips'**
  String get aiListening;

  /// No description provided for @intensiveListenWordDictNotFound.
  ///
  /// In en, this message translates to:
  /// **'Word not found in dictionary'**
  String get intensiveListenWordDictNotFound;

  /// No description provided for @intensiveListenCompleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Listening sentence by sentence Complete'**
  String get intensiveListenCompleteTitle;

  /// No description provided for @intensiveListenCompleteHint.
  ///
  /// In en, this message translates to:
  /// **'Keep reviewing with spaced repetition to fully master it.'**
  String get intensiveListenCompleteHint;

  /// No description provided for @statSentences.
  ///
  /// In en, this message translates to:
  /// **'Sentences'**
  String get statSentences;

  /// No description provided for @statDifficultSentences.
  ///
  /// In en, this message translates to:
  /// **'challenging'**
  String get statDifficultSentences;

  /// No description provided for @statParagraphs.
  ///
  /// In en, this message translates to:
  /// **'Segments'**
  String get statParagraphs;

  /// No description provided for @exitIntensiveListenTitle.
  ///
  /// In en, this message translates to:
  /// **'Exit Listening sentence by sentence?'**
  String get exitIntensiveListenTitle;

  /// No description provided for @exitIntensiveListenMessage.
  ///
  /// In en, this message translates to:
  /// **'Your progress will be saved. You can continue where you left off.'**
  String get exitIntensiveListenMessage;

  /// No description provided for @intensiveListenBriefingTitle.
  ///
  /// In en, this message translates to:
  /// **'Listen sentence by sentence'**
  String get intensiveListenBriefingTitle;

  /// No description provided for @intensiveListenBriefingTip.
  ///
  /// In en, this message translates to:
  /// **'Listen sentence by sentence. Tap \'Unclear\' to view transcript and analysis.'**
  String get intensiveListenBriefingTip;

  /// No description provided for @intensiveListenScopeLabel.
  ///
  /// In en, this message translates to:
  /// **'Listening Scope'**
  String get intensiveListenScopeLabel;

  /// No description provided for @exitWithoutResumePointMessage.
  ///
  /// In en, this message translates to:
  /// **'This practice scope keeps no resume point. Next time starts from the beginning.'**
  String get exitWithoutResumePointMessage;

  /// No description provided for @intensiveListenBriefingSentenceCount.
  ///
  /// In en, this message translates to:
  /// **'{count} sentences'**
  String intensiveListenBriefingSentenceCount(int count);

  /// No description provided for @intensiveListenNoSubtitle.
  ///
  /// In en, this message translates to:
  /// **'No Subtitles Available'**
  String get intensiveListenNoSubtitle;

  /// No description provided for @intensiveListenNoSubtitleMessage.
  ///
  /// In en, this message translates to:
  /// **'This audio has no subtitles. Please upload a subtitle file first.'**
  String get intensiveListenNoSubtitleMessage;

  /// No description provided for @practiceModeTitle.
  ///
  /// In en, this message translates to:
  /// **'Practice mode'**
  String get practiceModeTitle;

  /// No description provided for @practiceModeDragHint.
  ///
  /// In en, this message translates to:
  /// **'Slide to choose · Release to apply'**
  String get practiceModeDragHint;

  /// No description provided for @practiceModeBlindListening.
  ///
  /// In en, this message translates to:
  /// **'Listen Only'**
  String get practiceModeBlindListening;

  /// No description provided for @practiceModeFullDictation.
  ///
  /// In en, this message translates to:
  /// **'Full Dictation'**
  String get practiceModeFullDictation;

  /// No description provided for @practiceModeTypedCloze.
  ///
  /// In en, this message translates to:
  /// **'Gap-fill Dictation'**
  String get practiceModeTypedCloze;

  /// No description provided for @practiceModeWordBankCloze.
  ///
  /// In en, this message translates to:
  /// **'Word Bank Dictation'**
  String get practiceModeWordBankCloze;

  /// No description provided for @practiceModeBlindListeningDesc.
  ///
  /// In en, this message translates to:
  /// **'Listen without the text. Peek whenever you need to.'**
  String get practiceModeBlindListeningDesc;

  /// No description provided for @practiceModeFullDictationDesc.
  ///
  /// In en, this message translates to:
  /// **'Type the whole sentence. Playback stays on the current sentence.'**
  String get practiceModeFullDictationDesc;

  /// No description provided for @practiceModeTypedClozeDesc.
  ///
  /// In en, this message translates to:
  /// **'Type the missing words. Playback stays on the current sentence.'**
  String get practiceModeTypedClozeDesc;

  /// No description provided for @practiceModeWordBankClozeDesc.
  ///
  /// In en, this message translates to:
  /// **'Pick the missing words. Playback stays on the current sentence.'**
  String get practiceModeWordBankClozeDesc;

  /// No description provided for @practiceModeWordBankClozeCaution.
  ///
  /// In en, this message translates to:
  /// **'Word bank dictation can give you a false sense of comprehension. Try gap-fill or full dictation instead.'**
  String get practiceModeWordBankClozeCaution;

  /// No description provided for @dictationBlankRatio.
  ///
  /// In en, this message translates to:
  /// **'Blank ratio'**
  String get dictationBlankRatio;

  /// No description provided for @dictationBlankRatioHint.
  ///
  /// In en, this message translates to:
  /// **'Up to {count} blanks per sentence'**
  String dictationBlankRatioHint(int count);

  /// No description provided for @dictationInputHint.
  ///
  /// In en, this message translates to:
  /// **'Type what you hear'**
  String get dictationInputHint;

  /// No description provided for @dictationBlankLabel.
  ///
  /// In en, this message translates to:
  /// **'Blank {index}'**
  String dictationBlankLabel(int index);

  /// No description provided for @dictationCheck.
  ///
  /// In en, this message translates to:
  /// **'Check'**
  String get dictationCheck;

  /// No description provided for @dictationShowAnswer.
  ///
  /// In en, this message translates to:
  /// **'Show answer'**
  String get dictationShowAnswer;

  /// No description provided for @dictationRestart.
  ///
  /// In en, this message translates to:
  /// **'Redo'**
  String get dictationRestart;

  /// No description provided for @dictationScore.
  ///
  /// In en, this message translates to:
  /// **'{correct}/{total} words correct'**
  String dictationScore(int correct, int total);

  /// No description provided for @dictationAllCorrect.
  ///
  /// In en, this message translates to:
  /// **'All correct'**
  String get dictationAllCorrect;

  /// No description provided for @dictationYourAnswer.
  ///
  /// In en, this message translates to:
  /// **'Your answer'**
  String get dictationYourAnswer;

  /// No description provided for @dictationCorrectAnswer.
  ///
  /// In en, this message translates to:
  /// **'Correct answer'**
  String get dictationCorrectAnswer;

  /// No description provided for @dictationNoWords.
  ///
  /// In en, this message translates to:
  /// **'No words to write in this sentence'**
  String get dictationNoWords;

  /// No description provided for @intensiveListenSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get intensiveListenSettings;

  /// No description provided for @intensiveListenRepeatCount.
  ///
  /// In en, this message translates to:
  /// **'Repeat per sentence'**
  String get intensiveListenRepeatCount;

  /// No description provided for @intensiveListenAnnotationReplayUsesRepeatCount.
  ///
  /// In en, this message translates to:
  /// **'Repeat on explanation page'**
  String get intensiveListenAnnotationReplayUsesRepeatCount;

  /// No description provided for @intensiveListenRepeatCountValue.
  ///
  /// In en, this message translates to:
  /// **'{count} time(s)'**
  String intensiveListenRepeatCountValue(int count);

  /// No description provided for @intensiveListenPauseLabel.
  ///
  /// In en, this message translates to:
  /// **'Pause between sentences'**
  String get intensiveListenPauseLabel;

  /// No description provided for @intensiveListenPauseSmart.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get intensiveListenPauseSmart;

  /// No description provided for @intensiveListenPauseFixed.
  ///
  /// In en, this message translates to:
  /// **'Fixed'**
  String get intensiveListenPauseFixed;

  /// No description provided for @intensiveListenPauseMultiplierMode.
  ///
  /// In en, this message translates to:
  /// **'Multiplier'**
  String get intensiveListenPauseMultiplierMode;

  /// No description provided for @intensiveListenSettingsTemporaryHint.
  ///
  /// In en, this message translates to:
  /// **'Settings are remembered for next time'**
  String get intensiveListenSettingsTemporaryHint;

  /// No description provided for @intensiveListenPauseSmartDesc.
  ///
  /// In en, this message translates to:
  /// **'Auto-adjusted based on difficulty, sentence length, and learning stage'**
  String get intensiveListenPauseSmartDesc;

  /// No description provided for @intensiveListenControlModeAutoDesc.
  ///
  /// In en, this message translates to:
  /// **'Auto-loop, auto-pause, auto-next'**
  String get intensiveListenControlModeAutoDesc;

  /// No description provided for @intensiveListenControlModeManualDesc.
  ///
  /// In en, this message translates to:
  /// **'Repeat as configured, tap next'**
  String get intensiveListenControlModeManualDesc;

  /// No description provided for @intensiveListenPauseMultiplierValue.
  ///
  /// In en, this message translates to:
  /// **'{value}x'**
  String intensiveListenPauseMultiplierValue(String value);

  /// No description provided for @intensiveListenPauseMultiplierLabel.
  ///
  /// In en, this message translates to:
  /// **'Multiplier'**
  String get intensiveListenPauseMultiplierLabel;

  /// No description provided for @difficultyRangeLabel.
  ///
  /// In en, this message translates to:
  /// **'Difficulty level: {min} to {max}'**
  String difficultyRangeLabel(String min, String max);

  /// No description provided for @communityCollectionVocabulary.
  ///
  /// In en, this message translates to:
  /// **'{count} words'**
  String communityCollectionVocabulary(String count);

  /// No description provided for @difficultyLabel.
  ///
  /// In en, this message translates to:
  /// **'Difficulty level: {difficulty}'**
  String difficultyLabel(String difficulty);

  /// No description provided for @completeFirstStudy.
  ///
  /// In en, this message translates to:
  /// **'First Round Complete'**
  String get completeFirstStudy;

  /// No description provided for @completeReview.
  ///
  /// In en, this message translates to:
  /// **'Review Complete'**
  String get completeReview;

  /// No description provided for @stepProgressLabel.
  ///
  /// In en, this message translates to:
  /// **'Stage {current}/{total} ({stage})'**
  String stepProgressLabel(int current, int total, String stage);

  /// No description provided for @manageTags.
  ///
  /// In en, this message translates to:
  /// **'Manage Tags'**
  String get manageTags;

  /// No description provided for @noTagsYet.
  ///
  /// In en, this message translates to:
  /// **'No tags yet'**
  String get noTagsYet;

  /// No description provided for @createTag.
  ///
  /// In en, this message translates to:
  /// **'Create Tag'**
  String get createTag;

  /// No description provided for @tagName.
  ///
  /// In en, this message translates to:
  /// **'Tag Name'**
  String get tagName;

  /// No description provided for @enterTagName.
  ///
  /// In en, this message translates to:
  /// **'Enter tag name'**
  String get enterTagName;

  /// No description provided for @selectColor.
  ///
  /// In en, this message translates to:
  /// **'Select Color'**
  String get selectColor;

  /// No description provided for @deleteTag.
  ///
  /// In en, this message translates to:
  /// **'Delete Tag'**
  String get deleteTag;

  /// No description provided for @deleteTagConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete \"{name}\"? It will be removed from all audio files.'**
  String deleteTagConfirm(String name);

  /// No description provided for @listenAndRepeatAppBarTitle.
  ///
  /// In en, this message translates to:
  /// **'Listen & Repeat'**
  String get listenAndRepeatAppBarTitle;

  /// No description provided for @listenAndRepeatProgress.
  ///
  /// In en, this message translates to:
  /// **'Sentence {current}/{total}'**
  String listenAndRepeatProgress(int current, int total);

  /// No description provided for @listenAndRepeatListenHint.
  ///
  /// In en, this message translates to:
  /// **'Listen, then repeat'**
  String get listenAndRepeatListenHint;

  /// No description provided for @listenAndRepeatRecordingInProgress.
  ///
  /// In en, this message translates to:
  /// **'Recording...'**
  String get listenAndRepeatRecordingInProgress;

  /// No description provided for @listenAndRepeatAnalyzing.
  ///
  /// In en, this message translates to:
  /// **'Analyzing...'**
  String get listenAndRepeatAnalyzing;

  /// No description provided for @listenAndRepeatRatingPerfect.
  ///
  /// In en, this message translates to:
  /// **'Perfect!'**
  String get listenAndRepeatRatingPerfect;

  /// No description provided for @listenAndRepeatRatingExcellent.
  ///
  /// In en, this message translates to:
  /// **'Excellent'**
  String get listenAndRepeatRatingExcellent;

  /// No description provided for @listenAndRepeatRatingGood.
  ///
  /// In en, this message translates to:
  /// **'Good'**
  String get listenAndRepeatRatingGood;

  /// No description provided for @listenAndRepeatRatingFair.
  ///
  /// In en, this message translates to:
  /// **'Fair'**
  String get listenAndRepeatRatingFair;

  /// No description provided for @listenAndRepeatRatingKeepGoing.
  ///
  /// In en, this message translates to:
  /// **'Keep going'**
  String get listenAndRepeatRatingKeepGoing;

  /// No description provided for @listenAndRepeatRecognitionNoEnglish.
  ///
  /// In en, this message translates to:
  /// **'No spoken English detected'**
  String get listenAndRepeatRecognitionNoEnglish;

  /// No description provided for @listenAndRepeatRecognitionPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Microphone or speech recognition permission is required.'**
  String get listenAndRepeatRecognitionPermissionDenied;

  /// No description provided for @listenAndRepeatRecognitionUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Speech recognition is unavailable on this device.'**
  String get listenAndRepeatRecognitionUnavailable;

  /// No description provided for @listenAndRepeatRecognitionError.
  ///
  /// In en, this message translates to:
  /// **'Recognition error'**
  String get listenAndRepeatRecognitionError;

  /// No description provided for @recordingRatingFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t score this. Your recording is saved.'**
  String get recordingRatingFailed;

  /// No description provided for @recordingFailedRetry.
  ///
  /// In en, this message translates to:
  /// **'Recording failed. Please try again.'**
  String get recordingFailedRetry;

  /// No description provided for @listenAndRepeatRecordingOnly.
  ///
  /// In en, this message translates to:
  /// **'Recording'**
  String get listenAndRepeatRecordingOnly;

  /// No description provided for @listenAndRepeatCompleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Listen & Repeat Complete'**
  String get listenAndRepeatCompleteTitle;

  /// No description provided for @exitListenAndRepeatTitle.
  ///
  /// In en, this message translates to:
  /// **'Exit Listen & Repeat?'**
  String get exitListenAndRepeatTitle;

  /// No description provided for @exitListenAndRepeatMessage.
  ///
  /// In en, this message translates to:
  /// **'Your progress will be saved. You can continue where you left off.'**
  String get exitListenAndRepeatMessage;

  /// No description provided for @listenAndRepeatBriefingTitle.
  ///
  /// In en, this message translates to:
  /// **'Listen & Repeat'**
  String get listenAndRepeatBriefingTitle;

  /// No description provided for @listenAndRepeatBriefingTip.
  ///
  /// In en, this message translates to:
  /// **'Listen first, then repeat during the pause. By default, each saved sentence will be played three times.'**
  String get listenAndRepeatBriefingTip;

  /// No description provided for @listenAndRepeatScopeLabel.
  ///
  /// In en, this message translates to:
  /// **'Repeat Scope'**
  String get listenAndRepeatScopeLabel;

  /// No description provided for @listenAndRepeatScopeFullText.
  ///
  /// In en, this message translates to:
  /// **'Full Text'**
  String get listenAndRepeatScopeFullText;

  /// No description provided for @listenAndRepeatScopeDifficultOnly.
  ///
  /// In en, this message translates to:
  /// **'Saved Only'**
  String get listenAndRepeatScopeDifficultOnly;

  /// No description provided for @listenAndRepeatNoDifficultYetHint.
  ///
  /// In en, this message translates to:
  /// **'No difficult sentences yet. Finish \"Listen sentence by sentence\" to mark some first, or set the repeat scope to \"Full Text\".'**
  String get listenAndRepeatNoDifficultYetHint;

  /// No description provided for @listenAndRepeatNoSavedSentencesNoNeed.
  ///
  /// In en, this message translates to:
  /// **'No saved sentences'**
  String get listenAndRepeatNoSavedSentencesNoNeed;

  /// No description provided for @listenAndRepeatBriefingSentenceCount.
  ///
  /// In en, this message translates to:
  /// **'{count} sentences'**
  String listenAndRepeatBriefingSentenceCount(int count);

  /// No description provided for @listenAndRepeatBriefingDifficultCount.
  ///
  /// In en, this message translates to:
  /// **'{count} saved sentences'**
  String listenAndRepeatBriefingDifficultCount(int count);

  /// No description provided for @listenAndRepeatBriefingPlayCount.
  ///
  /// In en, this message translates to:
  /// **'{count} plays per sentence'**
  String listenAndRepeatBriefingPlayCount(int count);

  /// No description provided for @listenAndRepeatSettings.
  ///
  /// In en, this message translates to:
  /// **'Repeat Settings'**
  String get listenAndRepeatSettings;

  /// No description provided for @listenAndRepeatSettingsTemporaryHint.
  ///
  /// In en, this message translates to:
  /// **'Settings apply to this session only'**
  String get listenAndRepeatSettingsTemporaryHint;

  /// No description provided for @listenAndRepeatControlModeLabel.
  ///
  /// In en, this message translates to:
  /// **'Control Mode'**
  String get listenAndRepeatControlModeLabel;

  /// No description provided for @listenAndRepeatControlModeAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get listenAndRepeatControlModeAuto;

  /// No description provided for @listenAndRepeatControlModeManual.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get listenAndRepeatControlModeManual;

  /// No description provided for @listenAndRepeatControlModeAutoDesc.
  ///
  /// In en, this message translates to:
  /// **'Auto-record, auto-pause, auto-play next'**
  String get listenAndRepeatControlModeAutoDesc;

  /// No description provided for @listenAndRepeatControlModeManualDesc.
  ///
  /// In en, this message translates to:
  /// **'Tap to record, tap to pause, tap to play the next sentence'**
  String get listenAndRepeatControlModeManualDesc;

  /// No description provided for @listenAndRepeatPauseSmartDesc.
  ///
  /// In en, this message translates to:
  /// **'Automatically adjusted based on difficulty, sentence length, and learning stage'**
  String get listenAndRepeatPauseSmartDesc;

  /// No description provided for @sentenceDuration.
  ///
  /// In en, this message translates to:
  /// **'{duration}s'**
  String sentenceDuration(String duration);

  /// No description provided for @difficultSentenceCount.
  ///
  /// In en, this message translates to:
  /// **'{count} challenging sentences'**
  String difficultSentenceCount(int count);

  /// No description provided for @intensiveListenPassInfo.
  ///
  /// In en, this message translates to:
  /// **'Practiced {count}x'**
  String intensiveListenPassInfo(int count);

  /// No description provided for @shadowingPassInfo.
  ///
  /// In en, this message translates to:
  /// **'Practiced {count}x'**
  String shadowingPassInfo(int count);

  /// No description provided for @retellBriefingTitle.
  ///
  /// In en, this message translates to:
  /// **'Listen & Retell'**
  String get retellBriefingTitle;

  /// No description provided for @retellBriefingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Listen and retell segment by segment. Follow the original transcript or use your own words. Visible words help you recall what you heard.'**
  String get retellBriefingSubtitle;

  /// No description provided for @retellBriefingSentenceLevel.
  ///
  /// In en, this message translates to:
  /// **'Per Sentence'**
  String get retellBriefingSentenceLevel;

  /// No description provided for @retellTitle.
  ///
  /// In en, this message translates to:
  /// **'Listen & Retell'**
  String get retellTitle;

  /// No description provided for @retellParagraphProgress.
  ///
  /// In en, this message translates to:
  /// **'Segment {current}/{total}'**
  String retellParagraphProgress(int current, int total);

  /// No description provided for @retellParagraphDuration.
  ///
  /// In en, this message translates to:
  /// **'{duration}s'**
  String retellParagraphDuration(String duration);

  /// No description provided for @durationMinutesSeconds.
  ///
  /// In en, this message translates to:
  /// **'{minutes}m {seconds}s'**
  String durationMinutesSeconds(int minutes, int seconds);

  /// No description provided for @retellPreListenHint.
  ///
  /// In en, this message translates to:
  /// **'Listen first, then retell'**
  String get retellPreListenHint;

  /// No description provided for @retellListeningPhase.
  ///
  /// In en, this message translates to:
  /// **'Listen closely...'**
  String get retellListeningPhase;

  /// No description provided for @retellCompleteFreePlay.
  ///
  /// In en, this message translates to:
  /// **'Practice Complete'**
  String get retellCompleteFreePlay;

  /// No description provided for @retellCompleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Listen & Retell Complete'**
  String get retellCompleteTitle;

  /// No description provided for @retellPracticeAgain.
  ///
  /// In en, this message translates to:
  /// **'Practice Again'**
  String get retellPracticeAgain;

  /// No description provided for @retellExitConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Exit Listen & Retell?'**
  String get retellExitConfirmTitle;

  /// No description provided for @retellExitConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'Current segment progress will be saved.'**
  String get retellExitConfirmMessage;

  /// No description provided for @retellDisplayKeywordsOnly.
  ///
  /// In en, this message translates to:
  /// **'Partial'**
  String get retellDisplayKeywordsOnly;

  /// No description provided for @retellDisplayShowAll.
  ///
  /// In en, this message translates to:
  /// **'Visible'**
  String get retellDisplayShowAll;

  /// No description provided for @retellDisplayHideAll.
  ///
  /// In en, this message translates to:
  /// **'Hidden'**
  String get retellDisplayHideAll;

  /// No description provided for @retellDisplayHide.
  ///
  /// In en, this message translates to:
  /// **'Hidden'**
  String get retellDisplayHide;

  /// No description provided for @retellDisplayShow.
  ///
  /// In en, this message translates to:
  /// **'Visible'**
  String get retellDisplayShow;

  /// No description provided for @retellDisplayOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get retellDisplayOriginal;

  /// No description provided for @retellDisplayTranslation.
  ///
  /// In en, this message translates to:
  /// **'Translation'**
  String get retellDisplayTranslation;

  /// No description provided for @retellPromptLanguage.
  ///
  /// In en, this message translates to:
  /// **'Retell with'**
  String get retellPromptLanguage;

  /// No description provided for @retellPromptLanguageOriginal.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get retellPromptLanguageOriginal;

  /// No description provided for @retellPromptLanguageTranslation.
  ///
  /// In en, this message translates to:
  /// **'Translation'**
  String get retellPromptLanguageTranslation;

  /// No description provided for @retellPromptLanguageTranslationDesc.
  ///
  /// In en, this message translates to:
  /// **'Shows the AI translation instead of the English text, so you can retell in English from the translation.'**
  String get retellPromptLanguageTranslationDesc;

  /// No description provided for @sentenceTranslationLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Translation failed. Tap to retry.'**
  String get sentenceTranslationLoadFailed;

  /// No description provided for @sentenceTranslationQuotaExceeded.
  ///
  /// In en, this message translates to:
  /// **'Not enough AI credits. Tap to upgrade.'**
  String get sentenceTranslationQuotaExceeded;

  /// No description provided for @retellSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Retell Settings'**
  String get retellSettingsTitle;

  /// No description provided for @retellAutoPlaybackPromptTitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-play your recording after retelling?'**
  String get retellAutoPlaybackPromptTitle;

  /// No description provided for @retellAutoPlaybackPromptMessage.
  ///
  /// In en, this message translates to:
  /// **'When enabled, your recording plays automatically after each retelling so you can review your pronunciation right away. You can change this anytime in Settings.'**
  String get retellAutoPlaybackPromptMessage;

  /// No description provided for @retellAutoPlaybackKeepOff.
  ///
  /// In en, this message translates to:
  /// **'Not Now'**
  String get retellAutoPlaybackKeepOff;

  /// No description provided for @retellAutoPlaybackEnable.
  ///
  /// In en, this message translates to:
  /// **'Enable'**
  String get retellAutoPlaybackEnable;

  /// No description provided for @listenAndRepeatAutoPlaybackPromptTitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-play your recording after shadowing?'**
  String get listenAndRepeatAutoPlaybackPromptTitle;

  /// No description provided for @listenAndRepeatAutoPlaybackPromptMessage.
  ///
  /// In en, this message translates to:
  /// **'When enabled, your recording plays automatically after you repeat each sentence so you can review your pronunciation right away. You can change this anytime in Settings.'**
  String get listenAndRepeatAutoPlaybackPromptMessage;

  /// No description provided for @retellRepeatCount.
  ///
  /// In en, this message translates to:
  /// **'Repeat per segment'**
  String get retellRepeatCount;

  /// No description provided for @retellPauseMode.
  ///
  /// In en, this message translates to:
  /// **'Pause between segments'**
  String get retellPauseMode;

  /// No description provided for @retellPassInfo.
  ///
  /// In en, this message translates to:
  /// **'Practiced {count}x'**
  String retellPassInfo(int count);

  /// No description provided for @retellKeywordMethod.
  ///
  /// In en, this message translates to:
  /// **'Visible words'**
  String get retellKeywordMethod;

  /// No description provided for @retellKeywordMethodOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get retellKeywordMethodOff;

  /// No description provided for @retellKeywordMethodRandom.
  ///
  /// In en, this message translates to:
  /// **'Random'**
  String get retellKeywordMethodRandom;

  /// No description provided for @retellKeywordMethodAi.
  ///
  /// In en, this message translates to:
  /// **'AI'**
  String get retellKeywordMethodAi;

  /// No description provided for @retellKeywordMethodAiComingSoon.
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get retellKeywordMethodAiComingSoon;

  /// No description provided for @retellKeywordRatio.
  ///
  /// In en, this message translates to:
  /// **'Visible Words'**
  String get retellKeywordRatio;

  /// No description provided for @pauseModeSmart.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get pauseModeSmart;

  /// No description provided for @pauseModeFixed.
  ///
  /// In en, this message translates to:
  /// **'Fixed'**
  String get pauseModeFixed;

  /// No description provided for @pauseModeMultiplier.
  ///
  /// In en, this message translates to:
  /// **'Multiplier'**
  String get pauseModeMultiplier;

  /// No description provided for @fixedPauseSeconds.
  ///
  /// In en, this message translates to:
  /// **'Fixed pause'**
  String get fixedPauseSeconds;

  /// No description provided for @pauseMultiplier.
  ///
  /// In en, this message translates to:
  /// **'Multiplier'**
  String get pauseMultiplier;

  /// No description provided for @settingsSessionOnly.
  ///
  /// In en, this message translates to:
  /// **'Settings apply to current session only'**
  String get settingsSessionOnly;

  /// No description provided for @reviewDifficultPracticeTitle.
  ///
  /// In en, this message translates to:
  /// **'Practice saved sentences'**
  String get reviewDifficultPracticeTitle;

  /// No description provided for @reviewBlindListenDesc.
  ///
  /// In en, this message translates to:
  /// **'Listen again to feel how your comprehension has improved'**
  String get reviewBlindListenDesc;

  /// No description provided for @reviewDifficultPracticeDesc.
  ///
  /// In en, this message translates to:
  /// **'Relisten to saved sentences and repeat the ones you still struggle with'**
  String get reviewDifficultPracticeDesc;

  /// No description provided for @reviewRetellParagraphDesc.
  ///
  /// In en, this message translates to:
  /// **'Retell again to improve comprehension and expression'**
  String get reviewRetellParagraphDesc;

  /// No description provided for @reviewRetellSummaryDesc.
  ///
  /// In en, this message translates to:
  /// **'Summarize the full text, grasp its overall flow, and check how well you have learned it.'**
  String get reviewRetellSummaryDesc;

  /// No description provided for @reviewBriefingTipDifficultPractice.
  ///
  /// In en, this message translates to:
  /// **'Listen without subtitles first, then practice the sentences you still struggle with.'**
  String get reviewBriefingTipDifficultPractice;

  /// No description provided for @reviewBriefingTipRetellSummary.
  ///
  /// In en, this message translates to:
  /// **'Summarize the full audio in 3-5 sentences.'**
  String get reviewBriefingTipRetellSummary;

  /// No description provided for @reviewDifficultPracticeProgress.
  ///
  /// In en, this message translates to:
  /// **'Sentence {current}/{total}'**
  String reviewDifficultPracticeProgress(int current, int total);

  /// No description provided for @reviewDifficultPracticeCompleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Saved Sentences Practice Complete'**
  String get reviewDifficultPracticeCompleteTitle;

  /// No description provided for @reviewDifficultPracticeNone.
  ///
  /// In en, this message translates to:
  /// **'No saved sentences to practice. Auto-completed.'**
  String get reviewDifficultPracticeNone;

  /// No description provided for @exitReviewDifficultPracticeTitle.
  ///
  /// In en, this message translates to:
  /// **'Exit Practice?'**
  String get exitReviewDifficultPracticeTitle;

  /// No description provided for @exitReviewDifficultPracticeConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'Your progress will be saved and you can continue next time.'**
  String get exitReviewDifficultPracticeConfirmMessage;

  /// No description provided for @downloadErrorStorage.
  ///
  /// In en, this message translates to:
  /// **'Not enough storage. Free up space and retry.'**
  String get downloadErrorStorage;

  /// No description provided for @downloadErrorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network error. Check your connection and retry.'**
  String get downloadErrorNetwork;

  /// No description provided for @downloadErrorCorrupted.
  ///
  /// In en, this message translates to:
  /// **'Downloaded file verification failed. Please retry.'**
  String get downloadErrorCorrupted;

  /// No description provided for @deleteModel.
  ///
  /// In en, this message translates to:
  /// **'Delete Model ({size})'**
  String deleteModel(String size);

  /// No description provided for @deleteModelAction.
  ///
  /// In en, this message translates to:
  /// **'Delete Model'**
  String get deleteModelAction;

  /// No description provided for @deleteModelConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete Model?'**
  String get deleteModelConfirmTitle;

  /// No description provided for @deleteModelConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'This will free up {size} of storage space.'**
  String deleteModelConfirmMessage(String size);

  /// No description provided for @retryDownload.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retryDownload;

  /// No description provided for @later.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get later;

  /// No description provided for @developer.
  ///
  /// In en, this message translates to:
  /// **'Developer'**
  String get developer;

  /// No description provided for @developerOptionsEnabled.
  ///
  /// In en, this message translates to:
  /// **'Developer options enabled'**
  String get developerOptionsEnabled;

  /// No description provided for @developerOptionsDisable.
  ///
  /// In en, this message translates to:
  /// **'Disable developer options'**
  String get developerOptionsDisable;

  /// No description provided for @timeMachine.
  ///
  /// In en, this message translates to:
  /// **'Time Machine'**
  String get timeMachine;

  /// No description provided for @timeMachineUseSystemTime.
  ///
  /// In en, this message translates to:
  /// **'Use system time'**
  String get timeMachineUseSystemTime;

  /// No description provided for @timeMachineCurrentTime.
  ///
  /// In en, this message translates to:
  /// **'Debug time'**
  String get timeMachineCurrentTime;

  /// No description provided for @timeMachineSelectDate.
  ///
  /// In en, this message translates to:
  /// **'Select date'**
  String get timeMachineSelectDate;

  /// No description provided for @timeMachineSelectTime.
  ///
  /// In en, this message translates to:
  /// **'Select time'**
  String get timeMachineSelectTime;

  /// No description provided for @timeMachineReset.
  ///
  /// In en, this message translates to:
  /// **'Use system time'**
  String get timeMachineReset;

  /// No description provided for @manageSubtitles.
  ///
  /// In en, this message translates to:
  /// **'Manage Subtitles'**
  String get manageSubtitles;

  /// No description provided for @localUpload.
  ///
  /// In en, this message translates to:
  /// **'Local Upload'**
  String get localUpload;

  /// No description provided for @aiTranscription.
  ///
  /// In en, this message translates to:
  /// **'Cloud Transcription'**
  String get aiTranscription;

  /// No description provided for @aiTranscriptionSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Higher accuracy'**
  String get aiTranscriptionSubtitle;

  /// No description provided for @deleteSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Delete Subtitles'**
  String get deleteSubtitle;

  /// No description provided for @startTranscription.
  ///
  /// In en, this message translates to:
  /// **'Start Transcription'**
  String get startTranscription;

  /// No description provided for @alreadyTranscribedWithOption.
  ///
  /// In en, this message translates to:
  /// **'Already transcribed with this option'**
  String get alreadyTranscribedWithOption;

  /// No description provided for @transcriptionUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading...'**
  String get transcriptionUploading;

  /// No description provided for @transcriptionCompressing.
  ///
  /// In en, this message translates to:
  /// **'Compressing audio...'**
  String get transcriptionCompressing;

  /// No description provided for @transcriptionProcessing.
  ///
  /// In en, this message translates to:
  /// **'Transcribing...'**
  String get transcriptionProcessing;

  /// No description provided for @transcriptionComplete.
  ///
  /// In en, this message translates to:
  /// **'Complete!'**
  String get transcriptionComplete;

  /// No description provided for @transcriptionFailed.
  ///
  /// In en, this message translates to:
  /// **'Transcription failed'**
  String get transcriptionFailed;

  /// No description provided for @realtimeAsrUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Real-time transcription could not connect. Please try again.'**
  String get realtimeAsrUnavailable;

  /// No description provided for @transcriptionErrorConnection.
  ///
  /// In en, this message translates to:
  /// **'Unable to connect to server'**
  String get transcriptionErrorConnection;

  /// No description provided for @transcriptionErrorTimeout.
  ///
  /// In en, this message translates to:
  /// **'Request timed out, please retry'**
  String get transcriptionErrorTimeout;

  /// No description provided for @transcriptionErrorServer.
  ///
  /// In en, this message translates to:
  /// **'Please check the audio and try again later'**
  String get transcriptionErrorServer;

  /// No description provided for @transcriptionErrorUnknown.
  ///
  /// In en, this message translates to:
  /// **'Please check the audio and try again later'**
  String get transcriptionErrorUnknown;

  /// No description provided for @transcriptionErrorCompression.
  ///
  /// In en, this message translates to:
  /// **'Audio compression failed. Please check the audio and try again.'**
  String get transcriptionErrorCompression;

  /// No description provided for @transcriptionErrorCompressedFileTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Compressed file still exceeds 25MB'**
  String get transcriptionErrorCompressedFileTooLarge;

  /// No description provided for @transcriptionErrorAudioNotFound.
  ///
  /// In en, this message translates to:
  /// **'Uploaded audio was not found. Please retry.'**
  String get transcriptionErrorAudioNotFound;

  /// No description provided for @transcriptionErrorAudioExpired.
  ///
  /// In en, this message translates to:
  /// **'Uploaded audio has expired. Please retry.'**
  String get transcriptionErrorAudioExpired;

  /// No description provided for @transcriptionErrorRequestInvalid.
  ///
  /// In en, this message translates to:
  /// **'The transcription request was invalid. Please update the app and retry.'**
  String get transcriptionErrorRequestInvalid;

  /// No description provided for @transcriptionErrorApiDeprecated.
  ///
  /// In en, this message translates to:
  /// **'This app version is no longer supported. Please update the app.'**
  String get transcriptionErrorApiDeprecated;

  /// No description provided for @transcriptionEmptyResult.
  ///
  /// In en, this message translates to:
  /// **'No speech detected'**
  String get transcriptionEmptyResult;

  /// No description provided for @transcriptionEmptyResultHint.
  ///
  /// In en, this message translates to:
  /// **'The audio may contain too much background noise.'**
  String get transcriptionEmptyResultHint;

  /// No description provided for @transcriptionErrorFileTooLarge.
  ///
  /// In en, this message translates to:
  /// **'File too large (max {maxMb}MB)'**
  String transcriptionErrorFileTooLarge(int maxMb);

  /// No description provided for @transcriptionErrorTooLong.
  ///
  /// In en, this message translates to:
  /// **'Audio too long (max {maxMin} minutes)'**
  String transcriptionErrorTooLong(int maxMin);

  /// No description provided for @deleteSubtitleConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete the subtitles?'**
  String get deleteSubtitleConfirm;

  /// No description provided for @deleteSubtitleWarning.
  ///
  /// In en, this message translates to:
  /// **'Deleting the subtitles will also clear all saved sentences and learning progress of this audio.'**
  String get deleteSubtitleWarning;

  /// No description provided for @languageAutoDetect.
  ///
  /// In en, this message translates to:
  /// **'Auto Detect'**
  String get languageAutoDetect;

  /// No description provided for @mixedLanguageNotSupported.
  ///
  /// In en, this message translates to:
  /// **'Mixed-language audio is not supported yet'**
  String get mixedLanguageNotSupported;

  /// No description provided for @selectLanguage.
  ///
  /// In en, this message translates to:
  /// **'Select Language'**
  String get selectLanguage;

  /// No description provided for @autoMergeShortSentences.
  ///
  /// In en, this message translates to:
  /// **'Merge short sentences'**
  String get autoMergeShortSentences;

  /// No description provided for @autoMergeShortSentencesHint.
  ///
  /// In en, this message translates to:
  /// **'Targets 3-7s'**
  String get autoMergeShortSentencesHint;

  /// No description provided for @overwriteExistingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Overwrite existing subtitles?'**
  String get overwriteExistingSubtitle;

  /// No description provided for @overwriteExistingSubtitleMessage.
  ///
  /// In en, this message translates to:
  /// **'This will replace the current subtitles. Continue?'**
  String get overwriteExistingSubtitleMessage;

  /// No description provided for @overwrite.
  ///
  /// In en, this message translates to:
  /// **'Overwrite'**
  String get overwrite;

  /// No description provided for @importCloudSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Import from cloud drive'**
  String get importCloudSubtitle;

  /// No description provided for @downloadPodcastSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Download Podcast Subtitles'**
  String get downloadPodcastSubtitle;

  /// No description provided for @downloadPodcastSubtitleSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Provided by the podcast, no transcription needed'**
  String get downloadPodcastSubtitleSubtitle;

  /// No description provided for @podcastTranscriptReminderTitle.
  ///
  /// In en, this message translates to:
  /// **'Podcast subtitles may be inaccurate'**
  String get podcastTranscriptReminderTitle;

  /// No description provided for @podcastTranscriptReminderMessage.
  ///
  /// In en, this message translates to:
  /// **'Subtitles provided by podcasts vary in quality and may not match the audio. If they are inaccurate, you can use cloud transcription to generate subtitles instead.'**
  String get podcastTranscriptReminderMessage;

  /// No description provided for @podcastTranscriptReminderConfirm.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get podcastTranscriptReminderConfirm;

  /// No description provided for @downloadSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Download Subtitles'**
  String get downloadSubtitle;

  /// No description provided for @downloadSubtitleFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to download subtitles'**
  String get downloadSubtitleFailed;

  /// No description provided for @audioContentEmptyWarning.
  ///
  /// In en, this message translates to:
  /// **'Possibly empty'**
  String get audioContentEmptyWarning;

  /// No description provided for @audioContentDamagedWarning.
  ///
  /// In en, this message translates to:
  /// **'Audio issue'**
  String get audioContentDamagedWarning;

  /// No description provided for @audioContentSilentWarning.
  ///
  /// In en, this message translates to:
  /// **'Possibly silent'**
  String get audioContentSilentWarning;

  /// No description provided for @transcriptionDamagedConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio may be damaged'**
  String get transcriptionDamagedConfirmTitle;

  /// No description provided for @transcriptionDamagedConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'This audio may be damaged or in an incompatible format. Transcribe anyway?'**
  String get transcriptionDamagedConfirmMessage;

  /// No description provided for @transcriptionSilentConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio may be empty'**
  String get transcriptionSilentConfirmTitle;

  /// No description provided for @transcriptionSilentConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'This audio appears to be silent with no speech. Transcribe anyway?'**
  String get transcriptionSilentConfirmMessage;

  /// No description provided for @transcriptionSilentConfirmProceed.
  ///
  /// In en, this message translates to:
  /// **'Transcribe anyway'**
  String get transcriptionSilentConfirmProceed;

  /// No description provided for @transcriptionAudioFileSize.
  ///
  /// In en, this message translates to:
  /// **'File size: {size}'**
  String transcriptionAudioFileSize(Object size);

  /// No description provided for @transcriptionAudioDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration: {duration}'**
  String transcriptionAudioDuration(Object duration);

  /// No description provided for @transcriptionAudioUnknown.
  ///
  /// In en, this message translates to:
  /// **'Not detected'**
  String get transcriptionAudioUnknown;

  /// No description provided for @selectCollection.
  ///
  /// In en, this message translates to:
  /// **'Collection (Optional)'**
  String get selectCollection;

  /// No description provided for @noCollection.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get noCollection;

  /// No description provided for @addSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Add Subtitle'**
  String get addSubtitle;

  /// No description provided for @retryTranscription.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retryTranscription;

  /// Study time in minutes
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String studyTimeMinutes(int minutes);

  /// Study time in hours and minutes
  ///
  /// In en, this message translates to:
  /// **'{hours}h {minutes}m'**
  String studyTimeHoursMinutes(int hours, int minutes);

  /// No description provided for @studyTasks.
  ///
  /// In en, this message translates to:
  /// **'Study Tasks'**
  String get studyTasks;

  /// No description provided for @startButton.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get startButton;

  /// No description provided for @continueButton.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueButton;

  /// No description provided for @streakDays.
  ///
  /// In en, this message translates to:
  /// **'{count}d streak'**
  String streakDays(int count);

  /// No description provided for @studyLookupEntry.
  ///
  /// In en, this message translates to:
  /// **'Lookup'**
  String get studyLookupEntry;

  /// No description provided for @todayStudyTimeShort.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get todayStudyTimeShort;

  /// No description provided for @weekStudyTimeShort.
  ///
  /// In en, this message translates to:
  /// **'This Week'**
  String get weekStudyTimeShort;

  /// No description provided for @readyToReview.
  ///
  /// In en, this message translates to:
  /// **'Ready to Review ({count})'**
  String readyToReview(int count);

  /// No description provided for @upcomingReviews.
  ///
  /// In en, this message translates to:
  /// **'Upcoming Reviews ({count})'**
  String upcomingReviews(int count);

  /// No description provided for @recommendedForYou.
  ///
  /// In en, this message translates to:
  /// **'Recommended for you'**
  String get recommendedForYou;

  /// No description provided for @completedSection.
  ///
  /// In en, this message translates to:
  /// **'Completed Materials ({count})'**
  String completedSection(int count);

  /// No description provided for @noStudyTasks.
  ///
  /// In en, this message translates to:
  /// **'No study tasks yet'**
  String get noStudyTasks;

  /// No description provided for @noStudyTasksHint.
  ///
  /// In en, this message translates to:
  /// **'Import audio files to start practicing.'**
  String get noStudyTasksHint;

  /// No description provided for @goToLibrary.
  ///
  /// In en, this message translates to:
  /// **'Go to Library'**
  String get goToLibrary;

  /// No description provided for @allDoneTitle.
  ///
  /// In en, this message translates to:
  /// **'All done for now!'**
  String get allDoneTitle;

  /// No description provided for @allDoneHint.
  ///
  /// In en, this message translates to:
  /// **'Well Done! Come back later for reviews.'**
  String get allDoneHint;

  /// No description provided for @overdueDays.
  ///
  /// In en, this message translates to:
  /// **'Due {count}d ago'**
  String overdueDays(int count);

  /// No description provided for @overdueHours.
  ///
  /// In en, this message translates to:
  /// **'Due {count}h ago'**
  String overdueHours(int count);

  /// No description provided for @reviewDue.
  ///
  /// In en, this message translates to:
  /// **'Review due'**
  String get reviewDue;

  /// No description provided for @availableInDays.
  ///
  /// In en, this message translates to:
  /// **'in {count}d'**
  String availableInDays(int count);

  /// No description provided for @availableInHours.
  ///
  /// In en, this message translates to:
  /// **'in {count}h'**
  String availableInHours(int count);

  /// No description provided for @subStageLabelFirstLearn.
  ///
  /// In en, this message translates to:
  /// **'First Round - {subStage}'**
  String subStageLabelFirstLearn(String subStage);

  /// No description provided for @subStageLabelReview.
  ///
  /// In en, this message translates to:
  /// **'{reviewName} - {subStage}'**
  String subStageLabelReview(String reviewName, String subStage);

  /// No description provided for @favoritesSentences.
  ///
  /// In en, this message translates to:
  /// **'Sentences'**
  String get favoritesSentences;

  /// No description provided for @favoritesVocabulary.
  ///
  /// In en, this message translates to:
  /// **'Vocabulary'**
  String get favoritesVocabulary;

  /// No description provided for @favoritesNoSentences.
  ///
  /// In en, this message translates to:
  /// **'No saved sentences yet'**
  String get favoritesNoSentences;

  /// No description provided for @favoritesNoSentencesHint.
  ///
  /// In en, this message translates to:
  /// **'Bookmark challenging sentences during listening sentence by sentence or repeating'**
  String get favoritesNoSentencesHint;

  /// No description provided for @favoritesNoVocabulary.
  ///
  /// In en, this message translates to:
  /// **'No saved vocabulary yet'**
  String get favoritesNoVocabulary;

  /// No description provided for @favoritesNoVocabularyHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a word to look it up and save it'**
  String get favoritesNoVocabularyHint;

  /// No description provided for @favoritesItemReview.
  ///
  /// In en, this message translates to:
  /// **'Review'**
  String get favoritesItemReview;

  /// No description provided for @favoritesBookmarkCount.
  ///
  /// In en, this message translates to:
  /// **'{count} sentences'**
  String favoritesBookmarkCount(int count);

  /// No description provided for @undo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undo;

  /// No description provided for @favoritesSaveVocabulary.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get favoritesSaveVocabulary;

  /// No description provided for @favoritesUnsaveVocabulary.
  ///
  /// In en, this message translates to:
  /// **'Unsave'**
  String get favoritesUnsaveVocabulary;

  /// No description provided for @favoritesEditVocabulary.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get favoritesEditVocabulary;

  /// No description provided for @favoritesEditVocabularyLabel.
  ///
  /// In en, this message translates to:
  /// **'Display text'**
  String get favoritesEditVocabularyLabel;

  /// No description provided for @favoritesEditVocabularyEmpty.
  ///
  /// In en, this message translates to:
  /// **'Text cannot be empty'**
  String get favoritesEditVocabularyEmpty;

  /// No description provided for @favoritesEditVocabularyTooLong.
  ///
  /// In en, this message translates to:
  /// **'Up to {max} characters'**
  String favoritesEditVocabularyTooLong(int max);

  /// No description provided for @favoritesAiLookup.
  ///
  /// In en, this message translates to:
  /// **'AI'**
  String get favoritesAiLookup;

  /// No description provided for @bookmarkReviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Review Saved Sentences'**
  String get bookmarkReviewTitle;

  /// No description provided for @bookmarkReviewStart.
  ///
  /// In en, this message translates to:
  /// **'Start Review'**
  String get bookmarkReviewStart;

  /// No description provided for @bookmarkReviewDueCount.
  ///
  /// In en, this message translates to:
  /// **'{count} due for review'**
  String bookmarkReviewDueCount(int count);

  /// No description provided for @bookmarkReviewNothingToReview.
  ///
  /// In en, this message translates to:
  /// **'All Done!'**
  String get bookmarkReviewNothingToReview;

  /// No description provided for @favoriteVocabularyReviewDueCount.
  ///
  /// In en, this message translates to:
  /// **'{count} due for review'**
  String favoriteVocabularyReviewDueCount(int count);

  /// No description provided for @favoriteReviewNothingToReview.
  ///
  /// In en, this message translates to:
  /// **'All Done!'**
  String get favoriteReviewNothingToReview;

  /// No description provided for @bookmarkReviewComplete.
  ///
  /// In en, this message translates to:
  /// **'Review Complete'**
  String get bookmarkReviewComplete;

  /// No description provided for @bookmarkReviewAudioSkipped.
  ///
  /// In en, this message translates to:
  /// **'Audio unavailable, skip this sentence'**
  String get bookmarkReviewAudioSkipped;

  /// No description provided for @bookmarkReviewFromAudio.
  ///
  /// In en, this message translates to:
  /// **'From: {name}'**
  String bookmarkReviewFromAudio(String name);

  /// No description provided for @favoriteSourceMaterialNotFound.
  ///
  /// In en, this message translates to:
  /// **'Source material not found'**
  String get favoriteSourceMaterialNotFound;

  /// No description provided for @bookmarkReviewUnsave.
  ///
  /// In en, this message translates to:
  /// **'Unsave'**
  String get bookmarkReviewUnsave;

  /// No description provided for @bookmarkReviewTapReplay.
  ///
  /// In en, this message translates to:
  /// **'Listen and recall'**
  String get bookmarkReviewTapReplay;

  /// No description provided for @bookmarkReviewLoadingAudio.
  ///
  /// In en, this message translates to:
  /// **'Loading audio…'**
  String get bookmarkReviewLoadingAudio;

  /// No description provided for @bookmarkReviewPlaying.
  ///
  /// In en, this message translates to:
  /// **'Playing'**
  String get bookmarkReviewPlaying;

  /// No description provided for @bookmarkReviewPlayOriginal.
  ///
  /// In en, this message translates to:
  /// **'Listen again'**
  String get bookmarkReviewPlayOriginal;

  /// No description provided for @bookmarkReviewTapRetry.
  ///
  /// In en, this message translates to:
  /// **'Tap to retry'**
  String get bookmarkReviewTapRetry;

  /// No description provided for @bookmarkReviewListenPrompt.
  ///
  /// In en, this message translates to:
  /// **'Tap to replay from the beginning'**
  String get bookmarkReviewListenPrompt;

  /// No description provided for @bookmarkReviewReadyTitle.
  ///
  /// In en, this message translates to:
  /// **'Show answer'**
  String get bookmarkReviewReadyTitle;

  /// No description provided for @bookmarkReviewCompleted.
  ///
  /// In en, this message translates to:
  /// **'All Done!'**
  String get bookmarkReviewCompleted;

  /// No description provided for @bookmarkReviewUnsaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t unsave this sentence. Please try again.'**
  String get bookmarkReviewUnsaveFailed;

  /// No description provided for @bookmarkReviewSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Review settings'**
  String get bookmarkReviewSettingsTitle;

  /// No description provided for @bookmarkReviewShowVideo.
  ///
  /// In en, this message translates to:
  /// **'Show video'**
  String get bookmarkReviewShowVideo;

  /// No description provided for @bookmarkReviewShowNextReviewTime.
  ///
  /// In en, this message translates to:
  /// **'Show next review time'**
  String get bookmarkReviewShowNextReviewTime;

  /// No description provided for @favoriteReviewAutoPlayFront.
  ///
  /// In en, this message translates to:
  /// **'Auto-play front'**
  String get favoriteReviewAutoPlayFront;

  /// No description provided for @favoriteReviewAutoPlayBack.
  ///
  /// In en, this message translates to:
  /// **'Auto-play back'**
  String get favoriteReviewAutoPlayBack;

  /// No description provided for @favoriteReviewAdvanceMode.
  ///
  /// In en, this message translates to:
  /// **'Review mode'**
  String get favoriteReviewAdvanceMode;

  /// No description provided for @favoriteReviewAdvanceModeManual.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get favoriteReviewAdvanceModeManual;

  /// No description provided for @favoriteReviewAdvanceModeAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get favoriteReviewAdvanceModeAuto;

  /// No description provided for @favoriteReviewAutoAdvancePromptTitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-advance favorite reviews?'**
  String get favoriteReviewAutoAdvancePromptTitle;

  /// No description provided for @favoriteReviewAutoAdvancePromptMessage.
  ///
  /// In en, this message translates to:
  /// **'When enabled, cards automatically flip and advance. You can adjust this anytime in Review Settings.'**
  String get favoriteReviewAutoAdvancePromptMessage;

  /// No description provided for @favoriteReviewAutoAdvanceDelay.
  ///
  /// In en, this message translates to:
  /// **'Wait Time'**
  String get favoriteReviewAutoAdvanceDelay;

  /// No description provided for @favoriteReviewAutoAdvanceDelayHint.
  ///
  /// In en, this message translates to:
  /// **'Delay before the next automatic action'**
  String get favoriteReviewAutoAdvanceDelayHint;

  /// No description provided for @favoriteReviewAutoAdvanceDelaySeconds.
  ///
  /// In en, this message translates to:
  /// **'{seconds}s'**
  String favoriteReviewAutoAdvanceDelaySeconds(int seconds);

  /// No description provided for @favoriteReviewAutoAdvanceCountdown.
  ///
  /// In en, this message translates to:
  /// **'Runs automatically when the countdown ends'**
  String get favoriteReviewAutoAdvanceCountdown;

  /// No description provided for @favoriteReviewLearnAhead.
  ///
  /// In en, this message translates to:
  /// **'Learn ahead'**
  String get favoriteReviewLearnAhead;

  /// No description provided for @favoriteReviewLearnAheadHint.
  ///
  /// In en, this message translates to:
  /// **'Review upcoming cards early after finishing other cards'**
  String get favoriteReviewLearnAheadHint;

  /// No description provided for @favoriteReviewLearnAheadOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get favoriteReviewLearnAheadOff;

  /// No description provided for @favoriteReviewLearnAheadMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String favoriteReviewLearnAheadMinutes(int minutes);

  /// No description provided for @studyFavoriteSentences.
  ///
  /// In en, this message translates to:
  /// **'Saved Sentences'**
  String get studyFavoriteSentences;

  /// No description provided for @studyFavoriteVocabulary.
  ///
  /// In en, this message translates to:
  /// **'Saved Words'**
  String get studyFavoriteVocabulary;

  /// No description provided for @favoriteReviewStudyPageMinDueCount.
  ///
  /// In en, this message translates to:
  /// **'Show on Study page'**
  String get favoriteReviewStudyPageMinDueCount;

  /// No description provided for @favoriteReviewStudyPageMinDueCountHint.
  ///
  /// In en, this message translates to:
  /// **'Saved sentences and vocabulary each appear once this many are due'**
  String get favoriteReviewStudyPageMinDueCountHint;

  /// No description provided for @favoriteReviewStudyPageMinDueCountValue.
  ///
  /// In en, this message translates to:
  /// **'{count} due'**
  String favoriteReviewStudyPageMinDueCountValue(int count);

  /// No description provided for @favoriteReviewShowVocabularyOnFront.
  ///
  /// In en, this message translates to:
  /// **'Show vocabulary on front'**
  String get favoriteReviewShowVocabularyOnFront;

  /// No description provided for @favoriteReviewShowWordDefinitionOnFront.
  ///
  /// In en, this message translates to:
  /// **'Show definition on front'**
  String get favoriteReviewShowWordDefinitionOnFront;

  /// No description provided for @favoriteReviewShowWordDefinitionOnFrontHint.
  ///
  /// In en, this message translates to:
  /// **'Words only'**
  String get favoriteReviewShowWordDefinitionOnFrontHint;

  /// No description provided for @favoriteReviewSentenceSettings.
  ///
  /// In en, this message translates to:
  /// **'Saved sentence review'**
  String get favoriteReviewSentenceSettings;

  /// No description provided for @favoriteReviewVocabularySettings.
  ///
  /// In en, this message translates to:
  /// **'Saved vocabulary review'**
  String get favoriteReviewVocabularySettings;

  /// No description provided for @bookmarkReviewOrder.
  ///
  /// In en, this message translates to:
  /// **'Review order'**
  String get bookmarkReviewOrder;

  /// No description provided for @bookmarkReviewOrderSmart.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get bookmarkReviewOrderSmart;

  /// No description provided for @bookmarkReviewOrderDueAt.
  ///
  /// In en, this message translates to:
  /// **'Earliest due first'**
  String get bookmarkReviewOrderDueAt;

  /// No description provided for @bookmarkReviewOrderRandom.
  ///
  /// In en, this message translates to:
  /// **'Random'**
  String get bookmarkReviewOrderRandom;

  /// No description provided for @bookmarkReviewRatingAgain.
  ///
  /// In en, this message translates to:
  /// **'Missed'**
  String get bookmarkReviewRatingAgain;

  /// No description provided for @bookmarkReviewRatingGood.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get bookmarkReviewRatingGood;

  /// No description provided for @favoriteVocabularyReviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Review Saved Vocabulary'**
  String get favoriteVocabularyReviewTitle;

  /// No description provided for @favoriteVocabularyReviewCompleted.
  ///
  /// In en, this message translates to:
  /// **'All Done!'**
  String get favoriteVocabularyReviewCompleted;

  /// No description provided for @favoriteVocabularyReviewTapReplay.
  ///
  /// In en, this message translates to:
  /// **'Tap to replay'**
  String get favoriteVocabularyReviewTapReplay;

  /// No description provided for @favoriteVocabularyReviewLoadingAudio.
  ///
  /// In en, this message translates to:
  /// **'Loading audio…'**
  String get favoriteVocabularyReviewLoadingAudio;

  /// No description provided for @favoriteVocabularyReviewPlaying.
  ///
  /// In en, this message translates to:
  /// **'Playing'**
  String get favoriteVocabularyReviewPlaying;

  /// No description provided for @favoriteVocabularyReviewTapRetry.
  ///
  /// In en, this message translates to:
  /// **'Tap to retry'**
  String get favoriteVocabularyReviewTapRetry;

  /// No description provided for @favoriteVocabularyReviewAudioSkipped.
  ///
  /// In en, this message translates to:
  /// **'Audio unavailable, tap to retry'**
  String get favoriteVocabularyReviewAudioSkipped;

  /// No description provided for @favoriteVocabularyReviewReadyTitle.
  ///
  /// In en, this message translates to:
  /// **'Show answer'**
  String get favoriteVocabularyReviewReadyTitle;

  /// No description provided for @bookmarkReviewRatingEasy.
  ///
  /// In en, this message translates to:
  /// **'Easy'**
  String get bookmarkReviewRatingEasy;

  /// No description provided for @difficultPracticeSettings.
  ///
  /// In en, this message translates to:
  /// **'Practice Settings'**
  String get difficultPracticeSettings;

  /// No description provided for @difficultPracticeSettingsHint.
  ///
  /// In en, this message translates to:
  /// **'Settings apply to this session only'**
  String get difficultPracticeSettingsHint;

  /// No description provided for @difficultPracticeBlindListenRepeat.
  ///
  /// In en, this message translates to:
  /// **'Times to Listen without subtitles'**
  String get difficultPracticeBlindListenRepeat;

  /// No description provided for @difficultPracticeShadowReadingRepeat.
  ///
  /// In en, this message translates to:
  /// **'Times to Listen and Repeat'**
  String get difficultPracticeShadowReadingRepeat;

  /// No description provided for @inputWordsShort.
  ///
  /// In en, this message translates to:
  /// **'Input'**
  String get inputWordsShort;

  /// No description provided for @outputWordsShort.
  ///
  /// In en, this message translates to:
  /// **'Output'**
  String get outputWordsShort;

  /// No description provided for @listenTimeWords.
  ///
  /// In en, this message translates to:
  /// **'Listen: {time} · {words}'**
  String listenTimeWords(String time, String words);

  /// No description provided for @speakTimeWords.
  ///
  /// In en, this message translates to:
  /// **'Speak: {time} · {words}'**
  String speakTimeWords(String time, String words);

  /// No description provided for @learnedWordFormsShort.
  ///
  /// In en, this message translates to:
  /// **'Vocab'**
  String get learnedWordFormsShort;

  /// No description provided for @learnedWordsEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'No words learned yet. Complete a listening session first.'**
  String get learnedWordsEmptyHint;

  /// No description provided for @learnedWordsSortTimeAsc.
  ///
  /// In en, this message translates to:
  /// **'Oldest Learned'**
  String get learnedWordsSortTimeAsc;

  /// No description provided for @learnedWordsSortTimeDesc.
  ///
  /// In en, this message translates to:
  /// **'Recently Learned'**
  String get learnedWordsSortTimeDesc;

  /// No description provided for @flashcardComplete.
  ///
  /// In en, this message translates to:
  /// **'Review Complete'**
  String get flashcardComplete;

  /// No description provided for @flashcardSortAlphaAsc.
  ///
  /// In en, this message translates to:
  /// **'A → Z'**
  String get flashcardSortAlphaAsc;

  /// No description provided for @flashcardSortAlphaDesc.
  ///
  /// In en, this message translates to:
  /// **'Z → A'**
  String get flashcardSortAlphaDesc;

  /// No description provided for @freePlay.
  ///
  /// In en, this message translates to:
  /// **'Listen Your Way'**
  String get freePlay;

  /// No description provided for @wordAiAnalysis.
  ///
  /// In en, this message translates to:
  /// **'AI Analysis'**
  String get wordAiAnalysis;

  /// No description provided for @wordAiContextMeaning.
  ///
  /// In en, this message translates to:
  /// **'Contextual Meaning'**
  String get wordAiContextMeaning;

  /// No description provided for @wordAiCollocations.
  ///
  /// In en, this message translates to:
  /// **'Collocations'**
  String get wordAiCollocations;

  /// No description provided for @wordAiUsage.
  ///
  /// In en, this message translates to:
  /// **'Usage Notes'**
  String get wordAiUsage;

  /// No description provided for @wordAiWordFamily.
  ///
  /// In en, this message translates to:
  /// **'Word Family'**
  String get wordAiWordFamily;

  /// No description provided for @storage.
  ///
  /// In en, this message translates to:
  /// **'Data & Storage'**
  String get storage;

  /// No description provided for @other.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get other;

  /// No description provided for @aboutEchoLoop.
  ///
  /// In en, this message translates to:
  /// **'About Echo Loop'**
  String get aboutEchoLoop;

  /// No description provided for @helpAndSupport.
  ///
  /// In en, this message translates to:
  /// **'Help & Support'**
  String get helpAndSupport;

  /// No description provided for @appInformation.
  ///
  /// In en, this message translates to:
  /// **'App Information'**
  String get appInformation;

  /// No description provided for @clearCache.
  ///
  /// In en, this message translates to:
  /// **'Clear Cache'**
  String get clearCache;

  /// No description provided for @clearCacheConfirm.
  ///
  /// In en, this message translates to:
  /// **'This clears temporary cache to free up space. Your learning records and favorites are not affected, and data is regenerated when needed. Continue?'**
  String get clearCacheConfirm;

  /// No description provided for @clearCacheSuccess.
  ///
  /// In en, this message translates to:
  /// **'Cache cleared'**
  String get clearCacheSuccess;

  /// No description provided for @clearCacheSuccessWithSize.
  ///
  /// In en, this message translates to:
  /// **'Cache cleared, freed {size}'**
  String clearCacheSuccessWithSize(String size);

  /// No description provided for @clearCacheEmpty.
  ///
  /// In en, this message translates to:
  /// **'Cache is already empty'**
  String get clearCacheEmpty;

  /// No description provided for @confirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirm;

  /// No description provided for @autoCompletedNoDifficultReview.
  ///
  /// In en, this message translates to:
  /// **'0 saved sentence, skipped'**
  String get autoCompletedNoDifficultReview;

  /// No description provided for @termsOfService.
  ///
  /// In en, this message translates to:
  /// **'Terms of Service'**
  String get termsOfService;

  /// No description provided for @privacyPolicy.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get privacyPolicy;

  /// No description provided for @feedback.
  ///
  /// In en, this message translates to:
  /// **'Feedback & Suggestions'**
  String get feedback;

  /// No description provided for @feedbackHint.
  ///
  /// In en, this message translates to:
  /// **'Share your suggestions or describe any issues you\'ve encountered.'**
  String get feedbackHint;

  /// No description provided for @feedbackAdd.
  ///
  /// In en, this message translates to:
  /// **'Add attachments'**
  String get feedbackAdd;

  /// No description provided for @feedbackPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Up to 10 attachments, 100 MB in total.'**
  String get feedbackPrivacy;

  /// No description provided for @feedbackLogin.
  ///
  /// In en, this message translates to:
  /// **'Sign in to send feedback'**
  String get feedbackLogin;

  /// No description provided for @feedbackSubmit.
  ///
  /// In en, this message translates to:
  /// **'Send feedback'**
  String get feedbackSubmit;

  /// No description provided for @feedbackSubmitting.
  ///
  /// In en, this message translates to:
  /// **'Submitting…'**
  String get feedbackSubmitting;

  /// No description provided for @feedbackSuccess.
  ///
  /// In en, this message translates to:
  /// **'Thanks for your feedback!'**
  String get feedbackSuccess;

  /// No description provided for @feedbackFailed.
  ///
  /// In en, this message translates to:
  /// **'Submission failed. Please try again.'**
  String get feedbackFailed;

  /// No description provided for @feedbackInvalid.
  ///
  /// In en, this message translates to:
  /// **'Check file access, count and size.'**
  String get feedbackInvalid;

  /// No description provided for @feedbackEmailHint.
  ///
  /// In en, this message translates to:
  /// **'You can also email us'**
  String get feedbackEmailHint;

  /// No description provided for @rateOnAppStore.
  ///
  /// In en, this message translates to:
  /// **'Rate on the App Store'**
  String get rateOnAppStore;

  /// No description provided for @rateOnGooglePlay.
  ///
  /// In en, this message translates to:
  /// **'Rate on Google Play'**
  String get rateOnGooglePlay;

  /// No description provided for @joinCommunity.
  ///
  /// In en, this message translates to:
  /// **'Join Community'**
  String get joinCommunity;

  /// No description provided for @aboutCommunity.
  ///
  /// In en, this message translates to:
  /// **'Join Community'**
  String get aboutCommunity;

  /// No description provided for @joinCommunityInviteSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Learn, ask, and share'**
  String get joinCommunityInviteSubtitle;

  /// No description provided for @viewSourceCode.
  ///
  /// In en, this message translates to:
  /// **'Open Source Project'**
  String get viewSourceCode;

  /// No description provided for @updateAvailable.
  ///
  /// In en, this message translates to:
  /// **'New Version v{version}'**
  String updateAvailable(String version);

  /// No description provided for @updateNow.
  ///
  /// In en, this message translates to:
  /// **'Update Now'**
  String get updateNow;

  /// No description provided for @updateLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get updateLater;

  /// No description provided for @forceUpdateTitle.
  ///
  /// In en, this message translates to:
  /// **'Update Required'**
  String get forceUpdateTitle;

  /// No description provided for @forceUpdateMessage.
  ///
  /// In en, this message translates to:
  /// **'Your current version is no longer supported. Please update to continue.'**
  String get forceUpdateMessage;

  /// No description provided for @releaseNotesTitle.
  ///
  /// In en, this message translates to:
  /// **'What\'s New'**
  String get releaseNotesTitle;

  /// No description provided for @copyDownloadLink.
  ///
  /// In en, this message translates to:
  /// **'Copy Download Link'**
  String get copyDownloadLink;

  /// No description provided for @linkCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get linkCopied;

  /// No description provided for @checkForUpdate.
  ///
  /// In en, this message translates to:
  /// **'Check for Updates'**
  String get checkForUpdate;

  /// No description provided for @alreadyLatest.
  ///
  /// In en, this message translates to:
  /// **'Already up to date'**
  String get alreadyLatest;

  /// No description provided for @checkUpdateFailed.
  ///
  /// In en, this message translates to:
  /// **'Check failed, please check your network'**
  String get checkUpdateFailed;

  /// No description provided for @demoMode.
  ///
  /// In en, this message translates to:
  /// **'Demo Mode'**
  String get demoMode;

  /// No description provided for @practiceRemoveMark.
  ///
  /// In en, this message translates to:
  /// **'Unmark'**
  String get practiceRemoveMark;

  /// No description provided for @practiceAddMark.
  ///
  /// In en, this message translates to:
  /// **'Re-mark'**
  String get practiceAddMark;

  /// No description provided for @blindListenListeningHint.
  ///
  /// In en, this message translates to:
  /// **'Listen closely...'**
  String get blindListenListeningHint;

  /// No description provided for @blindListenPreListenHint.
  ///
  /// In en, this message translates to:
  /// **'Listen first, then recall'**
  String get blindListenPreListenHint;

  /// No description provided for @blindListenSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Listening Settings'**
  String get blindListenSettingsTitle;

  /// No description provided for @blindListenPauseBetween.
  ///
  /// In en, this message translates to:
  /// **'Pause between segments'**
  String get blindListenPauseBetween;

  /// No description provided for @blindListenTargetDuration.
  ///
  /// In en, this message translates to:
  /// **'Segment length'**
  String get blindListenTargetDuration;

  /// No description provided for @blindListenDisplayHideAll.
  ///
  /// In en, this message translates to:
  /// **'Hide Subtitles'**
  String get blindListenDisplayHideAll;

  /// No description provided for @blindListenRecallHint.
  ///
  /// In en, this message translates to:
  /// **'Recall what you just heard'**
  String get blindListenRecallHint;

  /// No description provided for @blindListenControlModeAutoDesc.
  ///
  /// In en, this message translates to:
  /// **'Auto-repeat, auto-pause, auto-next'**
  String get blindListenControlModeAutoDesc;

  /// No description provided for @blindListenControlModeManualDesc.
  ///
  /// In en, this message translates to:
  /// **'Tap to replay, tap next'**
  String get blindListenControlModeManualDesc;

  /// No description provided for @blindListenNoParagraph.
  ///
  /// In en, this message translates to:
  /// **'Unsegmented'**
  String get blindListenNoParagraph;

  /// No description provided for @blindListenParagraphCount.
  ///
  /// In en, this message translates to:
  /// **'{count} segment'**
  String blindListenParagraphCount(int count);

  /// No description provided for @resetLearningProgress.
  ///
  /// In en, this message translates to:
  /// **'Reset Progress'**
  String get resetLearningProgress;

  /// No description provided for @resetLearningProgressConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset Learning Progress?'**
  String get resetLearningProgressConfirmTitle;

  /// No description provided for @resetLearningProgressConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'This will clear all learning progress for \"{name}\". This action cannot be undone.'**
  String resetLearningProgressConfirmMessage(String name);

  /// No description provided for @resetLearningProgressDone.
  ///
  /// In en, this message translates to:
  /// **'Learning progress has been reset'**
  String get resetLearningProgressDone;

  /// No description provided for @pauseLearning.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get pauseLearning;

  /// No description provided for @resumeLearning.
  ///
  /// In en, this message translates to:
  /// **'Resume Learning'**
  String get resumeLearning;

  /// No description provided for @pausedChipLabel.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get pausedChipLabel;

  /// No description provided for @pauseLearningConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Pause Learning?'**
  String get pauseLearningConfirmTitle;

  /// No description provided for @pauseLearningConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'Review scheduling for this audio will stop. You can resume anytime.'**
  String get pauseLearningConfirmMessage;

  /// No description provided for @reviewReminderBody.
  ///
  /// In en, this message translates to:
  /// **'{audioName} · Review round {round} is ready'**
  String reviewReminderBody(String audioName, int round);

  /// No description provided for @reviewReminderSavedBody1.
  ///
  /// In en, this message translates to:
  /// **'Time to review your saved sentences and words'**
  String get reviewReminderSavedBody1;

  /// No description provided for @reviewReminderSavedBody2.
  ///
  /// In en, this message translates to:
  /// **'Listen to your saved sentences once more to lock them in'**
  String get reviewReminderSavedBody2;

  /// No description provided for @reviewReminderSavedBody3.
  ///
  /// In en, this message translates to:
  /// **'A few sentences in spare time add up'**
  String get reviewReminderSavedBody3;

  /// No description provided for @reviewReminderSavedBody4.
  ///
  /// In en, this message translates to:
  /// **'Your saved sentences are waiting for you'**
  String get reviewReminderSavedBody4;

  /// No description provided for @reviewReminderSavedBody5.
  ///
  /// In en, this message translates to:
  /// **'Repetition is how it sticks. Let\'s review'**
  String get reviewReminderSavedBody5;

  /// No description provided for @reviewReminderSavedBody6.
  ///
  /// In en, this message translates to:
  /// **'Listen a few more times and your saved sentences become yours'**
  String get reviewReminderSavedBody6;

  /// No description provided for @reviewReminderSavedBody7.
  ///
  /// In en, this message translates to:
  /// **'Spaced repetition is the key to memory. Let\'s do a round'**
  String get reviewReminderSavedBody7;

  /// No description provided for @reviewReminderSavedBody8.
  ///
  /// In en, this message translates to:
  /// **'Hear a familiar sentence again and you\'ll notice something new'**
  String get reviewReminderSavedBody8;

  /// No description provided for @reviewReminderSavedBody9.
  ///
  /// In en, this message translates to:
  /// **'Saved items need review, or they\'ll fade'**
  String get reviewReminderSavedBody9;

  /// No description provided for @reviewReminderSavedBody10.
  ///
  /// In en, this message translates to:
  /// **'Listening builds over time. Review your saved sentences'**
  String get reviewReminderSavedBody10;

  /// No description provided for @stageBlindListen.
  ///
  /// In en, this message translates to:
  /// **'Listen without subtitles'**
  String get stageBlindListen;

  /// No description provided for @stageIntensiveListen.
  ///
  /// In en, this message translates to:
  /// **'Listen sentence by sentence'**
  String get stageIntensiveListen;

  /// No description provided for @stageListenAndRepeat.
  ///
  /// In en, this message translates to:
  /// **'Listen & Repeat'**
  String get stageListenAndRepeat;

  /// No description provided for @stageRetell.
  ///
  /// In en, this message translates to:
  /// **'Listen & Retell'**
  String get stageRetell;

  /// No description provided for @stageReviewDifficultPractice.
  ///
  /// In en, this message translates to:
  /// **'Practice saved sentences'**
  String get stageReviewDifficultPractice;

  /// No description provided for @stageBookmarkReview.
  ///
  /// In en, this message translates to:
  /// **'Sentence Review'**
  String get stageBookmarkReview;

  /// No description provided for @stageFlashcard.
  ///
  /// In en, this message translates to:
  /// **'Vocabulary Review'**
  String get stageFlashcard;

  /// No description provided for @stageBreakdownTitle.
  ///
  /// In en, this message translates to:
  /// **'{date}'**
  String stageBreakdownTitle(String date);

  /// No description provided for @stageBreakdownToday.
  ///
  /// In en, this message translates to:
  /// **' (Today)'**
  String get stageBreakdownToday;

  /// No description provided for @stageBreakdownTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get stageBreakdownTotal;

  /// No description provided for @stageBreakdownLessThanOneMin.
  ///
  /// In en, this message translates to:
  /// **'<1m'**
  String get stageBreakdownLessThanOneMin;

  /// No description provided for @stageBreakdownListenShort.
  ///
  /// In en, this message translates to:
  /// **'Listen'**
  String get stageBreakdownListenShort;

  /// No description provided for @stageBreakdownSpeakShort.
  ///
  /// In en, this message translates to:
  /// **'Speak'**
  String get stageBreakdownSpeakShort;

  /// No description provided for @todayNewWordsShort.
  ///
  /// In en, this message translates to:
  /// **'New words'**
  String get todayNewWordsShort;

  /// No description provided for @stageBreakdownNoStageData.
  ///
  /// In en, this message translates to:
  /// **'Detailed breakdown data starts recording from this version'**
  String get stageBreakdownNoStageData;

  /// No description provided for @stageBreakdownNoRecord.
  ///
  /// In en, this message translates to:
  /// **'No study record for this day'**
  String get stageBreakdownNoRecord;

  /// No description provided for @chartLegendListening.
  ///
  /// In en, this message translates to:
  /// **'Listening'**
  String get chartLegendListening;

  /// No description provided for @chartLegendSpeaking.
  ///
  /// In en, this message translates to:
  /// **'Speaking'**
  String get chartLegendSpeaking;

  /// No description provided for @chartLegendOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get chartLegendOther;

  /// No description provided for @chartLegendOtherHint.
  ///
  /// In en, this message translates to:
  /// **'Thinking, pauses, etc.'**
  String get chartLegendOtherHint;

  /// No description provided for @reminderSettings.
  ///
  /// In en, this message translates to:
  /// **'Review Reminder'**
  String get reminderSettings;

  /// No description provided for @savedReviewReminderSection.
  ///
  /// In en, this message translates to:
  /// **'Favorites Review'**
  String get savedReviewReminderSection;

  /// No description provided for @savedReviewReminderToggle.
  ///
  /// In en, this message translates to:
  /// **'Daily Reminder'**
  String get savedReviewReminderToggle;

  /// No description provided for @savedReviewReminderTime.
  ///
  /// In en, this message translates to:
  /// **'Daily Reminder Time'**
  String get savedReviewReminderTime;

  /// No description provided for @savedReviewReminderDescription.
  ///
  /// In en, this message translates to:
  /// **'Get a daily reminder to review your saved sentences and words.'**
  String get savedReviewReminderDescription;

  /// No description provided for @audioReviewReminderSection.
  ///
  /// In en, this message translates to:
  /// **'Audio & Video Review'**
  String get audioReviewReminderSection;

  /// No description provided for @audioReviewReminderToggle.
  ///
  /// In en, this message translates to:
  /// **'Due Reminder'**
  String get audioReviewReminderToggle;

  /// No description provided for @audioReviewReminderDescription.
  ///
  /// In en, this message translates to:
  /// **'Get notified when an audio or video is due for review.'**
  String get audioReviewReminderDescription;

  /// No description provided for @notificationPromptTitle.
  ///
  /// In en, this message translates to:
  /// **'Lock in what you\'ve learned'**
  String get notificationPromptTitle;

  /// No description provided for @notificationPromptBody.
  ///
  /// In en, this message translates to:
  /// **'Memory sticks when you review at the right moments. We\'ll nudge you only when it matters.'**
  String get notificationPromptBody;

  /// No description provided for @notificationPromptTitleLearning.
  ///
  /// In en, this message translates to:
  /// **'Review while it\'s fresh'**
  String get notificationPromptTitleLearning;

  /// No description provided for @notificationPromptBodyLearning.
  ///
  /// In en, this message translates to:
  /// **'Turn on reminders — we\'ll nudge you at the right time to reinforce what you just learned.'**
  String get notificationPromptBodyLearning;

  /// No description provided for @notificationPromptTitleBookmark.
  ///
  /// In en, this message translates to:
  /// **'Don\'t forget your saved items'**
  String get notificationPromptTitleBookmark;

  /// No description provided for @notificationPromptBodyBookmark.
  ///
  /// In en, this message translates to:
  /// **'Turn on reminders to review your saved content on a regular schedule.'**
  String get notificationPromptBodyBookmark;

  /// No description provided for @notificationPromptCtaGrant.
  ///
  /// In en, this message translates to:
  /// **'Turn on reminders'**
  String get notificationPromptCtaGrant;

  /// No description provided for @notificationPromptCtaDismiss.
  ///
  /// In en, this message translates to:
  /// **'Maybe later'**
  String get notificationPromptCtaDismiss;

  /// No description provided for @notificationDisabledBanner.
  ///
  /// In en, this message translates to:
  /// **'Notifications are off. You won\'t receive review reminders.'**
  String get notificationDisabledBanner;

  /// No description provided for @notificationDisabledBannerCta.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get notificationDisabledBannerCta;

  /// No description provided for @notificationNotGrantedBanner.
  ///
  /// In en, this message translates to:
  /// **'Allow notifications to receive daily review reminders.'**
  String get notificationNotGrantedBanner;

  /// No description provided for @notificationNotGrantedBannerCta.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get notificationNotGrantedBannerCta;

  /// No description provided for @recentCompletions.
  ///
  /// In en, this message translates to:
  /// **'Recently Completed Tasks ({count})'**
  String recentCompletions(int count);

  /// No description provided for @timeAgoJustNow.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get timeAgoJustNow;

  /// No description provided for @timeAgoMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes}m ago'**
  String timeAgoMinutes(int minutes);

  /// No description provided for @timeAgoHours.
  ///
  /// In en, this message translates to:
  /// **'{hours}h ago'**
  String timeAgoHours(int hours);

  /// No description provided for @timeFromNowSeconds.
  ///
  /// In en, this message translates to:
  /// **'in {seconds} seconds'**
  String timeFromNowSeconds(int seconds);

  /// No description provided for @exportAudio.
  ///
  /// In en, this message translates to:
  /// **'Export Audio'**
  String get exportAudio;

  /// No description provided for @exportAudioFile.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get exportAudioFile;

  /// No description provided for @exportVideo.
  ///
  /// In en, this message translates to:
  /// **'Export Video'**
  String get exportVideo;

  /// No description provided for @exportVideoFile.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get exportVideoFile;

  /// No description provided for @exportSubtitleFile.
  ///
  /// In en, this message translates to:
  /// **'Subtitles'**
  String get exportSubtitleFile;

  /// No description provided for @exportSelectFiles.
  ///
  /// In en, this message translates to:
  /// **'Select files to export'**
  String get exportSelectFiles;

  /// No description provided for @exportPdf.
  ///
  /// In en, this message translates to:
  /// **'Export PDF'**
  String get exportPdf;

  /// No description provided for @pdfExporting.
  ///
  /// In en, this message translates to:
  /// **'Generating PDF…'**
  String get pdfExporting;

  /// No description provided for @pdfExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to export PDF: {error}'**
  String pdfExportFailed(String error);

  /// PDF title meta line: audio duration (duration is preformated mm:ss)
  ///
  /// In en, this message translates to:
  /// **'Duration {duration}'**
  String pdfMetaDuration(String duration);

  /// PDF title meta line: sentence count
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 sentence} other{{count} sentences}}'**
  String pdfMetaSentences(int count);

  /// PDF title meta line: word count
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 word} other{{count} words}}'**
  String pdfMetaWords(int count);

  /// No description provided for @pdfAppendixTitle.
  ///
  /// In en, this message translates to:
  /// **'Appendix · Sentence Analysis'**
  String get pdfAppendixTitle;

  /// Title of the PDF export preview screen
  ///
  /// In en, this message translates to:
  /// **'Export Preview'**
  String get pdfPreviewTitle;

  /// Share action on the PDF export preview screen
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get pdfShare;

  /// PDF content option: include key sentence translations
  ///
  /// In en, this message translates to:
  /// **'Translations of saved sentences'**
  String get pdfOptionTranslation;

  /// PDF content option: include saved vocabulary definitions
  ///
  /// In en, this message translates to:
  /// **'meanings of saved words'**
  String get pdfOptionVocab;

  /// PDF content option: include key sentence analysis appendix
  ///
  /// In en, this message translates to:
  /// **'Key Sentence Analysis'**
  String get pdfOptionAnalysis;

  /// Title of the one-time reminder shown on first PDF export
  ///
  /// In en, this message translates to:
  /// **'The PDF is your review notes'**
  String get pdfExportReminderTitle;

  /// Body of the one-time reminder shown on first PDF export
  ///
  /// In en, this message translates to:
  /// **'We recommend exporting the PDF after completing your First Round.\n\n listening sentence by sentence, repeating, and listening without subtitles help you master what you heard, and the PDF collects the translations and analysis of saved sentences, and saved words for later review.'**
  String get pdfExportReminderMessage;

  /// Dismiss button for the first-time PDF export reminder
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get pdfExportReminderConfirm;

  /// No description provided for @exportSuccess.
  ///
  /// In en, this message translates to:
  /// **'Export complete'**
  String get exportSuccess;

  /// No description provided for @activityCalendar.
  ///
  /// In en, this message translates to:
  /// **'Activity Calendar'**
  String get activityCalendar;

  /// No description provided for @studyDurationNoRecords.
  ///
  /// In en, this message translates to:
  /// **'No study records'**
  String get studyDurationNoRecords;

  /// No description provided for @monthlySummaryTitle.
  ///
  /// In en, this message translates to:
  /// **'{month} Statistics'**
  String monthlySummaryTitle(String month);

  /// No description provided for @unitMinute.
  ///
  /// In en, this message translates to:
  /// **'min'**
  String get unitMinute;

  /// No description provided for @unitHour.
  ///
  /// In en, this message translates to:
  /// **'h'**
  String get unitHour;

  /// No description provided for @unitDay.
  ///
  /// In en, this message translates to:
  /// **'d'**
  String get unitDay;

  /// No description provided for @hourMinuteUnit.
  ///
  /// In en, this message translates to:
  /// **'h {minutes}m'**
  String hourMinuteUnit(int minutes);

  /// No description provided for @unitSecond.
  ///
  /// In en, this message translates to:
  /// **'s'**
  String get unitSecond;

  /// No description provided for @unitItem.
  ///
  /// In en, this message translates to:
  /// **'items'**
  String get unitItem;

  /// No description provided for @monthlyTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get monthlyTotal;

  /// No description provided for @monthlyActiveDays.
  ///
  /// In en, this message translates to:
  /// **'Active days'**
  String get monthlyActiveDays;

  /// No description provided for @monthlyAvgPerDay.
  ///
  /// In en, this message translates to:
  /// **'Avg/day'**
  String get monthlyAvgPerDay;

  /// No description provided for @monthlyBestStreak.
  ///
  /// In en, this message translates to:
  /// **'Best streak'**
  String get monthlyBestStreak;

  /// No description provided for @senseGroupSplit.
  ///
  /// In en, this message translates to:
  /// **'Split into Chunks'**
  String get senseGroupSplit;

  /// No description provided for @senseGroupLoading.
  ///
  /// In en, this message translates to:
  /// **'Chunking...'**
  String get senseGroupLoading;

  /// No description provided for @senseGroupSingleGroup.
  ///
  /// In en, this message translates to:
  /// **'This sentence is a single chunk'**
  String get senseGroupSingleGroup;

  /// No description provided for @senseGroupSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get senseGroupSave;

  /// No description provided for @senseGroupSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get senseGroupSaved;

  /// No description provided for @annotationBtnSenseGroup.
  ///
  /// In en, this message translates to:
  /// **'Chunks'**
  String get annotationBtnSenseGroup;

  /// No description provided for @annotationBtnSenseGroupMedium.
  ///
  /// In en, this message translates to:
  /// **'Major Chunks'**
  String get annotationBtnSenseGroupMedium;

  /// No description provided for @annotationBtnSenseGroupFine.
  ///
  /// In en, this message translates to:
  /// **'Minor Chunks'**
  String get annotationBtnSenseGroupFine;

  /// No description provided for @annotationBtnTranslation.
  ///
  /// In en, this message translates to:
  /// **'Translation'**
  String get annotationBtnTranslation;

  /// No description provided for @annotationBtnAnalysis.
  ///
  /// In en, this message translates to:
  /// **'Analysis'**
  String get annotationBtnAnalysis;

  /// No description provided for @senseGroupLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Chunking failed, please retry'**
  String get senseGroupLoadFailed;

  /// No description provided for @senseGroupSignInRequiredTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to use AI features'**
  String get senseGroupSignInRequiredTitle;

  /// No description provided for @senseGroupSignInRequiredMessage.
  ///
  /// In en, this message translates to:
  /// **'Please sign in before using AI features.'**
  String get senseGroupSignInRequiredMessage;

  /// No description provided for @pronunciationSignInRequiredTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to play audio'**
  String get pronunciationSignInRequiredTitle;

  /// No description provided for @pronunciationSignInRequiredMessage.
  ///
  /// In en, this message translates to:
  /// **'Please sign in to play word or sentence audio.'**
  String get pronunciationSignInRequiredMessage;

  /// No description provided for @lookupSignInRequiredTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to look up words'**
  String get lookupSignInRequiredTitle;

  /// No description provided for @lookupSignInRequiredMessage.
  ///
  /// In en, this message translates to:
  /// **'Dictionary lookup requires an account. Please sign in first.'**
  String get lookupSignInRequiredMessage;

  /// No description provided for @senseGroupWordTimestampsMissing.
  ///
  /// In en, this message translates to:
  /// **'The imported subtitles have no word-level timestamps, so chunks can\'t be played. Try cloud transcription.'**
  String get senseGroupWordTimestampsMissing;

  /// No description provided for @transcriptionSignInRequiredTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to use AI transcription'**
  String get transcriptionSignInRequiredTitle;

  /// No description provided for @transcriptionSignInRequiredMessage.
  ///
  /// In en, this message translates to:
  /// **'AI transcription uses the cloud transcription service. Sign in to transcribe audio with AI.'**
  String get transcriptionSignInRequiredMessage;

  /// No description provided for @senseGroupNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'Chunk playback isn\'t available for this audio yet'**
  String get senseGroupNotAvailable;

  /// No description provided for @wordTimestampsNotFound.
  ///
  /// In en, this message translates to:
  /// **'Word-level timestamps not found. Please restart the app to retry.'**
  String get wordTimestampsNotFound;

  /// No description provided for @recycleBinTitle.
  ///
  /// In en, this message translates to:
  /// **'Recycle Bin'**
  String get recycleBinTitle;

  /// No description provided for @reviewStatisticsTitle.
  ///
  /// In en, this message translates to:
  /// **'Review statistics'**
  String get reviewStatisticsTitle;

  /// No description provided for @reviewStatisticsAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get reviewStatisticsAll;

  /// No description provided for @reviewStatisticsSentences.
  ///
  /// In en, this message translates to:
  /// **'Sentences'**
  String get reviewStatisticsSentences;

  /// No description provided for @reviewStatisticsVocabulary.
  ///
  /// In en, this message translates to:
  /// **'Vocabulary'**
  String get reviewStatisticsVocabulary;

  /// No description provided for @reviewStatisticsTodayOverview.
  ///
  /// In en, this message translates to:
  /// **'Today at a glance'**
  String get reviewStatisticsTodayOverview;

  /// No description provided for @reviewStatisticsTodayCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed today'**
  String get reviewStatisticsTodayCompleted;

  /// No description provided for @reviewCompletionReviewed.
  ///
  /// In en, this message translates to:
  /// **'Reviewed'**
  String get reviewCompletionReviewed;

  /// No description provided for @reviewStatusRemaining.
  ///
  /// In en, this message translates to:
  /// **'Remaining'**
  String get reviewStatusRemaining;

  /// No description provided for @reviewStatisticsDuration.
  ///
  /// In en, this message translates to:
  /// **'Review time'**
  String get reviewStatisticsDuration;

  /// No description provided for @reviewStatisticsCurrentDue.
  ///
  /// In en, this message translates to:
  /// **'{count} ready to review'**
  String reviewStatisticsCurrentDue(String count);

  /// No description provided for @reviewStatisticsCurrentDueBreakdown.
  ///
  /// In en, this message translates to:
  /// **'{overdue} overdue, {today} due today'**
  String reviewStatisticsCurrentDueBreakdown(Object overdue, Object today);

  /// No description provided for @reviewStatisticsStreak.
  ///
  /// In en, this message translates to:
  /// **'Review streak'**
  String get reviewStatisticsStreak;

  /// No description provided for @reviewStatisticsStreakExplanation.
  ///
  /// In en, this message translates to:
  /// **'Reviewed on {count} consecutive days'**
  String reviewStatisticsStreakExplanation(int count);

  /// No description provided for @reviewStatisticsLearningRhythm.
  ///
  /// In en, this message translates to:
  /// **'Learning rhythm'**
  String get reviewStatisticsLearningRhythm;

  /// No description provided for @reviewStatisticsTrend.
  ///
  /// In en, this message translates to:
  /// **'Last 30 days'**
  String get reviewStatisticsTrend;

  /// No description provided for @reviewStatisticsTrendExplanation.
  ///
  /// In en, this message translates to:
  /// **'Distinct saved items completed each day'**
  String get reviewStatisticsTrendExplanation;

  /// No description provided for @reviewStatisticsReviewPlan.
  ///
  /// In en, this message translates to:
  /// **'Review plan'**
  String get reviewStatisticsReviewPlan;

  /// No description provided for @reviewStatisticsUpcoming.
  ///
  /// In en, this message translates to:
  /// **'Next 7 days, including today'**
  String get reviewStatisticsUpcoming;

  /// No description provided for @reviewStatisticsUpcomingExplanation.
  ///
  /// In en, this message translates to:
  /// **'Saved items due on each day'**
  String get reviewStatisticsUpcomingExplanation;

  /// No description provided for @reviewStatisticsTodayShort.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get reviewStatisticsTodayShort;

  /// No description provided for @reviewStatisticsRecentPerformance.
  ///
  /// In en, this message translates to:
  /// **'Recent performance'**
  String get reviewStatisticsRecentPerformance;

  /// No description provided for @reviewStatisticsRatings.
  ///
  /// In en, this message translates to:
  /// **'30-day retention rate'**
  String get reviewStatisticsRatings;

  /// No description provided for @reviewStatisticsRetentionRate.
  ///
  /// In en, this message translates to:
  /// **'Retention'**
  String get reviewStatisticsRetentionRate;

  /// No description provided for @reviewStatisticsRetentionExplanation.
  ///
  /// In en, this message translates to:
  /// **'Based on each item\'s first review in the last 30 days.\nRetention rate = (Got it + Easy) / Total'**
  String get reviewStatisticsRetentionExplanation;

  /// No description provided for @reviewStatisticsEmptyRatings.
  ///
  /// In en, this message translates to:
  /// **'No ratings yet'**
  String get reviewStatisticsEmptyRatings;

  /// No description provided for @reviewStatisticsContent.
  ///
  /// In en, this message translates to:
  /// **'Reviewed content'**
  String get reviewStatisticsContent;

  /// No description provided for @reviewStatisticsContentExplanation.
  ///
  /// In en, this message translates to:
  /// **'Completed at least one review'**
  String get reviewStatisticsContentExplanation;

  /// No description provided for @reviewStatisticsHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get reviewStatisticsHistory;

  /// No description provided for @reviewStatisticsItemCount.
  ///
  /// In en, this message translates to:
  /// **'{count} items'**
  String reviewStatisticsItemCount(int count);

  /// No description provided for @reviewStatisticsLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load statistics'**
  String get reviewStatisticsLoadError;

  /// No description provided for @recycleBinEmpty.
  ///
  /// In en, this message translates to:
  /// **'No removed items'**
  String get recycleBinEmpty;

  /// No description provided for @recycleBinClearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear All'**
  String get recycleBinClearAll;

  /// No description provided for @recycleBinClearAllConfirm.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete all {count} items? This cannot be undone.'**
  String recycleBinClearAllConfirm(int count);

  /// No description provided for @recycleBinSortTimeDesc.
  ///
  /// In en, this message translates to:
  /// **'Recently Removed'**
  String get recycleBinSortTimeDesc;

  /// No description provided for @recycleBinSortTimeAsc.
  ///
  /// In en, this message translates to:
  /// **'Oldest Removed'**
  String get recycleBinSortTimeAsc;

  /// No description provided for @recycleBinItemCount.
  ///
  /// In en, this message translates to:
  /// **'{count} items'**
  String recycleBinItemCount(int count);

  /// No description provided for @filesSelected.
  ///
  /// In en, this message translates to:
  /// **'{count} files selected'**
  String filesSelected(int count);

  /// No description provided for @processingFileOf.
  ///
  /// In en, this message translates to:
  /// **'Processing {current} of {total}...'**
  String processingFileOf(int current, int total);

  /// No description provided for @importingFileProgress.
  ///
  /// In en, this message translates to:
  /// **'Importing {current}/{total}: {name}'**
  String importingFileProgress(int current, int total, String name);

  /// No description provided for @multipleAudioAdded.
  ///
  /// In en, this message translates to:
  /// **'{count} items added'**
  String multipleAudioAdded(int count);

  /// No description provided for @audioImportedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} items imported'**
  String audioImportedCount(int count);

  /// No description provided for @audioImportedWithSubtitleCount.
  ///
  /// In en, this message translates to:
  /// **'{count} with subtitles'**
  String audioImportedWithSubtitleCount(int count);

  /// No description provided for @duplicatesSkipped.
  ///
  /// In en, this message translates to:
  /// **'Skipped {count} duplicates'**
  String duplicatesSkipped(int count);

  /// No description provided for @importFailedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} failed'**
  String importFailedCount(int count);

  /// No description provided for @duplicatesSkippedDetail.
  ///
  /// In en, this message translates to:
  /// **'The following files have identical content to items already in this collection and were skipped:'**
  String get duplicatesSkippedDetail;

  /// No description provided for @duplicateExistingFileName.
  ///
  /// In en, this message translates to:
  /// **'Duplicate file name: {name}'**
  String duplicateExistingFileName(String name);

  /// No description provided for @duplicateOfExisting.
  ///
  /// In en, this message translates to:
  /// **'Same content as \"{name}\"'**
  String duplicateOfExisting(String name);

  /// No description provided for @removeFile.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get removeFile;

  /// No description provided for @dictionaryLookupFailed.
  ///
  /// In en, this message translates to:
  /// **'Lookup failed. Check your network and try again'**
  String get dictionaryLookupFailed;

  /// No description provided for @dictionaryBaseFormHint.
  ///
  /// In en, this message translates to:
  /// **'Showing results for base form “{lemma}”'**
  String dictionaryBaseFormHint(String lemma);

  /// No description provided for @download.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get download;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @mediaPreparingHint.
  ///
  /// In en, this message translates to:
  /// **'Downloading audio and subtitles…'**
  String get mediaPreparingHint;

  /// No description provided for @guideNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get guideNext;

  /// No description provided for @guideDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get guideDone;

  /// No description provided for @guideSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get guideSkip;

  /// No description provided for @guideLibraryCreateCollectionDescription.
  ///
  /// In en, this message translates to:
  /// **'Tap here to create a new collection.'**
  String get guideLibraryCreateCollectionDescription;

  /// No description provided for @guideCollectionAudioMenuDescription.
  ///
  /// In en, this message translates to:
  /// **'Tap here to manage this audio\'s subtitles, the collection it belongs to, tags, and more.'**
  String get guideCollectionAudioMenuDescription;

  /// No description provided for @guideCollectionUploadDescription.
  ///
  /// In en, this message translates to:
  /// **'Tap here to upload your own audio.'**
  String get guideCollectionUploadDescription;

  /// No description provided for @guidePlanAddSubtitleTitle.
  ///
  /// In en, this message translates to:
  /// **'Add subtitles'**
  String get guidePlanAddSubtitleTitle;

  /// No description provided for @guidePlanAddSubtitleDescription.
  ///
  /// In en, this message translates to:
  /// **'Generate subtitles with AI in one tap, or upload a local subtitle file. You can start practicing this audio right after.'**
  String get guidePlanAddSubtitleDescription;

  /// No description provided for @guidePlanFreePlayTitle.
  ///
  /// In en, this message translates to:
  /// **'Listen Your Way'**
  String get guidePlanFreePlayTitle;

  /// No description provided for @guidePlanFreePlayDescription.
  ///
  /// In en, this message translates to:
  /// **'A flexible, all-in-one audio player for listening in your own way and at your own pace.'**
  String get guidePlanFreePlayDescription;

  /// No description provided for @guidePlanStartLearningTitle.
  ///
  /// In en, this message translates to:
  /// **'Follow the default practice plan'**
  String get guidePlanStartLearningTitle;

  /// No description provided for @guidePlanStartLearningDescription.
  ///
  /// In en, this message translates to:
  /// **'Tap here to follow the default practice plan step by step. Echo Loop will guide you and remind you to review at the right time.'**
  String get guidePlanStartLearningDescription;

  /// No description provided for @guidePlanPauseLearningTitle.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get guidePlanPauseLearningTitle;

  /// No description provided for @guidePlanPauseLearningDescription.
  ///
  /// In en, this message translates to:
  /// **'If you no longer want to practice this audio, tap here to pause anytime. Review reminders will stop, and you can resume with one tap later.'**
  String get guidePlanPauseLearningDescription;

  /// No description provided for @guideRetellSkipTitle.
  ///
  /// In en, this message translates to:
  /// **'Skip retelling this time'**
  String get guideRetellSkipTitle;

  /// No description provided for @guideRetellSkipDescription.
  ///
  /// In en, this message translates to:
  /// **'Retelling builds spoken English fast. If you want to focus on listening for now, tap here to skip this step.'**
  String get guideRetellSkipDescription;

  /// No description provided for @learningProgressLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load learning progress. Please try again later.'**
  String get learningProgressLoadFailed;

  /// No description provided for @guideStudyStatsHeaderTitle.
  ///
  /// In en, this message translates to:
  /// **'Today at a glance'**
  String get guideStudyStatsHeaderTitle;

  /// No description provided for @guideStudyStatsHeaderDescription.
  ///
  /// In en, this message translates to:
  /// **'Your listening time, speaking practice time, and new vocabulary for today are all summarized here. Tap a card or bar for a more detailed breakdown.'**
  String get guideStudyStatsHeaderDescription;

  /// No description provided for @guideStudyStreakDescription.
  ///
  /// In en, this message translates to:
  /// **'Tap here to view your learning calendar.'**
  String get guideStudyStreakDescription;

  /// No description provided for @guideFavoritesSentencesListDescription.
  ///
  /// In en, this message translates to:
  /// **'Your saved sentences, grouped by source.'**
  String get guideFavoritesSentencesListDescription;

  /// No description provided for @guideFavoritesVocabularyListDescription.
  ///
  /// In en, this message translates to:
  /// **'Your saved words, phrases, and chunks.'**
  String get guideFavoritesVocabularyListDescription;

  /// No description provided for @guideSentenceTileBodyDescription.
  ///
  /// In en, this message translates to:
  /// **'Tap the sentence to play from here.'**
  String get guideSentenceTileBodyDescription;

  /// No description provided for @guideSentenceTileExplanationDescription.
  ///
  /// In en, this message translates to:
  /// **'Tap the explanation icon on the left to view this sentence\'s explanation.'**
  String get guideSentenceTileExplanationDescription;

  /// No description provided for @viewSentenceExplanation.
  ///
  /// In en, this message translates to:
  /// **'View sentence explanation'**
  String get viewSentenceExplanation;

  /// No description provided for @guideSubtitleEditorBoundaryHandleDescription.
  ///
  /// In en, this message translates to:
  /// **'Drag the red or green handles on the waveform to adjust the current sentence\'s start and end time.'**
  String get guideSubtitleEditorBoundaryHandleDescription;

  /// No description provided for @guideSubtitleEditorSentencePlayDescription.
  ///
  /// In en, this message translates to:
  /// **'Tap the play button on the left to play this sentence.'**
  String get guideSubtitleEditorSentencePlayDescription;

  /// No description provided for @guideSubtitleEditorSentenceMenuDescription.
  ///
  /// In en, this message translates to:
  /// **'Tap the menu on the right to merge or delete this sentence.'**
  String get guideSubtitleEditorSentenceMenuDescription;

  /// No description provided for @guideSentenceAnnotationSentenceDescription.
  ///
  /// In en, this message translates to:
  /// **'Tap or press and hold to select text and look up words.'**
  String get guideSentenceAnnotationSentenceDescription;

  /// No description provided for @guideSentenceAnnotationSenseGroupDescription.
  ///
  /// In en, this message translates to:
  /// **'Break the sentence into chunks to make long, complex lines easier to follow.'**
  String get guideSentenceAnnotationSenseGroupDescription;

  /// No description provided for @guideSentenceAnnotationAnalysisDescription.
  ///
  /// In en, this message translates to:
  /// **'Check the grammar, key phrases and listening tips for this sentence.'**
  String get guideSentenceAnnotationAnalysisDescription;

  /// No description provided for @resetNewUserGuide.
  ///
  /// In en, this message translates to:
  /// **'Reset New User Guide'**
  String get resetNewUserGuide;

  /// No description provided for @resetNewUserGuideDone.
  ///
  /// In en, this message translates to:
  /// **'New user guide has been reset'**
  String get resetNewUserGuideDone;

  /// No description provided for @resetOnboarding.
  ///
  /// In en, this message translates to:
  /// **'Reset Onboarding Survey'**
  String get resetOnboarding;

  /// No description provided for @resetOnboardingDone.
  ///
  /// In en, this message translates to:
  /// **'Onboarding reset; please restart the app to retake the survey'**
  String get resetOnboardingDone;

  /// No description provided for @discoverCommunityCollections.
  ///
  /// In en, this message translates to:
  /// **'Discover Resources'**
  String get discoverCommunityCollections;

  /// No description provided for @discoverCategoryAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get discoverCategoryAll;

  /// No description provided for @discoverEmpty.
  ///
  /// In en, this message translates to:
  /// **'No curated collections yet'**
  String get discoverEmpty;

  /// No description provided for @discoverLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load, tap to retry'**
  String get discoverLoadFailed;

  /// No description provided for @discoverRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get discoverRetry;

  /// No description provided for @discoverPodcastEntryTitle.
  ///
  /// In en, this message translates to:
  /// **'Apple Podcasts'**
  String get discoverPodcastEntryTitle;

  /// No description provided for @discoverPodcastEmpty.
  ///
  /// In en, this message translates to:
  /// **'No curated podcasts yet'**
  String get discoverPodcastEmpty;

  /// No description provided for @podcastSignInRequiredMessage.
  ///
  /// In en, this message translates to:
  /// **'Sign in to add curated podcasts to My Collections and keep learning future episodes.'**
  String get podcastSignInRequiredMessage;

  /// No description provided for @podcastPreviewSubscribeFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to add. Some RSS feeds or Apple Podcasts may be unavailable on the current network. Try again later or switch networks.'**
  String get podcastPreviewSubscribeFailed;

  /// No description provided for @podcastEnrollNeededTitle.
  ///
  /// In en, this message translates to:
  /// **'Add Podcast First'**
  String get podcastEnrollNeededTitle;

  /// No description provided for @podcastEnrollNeededMessage.
  ///
  /// In en, this message translates to:
  /// **'Add this podcast to My Collections, then you can download and learn this episode.'**
  String get podcastEnrollNeededMessage;

  /// No description provided for @podcastPreviewNetworkFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not fetch podcast content. Apple Podcasts or some RSS feeds may be unavailable on the current network. Try again later or switch networks.'**
  String get podcastPreviewNetworkFailed;

  /// No description provided for @podcastPreviewAppleFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not recognize the Apple Podcast link. The current network may not reach Apple\'s podcast lookup service. Try again later or switch networks.'**
  String get podcastPreviewAppleFailed;

  /// No description provided for @podcastPreviewParseFailed.
  ///
  /// In en, this message translates to:
  /// **'This podcast feed format is not supported, so the episode list could not be read.'**
  String get podcastPreviewParseFailed;

  /// No description provided for @podcastFeedBlocked.
  ///
  /// In en, this message translates to:
  /// **'This podcast source is blocking automated access on the current network. Try again later or switch to a different network.'**
  String get podcastFeedBlocked;

  /// No description provided for @podcastPreviewEmpty.
  ///
  /// In en, this message translates to:
  /// **'No episodes were found yet.'**
  String get podcastPreviewEmpty;

  /// No description provided for @localCollectionBadge.
  ///
  /// In en, this message translates to:
  /// **'Local'**
  String get localCollectionBadge;

  /// No description provided for @communityBadge.
  ///
  /// In en, this message translates to:
  /// **'Shared'**
  String get communityBadge;

  /// No description provided for @communityDeprecatedBadge.
  ///
  /// In en, this message translates to:
  /// **'Removed'**
  String get communityDeprecatedBadge;

  /// No description provided for @podcastCollectionBadge.
  ///
  /// In en, this message translates to:
  /// **'Podcast'**
  String get podcastCollectionBadge;

  /// No description provided for @addToMyCollections.
  ///
  /// In en, this message translates to:
  /// **'Add to My Collections'**
  String get addToMyCollections;

  /// No description provided for @communityCollectionSignInRequiredTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to add collections'**
  String get communityCollectionSignInRequiredTitle;

  /// No description provided for @communityCollectionSignInRequiredMessage.
  ///
  /// In en, this message translates to:
  /// **'Sign in to add shared collections to My Collections and sync new files.'**
  String get communityCollectionSignInRequiredMessage;

  /// No description provided for @favoriteSignInRequiredTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to save favorites'**
  String get favoriteSignInRequiredTitle;

  /// No description provided for @favoriteSignInRequiredMessage.
  ///
  /// In en, this message translates to:
  /// **'Favorites sync to your account. Sign in to save them.'**
  String get favoriteSignInRequiredMessage;

  /// No description provided for @goLearn.
  ///
  /// In en, this message translates to:
  /// **'Start Practicing'**
  String get goLearn;

  /// No description provided for @communityCollectionAdded.
  ///
  /// In en, this message translates to:
  /// **'Added'**
  String get communityCollectionAdded;

  /// No description provided for @removeCollection.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get removeCollection;

  /// No description provided for @enrollSucceeded.
  ///
  /// In en, this message translates to:
  /// **'Added to My Collections'**
  String get enrollSucceeded;

  /// No description provided for @enrollFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to add, please check your network and retry'**
  String get enrollFailed;

  /// No description provided for @removeCollectionConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove \"{name}\"?'**
  String removeCollectionConfirmTitle(String name);

  /// No description provided for @deleteLearningDataHint.
  ///
  /// In en, this message translates to:
  /// **'Learning records and saved sentences and vocabulary will also be deleted. This cannot be undone.'**
  String get deleteLearningDataHint;

  /// No description provided for @communityCollectionDeprecated.
  ///
  /// In en, this message translates to:
  /// **'This collection has been removed. You can still use the local copy.'**
  String get communityCollectionDeprecated;

  /// No description provided for @communityCollectionRefreshFailed.
  ///
  /// In en, this message translates to:
  /// **'Sync failed. Pull down to retry.'**
  String get communityCollectionRefreshFailed;

  /// No description provided for @communityFileUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This file was removed from the shared collection'**
  String get communityFileUnavailable;

  /// No description provided for @communityFilesRemoved.
  ///
  /// In en, this message translates to:
  /// **'{count} files were removed from shared collections'**
  String communityFilesRemoved(int count);

  /// No description provided for @downloadCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel Download'**
  String get downloadCancel;

  /// No description provided for @downloadFailed.
  ///
  /// In en, this message translates to:
  /// **'{name} download failed, please retry'**
  String downloadFailed(String name);

  /// No description provided for @updateCommunitySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Update Subtitles'**
  String get updateCommunitySubtitle;

  /// No description provided for @communitySubtitleUpdated.
  ///
  /// In en, this message translates to:
  /// **'Subtitles updated'**
  String get communitySubtitleUpdated;

  /// No description provided for @communitySubtitleUpdateFailed.
  ///
  /// In en, this message translates to:
  /// **'Subtitles update failed, please retry'**
  String get communitySubtitleUpdateFailed;

  /// No description provided for @downloadLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get downloadLoading;

  /// No description provided for @backgroundDownloadRunningTitle.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get backgroundDownloadRunningTitle;

  /// No description provided for @backgroundDownloadCompleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Download complete'**
  String get backgroundDownloadCompleteTitle;

  /// No description provided for @backgroundDownloadFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Download failed'**
  String get backgroundDownloadFailedTitle;

  /// No description provided for @onboardingBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get onboardingBack;

  /// No description provided for @onboardingContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get onboardingContinue;

  /// No description provided for @onboardingExamPrompt.
  ///
  /// In en, this message translates to:
  /// **'Which exam are you currently preparing for?'**
  String get onboardingExamPrompt;

  /// No description provided for @onboardingExamGaokao.
  ///
  /// In en, this message translates to:
  /// **'China\'s Gaokao'**
  String get onboardingExamGaokao;

  /// No description provided for @onboardingExamCet.
  ///
  /// In en, this message translates to:
  /// **'CET-4 / CET-6'**
  String get onboardingExamCet;

  /// No description provided for @onboardingExamTem.
  ///
  /// In en, this message translates to:
  /// **'TEM-4 / TEM-8'**
  String get onboardingExamTem;

  /// No description provided for @onboardingExamIelts.
  ///
  /// In en, this message translates to:
  /// **'IELTS'**
  String get onboardingExamIelts;

  /// No description provided for @onboardingExamToefl.
  ///
  /// In en, this message translates to:
  /// **'TOEFL'**
  String get onboardingExamToefl;

  /// No description provided for @onboardingExamOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get onboardingExamOther;

  /// No description provided for @onboardingSummaryEyebrow.
  ///
  /// In en, this message translates to:
  /// **'Did you know?'**
  String get onboardingSummaryEyebrow;

  /// No description provided for @onboardingSummaryHeadline.
  ///
  /// In en, this message translates to:
  /// **'Improving listening & speaking\nisn\'t about practicing with more materials,\nit\'s about practicing more thoroughly.'**
  String get onboardingSummaryHeadline;

  /// No description provided for @onboardingSummaryPoint1.
  ///
  /// In en, this message translates to:
  /// **'Practice with audio that matches your level'**
  String get onboardingSummaryPoint1;

  /// No description provided for @onboardingSummaryPoint2.
  ///
  /// In en, this message translates to:
  /// **'Understand what you hear in chunks and master vocabulary in context.'**
  String get onboardingSummaryPoint2;

  /// No description provided for @onboardingSummaryPoint3.
  ///
  /// In en, this message translates to:
  /// **'Develop a natural feel for English through extensive close listening and repetition.'**
  String get onboardingSummaryPoint3;

  /// No description provided for @onboardingSummaryPoint4.
  ///
  /// In en, this message translates to:
  /// **'Practice speaking through retelling, and turn what you hear into what you can say.'**
  String get onboardingSummaryPoint4;

  /// No description provided for @onboardingStart.
  ///
  /// In en, this message translates to:
  /// **'Start Practicing'**
  String get onboardingStart;

  /// No description provided for @onboardingQ1Prompt.
  ///
  /// In en, this message translates to:
  /// **'What\'s your main goal for improving your listening and speaking?'**
  String get onboardingQ1Prompt;

  /// No description provided for @onboardingQ1OptionExam.
  ///
  /// In en, this message translates to:
  /// **'For an exam'**
  String get onboardingQ1OptionExam;

  /// No description provided for @onboardingQ1OptionDaily.
  ///
  /// In en, this message translates to:
  /// **'Daily conversation'**
  String get onboardingQ1OptionDaily;

  /// No description provided for @onboardingQ1OptionWork.
  ///
  /// In en, this message translates to:
  /// **'Work'**
  String get onboardingQ1OptionWork;

  /// No description provided for @onboardingQ1OptionTravel.
  ///
  /// In en, this message translates to:
  /// **'Travel abroad'**
  String get onboardingQ1OptionTravel;

  /// No description provided for @onboardingQ1OptionContent.
  ///
  /// In en, this message translates to:
  /// **'Videos and podcasts'**
  String get onboardingQ1OptionContent;

  /// No description provided for @onboardingQ1OptionOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get onboardingQ1OptionOther;

  /// No description provided for @onboardingQ2Prompt.
  ///
  /// In en, this message translates to:
  /// **'How long do you plan to practice each day?'**
  String get onboardingQ2Prompt;

  /// No description provided for @onboardingQ2Option5.
  ///
  /// In en, this message translates to:
  /// **'About 5 minutes'**
  String get onboardingQ2Option5;

  /// No description provided for @onboardingQ2Option10.
  ///
  /// In en, this message translates to:
  /// **'About 10 minutes'**
  String get onboardingQ2Option10;

  /// No description provided for @onboardingQ2Option20.
  ///
  /// In en, this message translates to:
  /// **'About 20 minutes'**
  String get onboardingQ2Option20;

  /// No description provided for @onboardingQ2Option30.
  ///
  /// In en, this message translates to:
  /// **'30+ minutes'**
  String get onboardingQ2Option30;

  /// No description provided for @onboardingQ3Prompt.
  ///
  /// In en, this message translates to:
  /// **'How did you hear about us?'**
  String get onboardingQ3Prompt;

  /// No description provided for @onboardingQ3OptionAppStore.
  ///
  /// In en, this message translates to:
  /// **'App Store'**
  String get onboardingQ3OptionAppStore;

  /// No description provided for @onboardingQ3OptionYoutube.
  ///
  /// In en, this message translates to:
  /// **'YouTube'**
  String get onboardingQ3OptionYoutube;

  /// No description provided for @onboardingQ3OptionReddit.
  ///
  /// In en, this message translates to:
  /// **'Reddit'**
  String get onboardingQ3OptionReddit;

  /// No description provided for @onboardingQ3OptionXTwitter.
  ///
  /// In en, this message translates to:
  /// **'X / Twitter'**
  String get onboardingQ3OptionXTwitter;

  /// No description provided for @onboardingQ3OptionXiaohongshu.
  ///
  /// In en, this message translates to:
  /// **'Xiaohongshu'**
  String get onboardingQ3OptionXiaohongshu;

  /// No description provided for @onboardingQ3OptionWechat.
  ///
  /// In en, this message translates to:
  /// **'WeChat'**
  String get onboardingQ3OptionWechat;

  /// No description provided for @onboardingQ3OptionBilibili.
  ///
  /// In en, this message translates to:
  /// **'Bilibili'**
  String get onboardingQ3OptionBilibili;

  /// No description provided for @onboardingQ3OptionGithub.
  ///
  /// In en, this message translates to:
  /// **'GitHub'**
  String get onboardingQ3OptionGithub;

  /// No description provided for @onboardingQ3OptionFriend.
  ///
  /// In en, this message translates to:
  /// **'Friends'**
  String get onboardingQ3OptionFriend;

  /// No description provided for @onboardingQ3OptionOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get onboardingQ3OptionOther;

  /// No description provided for @onboardingQ3OptionShortVideo.
  ///
  /// In en, this message translates to:
  /// **'Short videos'**
  String get onboardingQ3OptionShortVideo;

  /// No description provided for @onboardingQ3OptionSearchEngine.
  ///
  /// In en, this message translates to:
  /// **'Search engine'**
  String get onboardingQ3OptionSearchEngine;

  /// No description provided for @onboardingQ3OptionAiAssistant.
  ///
  /// In en, this message translates to:
  /// **'AI Assistant'**
  String get onboardingQ3OptionAiAssistant;

  /// No description provided for @onboardingQ3OptionTeacherSchool.
  ///
  /// In en, this message translates to:
  /// **'Teacher or school'**
  String get onboardingQ3OptionTeacherSchool;

  /// No description provided for @onboardingQ3OtherHint.
  ///
  /// In en, this message translates to:
  /// **'Optional: where did you hear about us?'**
  String get onboardingQ3OtherHint;

  /// No description provided for @onboardingPermissionsHint.
  ///
  /// In en, this message translates to:
  /// **'To ensure the best experience, we\'ll request these permissions'**
  String get onboardingPermissionsHint;

  /// No description provided for @onboardingPermissionsNotification.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get onboardingPermissionsNotification;

  /// No description provided for @onboardingPermissionsMicrophone.
  ///
  /// In en, this message translates to:
  /// **'Microphone'**
  String get onboardingPermissionsMicrophone;

  /// No description provided for @playbackSection.
  ///
  /// In en, this message translates to:
  /// **'Playback'**
  String get playbackSection;

  /// No description provided for @learningSection.
  ///
  /// In en, this message translates to:
  /// **'Learning'**
  String get learningSection;

  /// No description provided for @learningSettings.
  ///
  /// In en, this message translates to:
  /// **'Learning Settings'**
  String get learningSettings;

  /// No description provided for @dailyGoalSetting.
  ///
  /// In en, this message translates to:
  /// **'Daily study goal'**
  String get dailyGoalSetting;

  /// No description provided for @dailyGoalSettingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'How long you plan to study each day'**
  String get dailyGoalSettingSubtitle;

  /// No description provided for @dailyGoalMinutesValue.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String dailyGoalMinutesValue(int minutes);

  /// No description provided for @activityDayCheckedInSemantics.
  ///
  /// In en, this message translates to:
  /// **', daily goal completed'**
  String get activityDayCheckedInSemantics;

  /// No description provided for @dailyGoalTodayTitle.
  ///
  /// In en, this message translates to:
  /// **'Today\'s goal'**
  String get dailyGoalTodayTitle;

  /// No description provided for @dailyGoalStudiedLabel.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min studied'**
  String dailyGoalStudiedLabel(int minutes);

  /// No description provided for @dailyGoalTargetLabel.
  ///
  /// In en, this message translates to:
  /// **'Goal {minutes} min'**
  String dailyGoalTargetLabel(int minutes);

  /// No description provided for @dailyGoalTodayCheckedIn.
  ///
  /// In en, this message translates to:
  /// **'Checked in today'**
  String get dailyGoalTodayCheckedIn;

  /// No description provided for @monthlyCheckInDays.
  ///
  /// In en, this message translates to:
  /// **'Check-in days'**
  String get monthlyCheckInDays;

  /// No description provided for @activityLegendCheckedIn.
  ///
  /// In en, this message translates to:
  /// **'Daily goal completed'**
  String get activityLegendCheckedIn;

  /// No description provided for @dailyGoalAchievedTitle.
  ///
  /// In en, this message translates to:
  /// **'Daily goal achieved!'**
  String get dailyGoalAchievedTitle;

  /// No description provided for @dailyGoalCompletedToast.
  ///
  /// In en, this message translates to:
  /// **'Today\'s {minutes}-minute study goal is complete!'**
  String dailyGoalCompletedToast(int minutes);

  /// No description provided for @showRecommendationToggle.
  ///
  /// In en, this message translates to:
  /// **'Show recommendation card'**
  String get showRecommendationToggle;

  /// No description provided for @showRecommendationSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Show the \"Recommended for you\" card on the Study page'**
  String get showRecommendationSubtitle;

  /// No description provided for @hideRecommendationTooltip.
  ///
  /// In en, this message translates to:
  /// **'Hide recommendation'**
  String get hideRecommendationTooltip;

  /// No description provided for @hideRecommendationTitle.
  ///
  /// In en, this message translates to:
  /// **'Hide recommendation card?'**
  String get hideRecommendationTitle;

  /// No description provided for @hideRecommendationMessage.
  ///
  /// In en, this message translates to:
  /// **'The Study page will stop showing recommendations. To bring it back, turn it on again in Profile › Display Settings.'**
  String get hideRecommendationMessage;

  /// No description provided for @showWeeklyChartToggle.
  ///
  /// In en, this message translates to:
  /// **'Show weekly study chart'**
  String get showWeeklyChartToggle;

  /// No description provided for @showWeeklyChartSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Show the weekly study time chart on the Study page'**
  String get showWeeklyChartSubtitle;

  /// No description provided for @showPlaybackSpeedButtonToggle.
  ///
  /// In en, this message translates to:
  /// **'Show playback speed button'**
  String get showPlaybackSpeedButtonToggle;

  /// No description provided for @showPlaybackSpeedButtonSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Show the playback speed button in the playback controls of learning tasks.'**
  String get showPlaybackSpeedButtonSubtitle;

  /// No description provided for @playbackSpeedDragHint.
  ///
  /// In en, this message translates to:
  /// **'Slide up or down · release to apply'**
  String get playbackSpeedDragHint;

  /// No description provided for @hideWeeklyChartTooltip.
  ///
  /// In en, this message translates to:
  /// **'Hide weekly chart'**
  String get hideWeeklyChartTooltip;

  /// No description provided for @hideWeeklyChartTitle.
  ///
  /// In en, this message translates to:
  /// **'Hide weekly study chart?'**
  String get hideWeeklyChartTitle;

  /// No description provided for @hideWeeklyChartMessage.
  ///
  /// In en, this message translates to:
  /// **'The Study page will stop showing the weekly study chart. To bring it back, turn it on again in Profile › Display Settings.'**
  String get hideWeeklyChartMessage;

  /// No description provided for @speakingPracticeSection.
  ///
  /// In en, this message translates to:
  /// **'Speaking practice'**
  String get speakingPracticeSection;

  /// No description provided for @autoSkipRetellToggle.
  ///
  /// In en, this message translates to:
  /// **'Auto-skip retelling practice'**
  String get autoSkipRetellToggle;

  /// No description provided for @autoSkipRetellSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-skip retelling tasks in your learning plan'**
  String get autoSkipRetellSubtitle;

  /// No description provided for @autoShowAiExplanationToggle.
  ///
  /// In en, this message translates to:
  /// **'Auto-show AI explanation'**
  String get autoShowAiExplanationToggle;

  /// No description provided for @autoShowAiExplanationSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Automatically show selected AI help when you enter sentence explanations'**
  String get autoShowAiExplanationSubtitle;

  /// No description provided for @autoShowAiAnalysisToggle.
  ///
  /// In en, this message translates to:
  /// **'AI Analysis'**
  String get autoShowAiAnalysisToggle;

  /// No description provided for @autoShowAiTranslationToggle.
  ///
  /// In en, this message translates to:
  /// **'AI Translation'**
  String get autoShowAiTranslationToggle;

  /// No description provided for @autoShowAiSenseGroupsToggle.
  ///
  /// In en, this message translates to:
  /// **'AI Chunking'**
  String get autoShowAiSenseGroupsToggle;

  /// No description provided for @autoPlayRetellRecordingToggle.
  ///
  /// In en, this message translates to:
  /// **'Auto-play retelling recording'**
  String get autoPlayRetellRecordingToggle;

  /// No description provided for @autoPlayRetellRecordingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'After each retelling, automatically play your recording for pronunciation review'**
  String get autoPlayRetellRecordingSubtitle;

  /// No description provided for @autoPlayListenAndRepeatRecordingToggle.
  ///
  /// In en, this message translates to:
  /// **'Auto-play shadowing recording'**
  String get autoPlayListenAndRepeatRecordingToggle;

  /// No description provided for @autoPlayListenAndRepeatRecordingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'After you repeat a sentence, automatically play your recording for pronunciation review'**
  String get autoPlayListenAndRepeatRecordingSubtitle;

  /// No description provided for @autoSaveOnUnclearToggle.
  ///
  /// In en, this message translates to:
  /// **'Auto-save when marked Unclear'**
  String get autoSaveOnUnclearToggle;

  /// No description provided for @autoSaveOnUnclearSubtitle.
  ///
  /// In en, this message translates to:
  /// **'When on, tapping \"Unclear\" in intensive listening saves the sentence'**
  String get autoSaveOnUnclearSubtitle;

  /// No description provided for @unclearAutoSaveDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-save unclear sentences'**
  String get unclearAutoSaveDialogTitle;

  /// No description provided for @unclearAutoSaveDialogMessage.
  ///
  /// In en, this message translates to:
  /// **'When you tap \"Unclear\", the sentence is saved automatically so you can review it later.'**
  String get unclearAutoSaveDialogMessage;

  /// No description provided for @unclearAutoSaveSwitchOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get unclearAutoSaveSwitchOn;

  /// No description provided for @unclearAutoSaveSwitchOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get unclearAutoSaveSwitchOff;

  /// No description provided for @unclearAutoSaveDialogHint.
  ///
  /// In en, this message translates to:
  /// **'You can change this anytime in Me → Learning Settings.'**
  String get unclearAutoSaveDialogHint;

  /// No description provided for @unclearAutoSaveDialogConfirm.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get unclearAutoSaveDialogConfirm;

  /// No description provided for @retellSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get retellSkip;

  /// No description provided for @retellSkippedSuffix.
  ///
  /// In en, this message translates to:
  /// **'Skipped'**
  String get retellSkippedSuffix;

  /// No description provided for @skipSilenceTitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-skip Silence'**
  String get skipSilenceTitle;

  /// No description provided for @skipSilenceDescription.
  ///
  /// In en, this message translates to:
  /// **'Skip long silences between sentences'**
  String get skipSilenceDescription;

  /// No description provided for @playGapTitle.
  ///
  /// In en, this message translates to:
  /// **'Play Gaps Between Sentences'**
  String get playGapTitle;

  /// No description provided for @playGapDescription.
  ///
  /// In en, this message translates to:
  /// **'Play the picture and sound between sentences so the video does not jump'**
  String get playGapDescription;

  /// No description provided for @playGapVideoTitle.
  ///
  /// In en, this message translates to:
  /// **'Video materials'**
  String get playGapVideoTitle;

  /// No description provided for @playGapAudioTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio materials'**
  String get playGapAudioTitle;

  /// No description provided for @skipSilenceTakenOverByPlayGap.
  ///
  /// In en, this message translates to:
  /// **'Replaced by gap playback for video and audio, so silence is not skipped'**
  String get skipSilenceTakenOverByPlayGap;

  /// No description provided for @wordHighlightTitle.
  ///
  /// In en, this message translates to:
  /// **'Highlight Words During Playback'**
  String get wordHighlightTitle;

  /// No description provided for @wordHighlightDescription.
  ///
  /// In en, this message translates to:
  /// **'Highlight each word as it is spoken in the original audio'**
  String get wordHighlightDescription;

  /// No description provided for @resumeFromSentenceStartTitle.
  ///
  /// In en, this message translates to:
  /// **'Replay from Sentence Start'**
  String get resumeFromSentenceStartTitle;

  /// No description provided for @resumeFromSentenceStartEnabledDescription.
  ///
  /// In en, this message translates to:
  /// **'When replaying the current sentence, playback will start from its beginning'**
  String get resumeFromSentenceStartEnabledDescription;

  /// No description provided for @resumeFromSentenceStartDisabledDescription.
  ///
  /// In en, this message translates to:
  /// **'When replaying the current sentence, playback will resume from where you paused'**
  String get resumeFromSentenceStartDisabledDescription;

  /// No description provided for @silenceThreshold.
  ///
  /// In en, this message translates to:
  /// **'Silence Threshold'**
  String get silenceThreshold;

  /// No description provided for @silenceThresholdValue.
  ///
  /// In en, this message translates to:
  /// **'{seconds}s'**
  String silenceThresholdValue(int seconds);

  /// No description provided for @silenceSkipped.
  ///
  /// In en, this message translates to:
  /// **'Skipped {seconds}s of silence'**
  String silenceSkipped(int seconds);

  /// No description provided for @speechPermDialogTitleRequest.
  ///
  /// In en, this message translates to:
  /// **'Permissions Required'**
  String get speechPermDialogTitleRequest;

  /// No description provided for @speechPermDialogTitleDenied.
  ///
  /// In en, this message translates to:
  /// **'Permissions Denied'**
  String get speechPermDialogTitleDenied;

  /// No description provided for @speechPermDialogTitleRestricted.
  ///
  /// In en, this message translates to:
  /// **'Device Restricted'**
  String get speechPermDialogTitleRestricted;

  /// No description provided for @speechPermItemMic.
  ///
  /// In en, this message translates to:
  /// **'Microphone'**
  String get speechPermItemMic;

  /// No description provided for @speechPermItemMicDesc.
  ///
  /// In en, this message translates to:
  /// **'Record your speech for pronunciation evaluation'**
  String get speechPermItemMicDesc;

  /// No description provided for @speechPermStatusPending.
  ///
  /// In en, this message translates to:
  /// **'Not granted'**
  String get speechPermStatusPending;

  /// No description provided for @speechPermStatusDenied.
  ///
  /// In en, this message translates to:
  /// **'Denied'**
  String get speechPermStatusDenied;

  /// No description provided for @speechPermDeniedHint.
  ///
  /// In en, this message translates to:
  /// **'You once denied access. Please enable it in System Settings.'**
  String get speechPermDeniedHint;

  /// No description provided for @speechPermRestrictedHint.
  ///
  /// In en, this message translates to:
  /// **'Recording is restricted on this device by parental controls or MDM.'**
  String get speechPermRestrictedHint;

  /// No description provided for @speechPermActionGrant.
  ///
  /// In en, this message translates to:
  /// **'Grant'**
  String get speechPermActionGrant;

  /// No description provided for @speechPermActionOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get speechPermActionOpenSettings;

  /// No description provided for @speechPermUnsupportedToast.
  ///
  /// In en, this message translates to:
  /// **'Recording is not supported on this platform'**
  String get speechPermUnsupportedToast;

  /// No description provided for @authSignInTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Echo Loop'**
  String get authSignInTitle;

  /// No description provided for @authBrowserSignInPending.
  ///
  /// In en, this message translates to:
  /// **'Finish signing in with your browser'**
  String get authBrowserSignInPending;

  /// No description provided for @authContinueWithEmail.
  ///
  /// In en, this message translates to:
  /// **'Continue with Email Code'**
  String get authContinueWithEmail;

  /// No description provided for @authContinueWithApple.
  ///
  /// In en, this message translates to:
  /// **'Continue with Apple'**
  String get authContinueWithApple;

  /// No description provided for @authContinueWithGoogle.
  ///
  /// In en, this message translates to:
  /// **'Continue with Google'**
  String get authContinueWithGoogle;

  /// No description provided for @authGoogleUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Google sign-in is unavailable on this device. Use an email code instead.'**
  String get authGoogleUnavailable;

  /// No description provided for @authGoogleServicesOutdated.
  ///
  /// In en, this message translates to:
  /// **'Google services are outdated. Please update and try again.'**
  String get authGoogleServicesOutdated;

  /// No description provided for @authEmailOtpDescription.
  ///
  /// In en, this message translates to:
  /// **'Enter your email and we will send a one-time code.'**
  String get authEmailOtpDescription;

  /// No description provided for @authEmailOtpAutoCreateHint.
  ///
  /// In en, this message translates to:
  /// **'First-time use will create your account automatically.'**
  String get authEmailOtpAutoCreateHint;

  /// No description provided for @authEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get authEmailLabel;

  /// No description provided for @authOtpLabel.
  ///
  /// In en, this message translates to:
  /// **'6-digit code'**
  String get authOtpLabel;

  /// No description provided for @authOtpRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter the 6-digit code'**
  String get authOtpRequired;

  /// No description provided for @authOtpInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid 6-digit code'**
  String get authOtpInvalid;

  /// No description provided for @authOtpIncorrectOrExpired.
  ///
  /// In en, this message translates to:
  /// **'Verification code is incorrect or expired.'**
  String get authOtpIncorrectOrExpired;

  /// No description provided for @authOtpHelpText.
  ///
  /// In en, this message translates to:
  /// **'Check spam if you do not see the email.'**
  String get authOtpHelpText;

  /// No description provided for @authSendOtpButton.
  ///
  /// In en, this message translates to:
  /// **'Send Code'**
  String get authSendOtpButton;

  /// No description provided for @authSendingOtp.
  ///
  /// In en, this message translates to:
  /// **'Sending code'**
  String get authSendingOtp;

  /// No description provided for @authVerifyOtpButton.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get authVerifyOtpButton;

  /// No description provided for @authVerifyingOtp.
  ///
  /// In en, this message translates to:
  /// **'Verifying'**
  String get authVerifyingOtp;

  /// No description provided for @authResendOtpButton.
  ///
  /// In en, this message translates to:
  /// **'Resend code'**
  String get authResendOtpButton;

  /// No description provided for @authResendOtpCountdown.
  ///
  /// In en, this message translates to:
  /// **'{seconds}s until resend'**
  String authResendOtpCountdown(int seconds);

  /// No description provided for @authOtpResent.
  ///
  /// In en, this message translates to:
  /// **'A new code has been sent.'**
  String get authOtpResent;

  /// No description provided for @authPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get authPasswordLabel;

  /// No description provided for @authSignInButton.
  ///
  /// In en, this message translates to:
  /// **'Sign In'**
  String get authSignInButton;

  /// No description provided for @authSigningIn.
  ///
  /// In en, this message translates to:
  /// **'Signing in'**
  String get authSigningIn;

  /// No description provided for @authCheckEmailTitle.
  ///
  /// In en, this message translates to:
  /// **'Check your email'**
  String get authCheckEmailTitle;

  /// No description provided for @authCheckEmailMessage.
  ///
  /// In en, this message translates to:
  /// **'We sent a 6-digit code to {email}.'**
  String authCheckEmailMessage(String email);

  /// No description provided for @authEmailRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your email'**
  String get authEmailRequired;

  /// No description provided for @authEmailInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid email'**
  String get authEmailInvalid;

  /// No description provided for @authPasswordRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your password'**
  String get authPasswordRequired;

  /// No description provided for @authPasswordTooShort.
  ///
  /// In en, this message translates to:
  /// **'Password must be at least 6 characters'**
  String get authPasswordTooShort;

  /// No description provided for @authUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Authentication is not configured yet.'**
  String get authUnavailable;

  /// No description provided for @authUnknownError.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get authUnknownError;

  /// No description provided for @authTermsAgreementPrefix.
  ///
  /// In en, this message translates to:
  /// **'I have read and agree to the'**
  String get authTermsAgreementPrefix;

  /// No description provided for @authTermsContinuationPrefix.
  ///
  /// In en, this message translates to:
  /// **'By continuing, you agree to the'**
  String get authTermsContinuationPrefix;

  /// No description provided for @authTermsJoiner.
  ///
  /// In en, this message translates to:
  /// **' and '**
  String get authTermsJoiner;

  /// No description provided for @authTermsOfService.
  ///
  /// In en, this message translates to:
  /// **'Terms of Service'**
  String get authTermsOfService;

  /// No description provided for @authPrivacyPolicy.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get authPrivacyPolicy;

  /// No description provided for @authSignedInStatus.
  ///
  /// In en, this message translates to:
  /// **'Signed in'**
  String get authSignedInStatus;

  /// No description provided for @authSignedOutStatus.
  ///
  /// In en, this message translates to:
  /// **'Signed out'**
  String get authSignedOutStatus;

  /// No description provided for @authSignedInWithApple.
  ///
  /// In en, this message translates to:
  /// **'Signed in with Apple'**
  String get authSignedInWithApple;

  /// No description provided for @authSignedInWithGoogle.
  ///
  /// In en, this message translates to:
  /// **'Signed in with Google'**
  String get authSignedInWithGoogle;

  /// No description provided for @authAppleAccount.
  ///
  /// In en, this message translates to:
  /// **'Apple account'**
  String get authAppleAccount;

  /// No description provided for @authEmailUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Email unavailable'**
  String get authEmailUnavailable;

  /// No description provided for @authGoogleAccount.
  ///
  /// In en, this message translates to:
  /// **'Google account'**
  String get authGoogleAccount;

  /// No description provided for @authSignOut.
  ///
  /// In en, this message translates to:
  /// **'Sign Out'**
  String get authSignOut;

  /// No description provided for @editSubtitles.
  ///
  /// In en, this message translates to:
  /// **'Edit subtitles'**
  String get editSubtitles;

  /// No description provided for @mergeWithNextSentence.
  ///
  /// In en, this message translates to:
  /// **'Merge with next'**
  String get mergeWithNextSentence;

  /// No description provided for @deleteSentence.
  ///
  /// In en, this message translates to:
  /// **'Delete sentence'**
  String get deleteSentence;

  /// No description provided for @playSentence.
  ///
  /// In en, this message translates to:
  /// **'Play sentence'**
  String get playSentence;

  /// No description provided for @stopPlayback.
  ///
  /// In en, this message translates to:
  /// **'Stop playback'**
  String get stopPlayback;

  /// No description provided for @editWord.
  ///
  /// In en, this message translates to:
  /// **'Edit word'**
  String get editWord;

  /// No description provided for @splitSentenceHere.
  ///
  /// In en, this message translates to:
  /// **'Split sentence here'**
  String get splitSentenceHere;

  /// No description provided for @wordEditAction.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get wordEditAction;

  /// No description provided for @wordSplitBeforeAction.
  ///
  /// In en, this message translates to:
  /// **'Split'**
  String get wordSplitBeforeAction;

  /// No description provided for @redo.
  ///
  /// In en, this message translates to:
  /// **'Redo'**
  String get redo;

  /// No description provided for @mergeWithPreviousSentence.
  ///
  /// In en, this message translates to:
  /// **'Merge with previous'**
  String get mergeWithPreviousSentence;

  /// No description provided for @subtitleEditSentenceText.
  ///
  /// In en, this message translates to:
  /// **'Edit text'**
  String get subtitleEditSentenceText;

  /// No description provided for @subtitleInsertSentenceAbove.
  ///
  /// In en, this message translates to:
  /// **'Insert sentence above'**
  String get subtitleInsertSentenceAbove;

  /// No description provided for @subtitleInsertSentenceBelow.
  ///
  /// In en, this message translates to:
  /// **'Insert sentence below'**
  String get subtitleInsertSentenceBelow;

  /// No description provided for @subtitleInsertSentenceNoGap.
  ///
  /// In en, this message translates to:
  /// **'No gap here. Drag boundaries to make room first.'**
  String get subtitleInsertSentenceNoGap;

  /// No description provided for @subtitleAddSentenceHere.
  ///
  /// In en, this message translates to:
  /// **'Add sentence'**
  String get subtitleAddSentenceHere;

  /// No description provided for @subtitleNewSentenceHint.
  ///
  /// In en, this message translates to:
  /// **'Type the new sentence'**
  String get subtitleNewSentenceHint;

  /// No description provided for @subtitleTextEditHint.
  ///
  /// In en, this message translates to:
  /// **'Enter to save · Esc to cancel'**
  String get subtitleTextEditHint;

  /// No description provided for @subtitleSplitAtCursor.
  ///
  /// In en, this message translates to:
  /// **'Split at cursor'**
  String get subtitleSplitAtCursor;

  /// No description provided for @insertWordBefore.
  ///
  /// In en, this message translates to:
  /// **'Insert word before'**
  String get insertWordBefore;

  /// No description provided for @insertWordAfter.
  ///
  /// In en, this message translates to:
  /// **'Insert word after'**
  String get insertWordAfter;

  /// No description provided for @deleteWord.
  ///
  /// In en, this message translates to:
  /// **'Delete word'**
  String get deleteWord;

  /// No description provided for @subtitleNewWordHint.
  ///
  /// In en, this message translates to:
  /// **'New word'**
  String get subtitleNewWordHint;

  /// No description provided for @subtitleEditsSaved.
  ///
  /// In en, this message translates to:
  /// **'Subtitle changes saved.'**
  String get subtitleEditsSaved;

  /// No description provided for @discardSubtitleEditsTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard changes?'**
  String get discardSubtitleEditsTitle;

  /// No description provided for @discardSubtitleEditsMessage.
  ///
  /// In en, this message translates to:
  /// **'Your subtitle changes have not been saved.'**
  String get discardSubtitleEditsMessage;

  /// No description provided for @discard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get discard;

  /// No description provided for @importAudio.
  ///
  /// In en, this message translates to:
  /// **'Import Media'**
  String get importAudio;

  /// No description provided for @importAudioFromFile.
  ///
  /// In en, this message translates to:
  /// **'Import from Files'**
  String get importAudioFromFile;

  /// No description provided for @importVideoFromGallery.
  ///
  /// In en, this message translates to:
  /// **'Import from Gallery'**
  String get importVideoFromGallery;

  /// No description provided for @selectVideo.
  ///
  /// In en, this message translates to:
  /// **'Select Video'**
  String get selectVideo;

  /// No description provided for @pickVideoFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read the video. Check photo library access and try again.'**
  String get pickVideoFailed;

  /// No description provided for @importAudioFromCloudDrive.
  ///
  /// In en, this message translates to:
  /// **'Import from Cloud Drive'**
  String get importAudioFromCloudDrive;

  /// No description provided for @cloudBadge.
  ///
  /// In en, this message translates to:
  /// **'Cloud'**
  String get cloudBadge;

  /// No description provided for @cloudConnectHint.
  ///
  /// In en, this message translates to:
  /// **'Choose a folder to create a collection. New audio and video appear automatically. Files download only when you tap them.'**
  String get cloudConnectHint;

  /// No description provided for @cloudCreate.
  ///
  /// In en, this message translates to:
  /// **'Create from Cloud Drive'**
  String get cloudCreate;

  /// No description provided for @cloudSubscribe.
  ///
  /// In en, this message translates to:
  /// **'Subscribe to this folder'**
  String get cloudSubscribe;

  /// No description provided for @cloudRefreshHint.
  ///
  /// In en, this message translates to:
  /// **'Double-click the title to refresh'**
  String get cloudRefreshHint;

  /// No description provided for @cloudEmpty.
  ///
  /// In en, this message translates to:
  /// **'No audio or video in this folder yet'**
  String get cloudEmpty;

  /// No description provided for @cloudError.
  ///
  /// In en, this message translates to:
  /// **'Could not read the cloud folder. Try again later.'**
  String get cloudError;

  /// No description provided for @cloudConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get cloudConnected;

  /// No description provided for @cloudDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get cloudDisconnected;

  /// No description provided for @cloudBoundAccount.
  ///
  /// In en, this message translates to:
  /// **'Linked account'**
  String get cloudBoundAccount;

  /// No description provided for @cloudLoginHint.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Baidu Netdisk with the account below. A different account cannot replace it.'**
  String get cloudLoginHint;

  /// No description provided for @cloudDisconnectHint.
  ///
  /// In en, this message translates to:
  /// **'All Baidu Netdisk collections on this device will stop syncing. Downloaded files will stay on this device.'**
  String get cloudDisconnectHint;

  /// No description provided for @cloudDisconnectFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not disconnect. Try again.'**
  String get cloudDisconnectFailed;

  /// No description provided for @cloudWrongLogin.
  ///
  /// In en, this message translates to:
  /// **'Wrong account. Sign in with the account below.'**
  String get cloudWrongLogin;

  /// No description provided for @cloudReconnect.
  ///
  /// In en, this message translates to:
  /// **'Connect the Baidu Netdisk account used to create this collection.'**
  String get cloudReconnect;

  /// No description provided for @cloudNetwork.
  ///
  /// In en, this message translates to:
  /// **'Could not connect to the drive. Check your network and retry.'**
  String get cloudNetwork;

  /// No description provided for @cloudMissingFolder.
  ///
  /// In en, this message translates to:
  /// **'Folder not found. Check whether it was moved or deleted.'**
  String get cloudMissingFolder;

  /// No description provided for @cloudRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Try again later.'**
  String get cloudRateLimited;

  /// No description provided for @cloudAccountChanged.
  ///
  /// In en, this message translates to:
  /// **'Switch back to the account used to create this collection.'**
  String get cloudAccountChanged;

  /// No description provided for @cloudAuthFailed.
  ///
  /// In en, this message translates to:
  /// **'Authorization incomplete. Reconnect Baidu Netdisk.'**
  String get cloudAuthFailed;

  /// No description provided for @removeCloudCollectionHint.
  ///
  /// In en, this message translates to:
  /// **'Learning records and saved sentences and vocabulary will also be deleted. This cannot be undone. Files in your cloud drive won\'t be affected.'**
  String get removeCloudCollectionHint;

  /// No description provided for @baiduNetdisk.
  ///
  /// In en, this message translates to:
  /// **'Baidu Netdisk'**
  String get baiduNetdisk;

  /// No description provided for @baiduNetdiskAllFiles.
  ///
  /// In en, this message translates to:
  /// **'All Files'**
  String get baiduNetdiskAllFiles;

  /// No description provided for @baiduNetdiskWaitingAuthorization.
  ///
  /// In en, this message translates to:
  /// **'Waiting for Baidu authorization...'**
  String get baiduNetdiskWaitingAuthorization;

  /// No description provided for @baiduNetdiskLoadingFiles.
  ///
  /// In en, this message translates to:
  /// **'Loading Baidu Netdisk files...'**
  String get baiduNetdiskLoadingFiles;

  /// No description provided for @baiduNetdiskImportFailed.
  ///
  /// In en, this message translates to:
  /// **'Baidu Netdisk import failed.'**
  String get baiduNetdiskImportFailed;

  /// No description provided for @baiduNetdiskConnectTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect Baidu Netdisk'**
  String get baiduNetdiskConnectTitle;

  /// No description provided for @baiduNetdiskConnectDescription.
  ///
  /// In en, this message translates to:
  /// **'Authorize Echo Loop to browse your Baidu Netdisk and import selected media files.'**
  String get baiduNetdiskConnectDescription;

  /// No description provided for @baiduNetdiskConnectAction.
  ///
  /// In en, this message translates to:
  /// **'Connect Baidu Netdisk'**
  String get baiduNetdiskConnectAction;

  /// No description provided for @baiduNetdiskSelectAllAction.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get baiduNetdiskSelectAllAction;

  /// No description provided for @baiduNetdiskClearSelectionAction.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get baiduNetdiskClearSelectionAction;

  /// No description provided for @baiduNetdiskAccountTooltip.
  ///
  /// In en, this message translates to:
  /// **'Baidu Netdisk account'**
  String get baiduNetdiskAccountTooltip;

  /// No description provided for @baiduNetdiskAccountTitle.
  ///
  /// In en, this message translates to:
  /// **'Baidu Netdisk account'**
  String get baiduNetdiskAccountTitle;

  /// No description provided for @baiduNetdiskUsername.
  ///
  /// In en, this message translates to:
  /// **'Baidu username'**
  String get baiduNetdiskUsername;

  /// No description provided for @baiduNetdiskNetdiskName.
  ///
  /// In en, this message translates to:
  /// **'Netdisk nickname'**
  String get baiduNetdiskNetdiskName;

  /// No description provided for @baiduNetdiskMembership.
  ///
  /// In en, this message translates to:
  /// **'Membership'**
  String get baiduNetdiskMembership;

  /// No description provided for @baiduNetdiskUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Not provided'**
  String get baiduNetdiskUnavailable;

  /// No description provided for @baiduNetdiskDisconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect Baidu Netdisk'**
  String get baiduNetdiskDisconnect;

  /// No description provided for @importAudioShort.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get importAudioShort;

  /// No description provided for @cancelImport.
  ///
  /// In en, this message translates to:
  /// **'Cancel Import'**
  String get cancelImport;

  /// No description provided for @cancelingImport.
  ///
  /// In en, this message translates to:
  /// **'Canceling Import…'**
  String get cancelingImport;

  /// No description provided for @importAudioAndSubtitleCount.
  ///
  /// In en, this message translates to:
  /// **'Import ({audioCount, plural, =0{} =1{1 item} other{{audioCount} items}}{subtitleCount, plural, =0{} =1{, 1 subtitle} other{, {subtitleCount} subtitles}})'**
  String importAudioAndSubtitleCount(int audioCount, int subtitleCount);

  /// No description provided for @audioUrlUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This link is not a supported audio format'**
  String get audioUrlUnsupported;

  /// No description provided for @audioDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to download audio'**
  String get audioDownloadFailed;

  /// No description provided for @audioDownloadInProgress.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get audioDownloadInProgress;

  /// No description provided for @audioQueued.
  ///
  /// In en, this message translates to:
  /// **'Queued'**
  String get audioQueued;

  /// No description provided for @audioNotDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Not downloaded'**
  String get audioNotDownloaded;

  /// No description provided for @audioDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get audioDownloading;

  /// No description provided for @baiduImportedToLibrary.
  ///
  /// In en, this message translates to:
  /// **'Imported to library'**
  String get baiduImportedToLibrary;

  /// No description provided for @baiduImportedToCollections.
  ///
  /// In en, this message translates to:
  /// **'Imported to: {names}'**
  String baiduImportedToCollections(String names);

  /// No description provided for @baiduImportDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Already exists'**
  String get baiduImportDuplicate;

  /// No description provided for @baiduSubtitleUnmatched.
  ///
  /// In en, this message translates to:
  /// **'No matching audio file'**
  String get baiduSubtitleUnmatched;

  /// No description provided for @baiduDisconnectActiveTitle.
  ///
  /// In en, this message translates to:
  /// **'Imports in progress'**
  String get baiduDisconnectActiveTitle;

  /// No description provided for @baiduDisconnectActiveMessage.
  ///
  /// In en, this message translates to:
  /// **'{count} file(s) are downloading or queued. Disconnecting will cancel them.'**
  String baiduDisconnectActiveMessage(int count);

  /// No description provided for @mediaQueued.
  ///
  /// In en, this message translates to:
  /// **'Queued...'**
  String get mediaQueued;

  /// No description provided for @mediaNotDownloadedTapToDownload.
  ///
  /// In en, this message translates to:
  /// **'Not downloaded yet. Tap here to download.'**
  String get mediaNotDownloadedTapToDownload;

  /// No description provided for @mediaFailedTapToRetry.
  ///
  /// In en, this message translates to:
  /// **'Download failed. Tap here to retry.'**
  String get mediaFailedTapToRetry;

  /// No description provided for @audioImportComplete.
  ///
  /// In en, this message translates to:
  /// **'Import complete'**
  String get audioImportComplete;

  /// No description provided for @audioImportCanceled.
  ///
  /// In en, this message translates to:
  /// **'Audio import canceled'**
  String get audioImportCanceled;

  /// No description provided for @cancelDownload.
  ///
  /// In en, this message translates to:
  /// **'Cancel Download'**
  String get cancelDownload;

  /// No description provided for @subscribePodcast.
  ///
  /// In en, this message translates to:
  /// **'Subscribe Podcast'**
  String get subscribePodcast;

  /// No description provided for @podcastUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'Apple Podcasts or RSS URL'**
  String get podcastUrlLabel;

  /// No description provided for @podcastUrlHint.
  ///
  /// In en, this message translates to:
  /// **'https://podcasts.apple.com/... or https://…/feed.xml'**
  String get podcastUrlHint;

  /// No description provided for @podcastSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search podcasts or paste a link'**
  String get podcastSearchHint;

  /// No description provided for @podcastSearchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No podcasts found'**
  String get podcastSearchEmpty;

  /// No description provided for @podcastSearchFailed.
  ///
  /// In en, this message translates to:
  /// **'Search failed, please try again'**
  String get podcastSearchFailed;

  /// No description provided for @podcastSubscribeThisLink.
  ///
  /// In en, this message translates to:
  /// **'Subscribe to this link'**
  String get podcastSubscribeThisLink;

  /// No description provided for @podcastSubscribing.
  ///
  /// In en, this message translates to:
  /// **'Fetching podcast feed…'**
  String get podcastSubscribing;

  /// No description provided for @podcastSubscribeFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to subscribe: {error}'**
  String podcastSubscribeFailed(String error);

  /// No description provided for @podcastRefreshFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to refresh: {error}'**
  String podcastRefreshFailed(String error);

  /// No description provided for @podcastAlreadySubscribed.
  ///
  /// In en, this message translates to:
  /// **'Already subscribed — see Collection \"{name}\"'**
  String podcastAlreadySubscribed(String name);

  /// No description provided for @podcastRefreshFeed.
  ///
  /// In en, this message translates to:
  /// **'Refresh Feed'**
  String get podcastRefreshFeed;

  /// No description provided for @podcastFeedInfo.
  ///
  /// In en, this message translates to:
  /// **'Feed Info'**
  String get podcastFeedInfo;

  /// No description provided for @podcastDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get podcastDetails;

  /// No description provided for @podcastEpisodeMeta.
  ///
  /// In en, this message translates to:
  /// **'Episode Info'**
  String get podcastEpisodeMeta;

  /// No description provided for @podcastShowMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get podcastShowMore;

  /// No description provided for @podcastShowLess.
  ///
  /// In en, this message translates to:
  /// **'Less'**
  String get podcastShowLess;

  /// No description provided for @podcastTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get podcastTitle;

  /// No description provided for @podcastAuthor.
  ///
  /// In en, this message translates to:
  /// **'Author'**
  String get podcastAuthor;

  /// No description provided for @podcastFeedUrl.
  ///
  /// In en, this message translates to:
  /// **'RSS URL'**
  String get podcastFeedUrl;

  /// No description provided for @podcastAppleLink.
  ///
  /// In en, this message translates to:
  /// **'Apple Podcasts'**
  String get podcastAppleLink;

  /// No description provided for @podcastOriginalLink.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get podcastOriginalLink;

  /// No description provided for @podcastAudioType.
  ///
  /// In en, this message translates to:
  /// **'Audio Type'**
  String get podcastAudioType;

  /// No description provided for @podcastOpenLinkFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open link'**
  String get podcastOpenLinkFailed;

  /// No description provided for @podcastLastRefreshed.
  ///
  /// In en, this message translates to:
  /// **'Last refreshed: {time}'**
  String podcastLastRefreshed(String time);

  /// No description provided for @podcastEpisodeGuid.
  ///
  /// In en, this message translates to:
  /// **'GUID'**
  String get podcastEpisodeGuid;

  /// No description provided for @podcastEnclosureUrl.
  ///
  /// In en, this message translates to:
  /// **'Audio URL'**
  String get podcastEnclosureUrl;

  /// No description provided for @soundEffects.
  ///
  /// In en, this message translates to:
  /// **'Sound Effects'**
  String get soundEffects;

  /// No description provided for @soundSettings.
  ///
  /// In en, this message translates to:
  /// **'Sound'**
  String get soundSettings;

  /// No description provided for @edgeTtsUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Edge Online Voice unavailable'**
  String get edgeTtsUnavailableTitle;

  /// No description provided for @edgeTtsUnavailableNetworkMessage.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline. Edge Online Voice needs an internet connection. Check your network and try again, or choose another speech engine in Settings.'**
  String get edgeTtsUnavailableNetworkMessage;

  /// No description provided for @edgeTtsUnavailableServiceMessage.
  ///
  /// In en, this message translates to:
  /// **'Edge Online Voice is temporarily unavailable. You can choose another speech engine in Settings.'**
  String get edgeTtsUnavailableServiceMessage;

  /// No description provided for @edgeTtsUnavailableDismiss.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get edgeTtsUnavailableDismiss;

  /// No description provided for @asrDownloadedModelsDesc.
  ///
  /// In en, this message translates to:
  /// **'Not in use · {size}'**
  String asrDownloadedModelsDesc(String size);

  /// No description provided for @dictionarySettings.
  ///
  /// In en, this message translates to:
  /// **'Dictionary Settings'**
  String get dictionarySettings;

  /// No description provided for @dictionaryDefault.
  ///
  /// In en, this message translates to:
  /// **'Default Dictionary'**
  String get dictionaryDefault;

  /// No description provided for @dictionaryDefaultDescription.
  ///
  /// In en, this message translates to:
  /// **'Dictionary shown by default when looking up a word'**
  String get dictionaryDefaultDescription;

  /// No description provided for @dictionarySources.
  ///
  /// In en, this message translates to:
  /// **'Dictionary Sources'**
  String get dictionarySources;

  /// No description provided for @dictionarySourcesDescription.
  ///
  /// In en, this message translates to:
  /// **'Disabled dictionaries won\'t appear in the lookup switcher'**
  String get dictionarySourcesDescription;

  /// No description provided for @dictionaryAutoSpeakOnLookup.
  ///
  /// In en, this message translates to:
  /// **'Auto-play Pronunciation'**
  String get dictionaryAutoSpeakOnLookup;

  /// No description provided for @dictionaryAutoShowAiOnLookup.
  ///
  /// In en, this message translates to:
  /// **'Auto-show AI Lookup'**
  String get dictionaryAutoShowAiOnLookup;

  /// No description provided for @lookupSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Lookup Settings'**
  String get lookupSettingsTitle;

  /// No description provided for @lookupSettingsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Lookup settings'**
  String get lookupSettingsTooltip;

  /// No description provided for @lookupAutoSpeak.
  ///
  /// In en, this message translates to:
  /// **'Auto-play pronunciation'**
  String get lookupAutoSpeak;

  /// No description provided for @lookupSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Enter an English word or phrase'**
  String get lookupSearchHint;

  /// No description provided for @lookupRecentTitle.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get lookupRecentTitle;

  /// No description provided for @lookupClearHistory.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get lookupClearHistory;

  /// No description provided for @lookupClearHistoryConfirm.
  ///
  /// In en, this message translates to:
  /// **'Clear all lookup history?'**
  String get lookupClearHistoryConfirm;

  /// No description provided for @lookupHistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'Words you look up will appear here'**
  String get lookupHistoryEmpty;

  /// No description provided for @lookupWordlistUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Word list unavailable. You can still look up words directly.'**
  String get lookupWordlistUnavailable;

  /// No description provided for @dictionaryAdFilterTitle.
  ///
  /// In en, this message translates to:
  /// **'Block ads in web dictionaries'**
  String get dictionaryAdFilterTitle;

  /// No description provided for @dictSourceLocal.
  ///
  /// In en, this message translates to:
  /// **'Basic Dictionary'**
  String get dictSourceLocal;

  /// No description provided for @dictSourceAi.
  ///
  /// In en, this message translates to:
  /// **'AI Dictionary'**
  String get dictSourceAi;

  /// No description provided for @dictSourceAlwaysOn.
  ///
  /// In en, this message translates to:
  /// **'Always on'**
  String get dictSourceAlwaysOn;

  /// No description provided for @dictSourceCannotDisable.
  ///
  /// In en, this message translates to:
  /// **'{name} is a base source and can\'t be disabled'**
  String dictSourceCannotDisable(String name);

  /// No description provided for @dictDefaultBadge.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get dictDefaultBadge;

  /// No description provided for @dictSwitcherSemantics.
  ///
  /// In en, this message translates to:
  /// **'Switch dictionary, currently {name}'**
  String dictSwitcherSemantics(String name);

  /// No description provided for @dictCambridgeOpenInBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open in browser'**
  String get dictCambridgeOpenInBrowser;

  /// No description provided for @aiNoAnalysis.
  ///
  /// In en, this message translates to:
  /// **'No AI analysis available'**
  String get aiNoAnalysis;

  /// No description provided for @aiSignInRequired.
  ///
  /// In en, this message translates to:
  /// **'Sign in to use the AI dictionary'**
  String get aiSignInRequired;

  /// AI 词典查询词组超过单词数上限时的提示
  ///
  /// In en, this message translates to:
  /// **'The selected text is too long to look up. Try a shorter selection.'**
  String get dictPhraseTooLong;

  /// No description provided for @dictAiSynonyms.
  ///
  /// In en, this message translates to:
  /// **'Synonyms'**
  String get dictAiSynonyms;

  /// No description provided for @dictAiAntonyms.
  ///
  /// In en, this message translates to:
  /// **'Antonyms'**
  String get dictAiAntonyms;

  /// No description provided for @dictAiExpressions.
  ///
  /// In en, this message translates to:
  /// **'collocation '**
  String get dictAiExpressions;

  /// No description provided for @dictAiWordFamily.
  ///
  /// In en, this message translates to:
  /// **'Word Family'**
  String get dictAiWordFamily;

  /// No description provided for @dictAiForms.
  ///
  /// In en, this message translates to:
  /// **'Word Forms'**
  String get dictAiForms;

  /// No description provided for @dictAiEtymology.
  ///
  /// In en, this message translates to:
  /// **'Etymology'**
  String get dictAiEtymology;

  /// No description provided for @dictAiTips.
  ///
  /// In en, this message translates to:
  /// **'Learning Tips'**
  String get dictAiTips;

  /// No description provided for @dictAiMultiKeyPoints.
  ///
  /// In en, this message translates to:
  /// **'Study Notes'**
  String get dictAiMultiKeyPoints;

  /// No description provided for @dictAiMultiMeanings.
  ///
  /// In en, this message translates to:
  /// **'Meanings & Examples'**
  String get dictAiMultiMeanings;

  /// No description provided for @dictAiMultiNaturalness.
  ///
  /// In en, this message translates to:
  /// **'Correction'**
  String get dictAiMultiNaturalness;

  /// No description provided for @dictAiMultiPronunciationTips.
  ///
  /// In en, this message translates to:
  /// **'Pronunciation'**
  String get dictAiMultiPronunciationTips;

  /// No description provided for @dictAiMultiSimilarExpressions.
  ///
  /// In en, this message translates to:
  /// **'Similar Expressions'**
  String get dictAiMultiSimilarExpressions;

  /// No description provided for @dictAiMultiBackground.
  ///
  /// In en, this message translates to:
  /// **'Background Knowledge'**
  String get dictAiMultiBackground;

  /// No description provided for @chatOpenTooltip.
  ///
  /// In en, this message translates to:
  /// **'Ask AI'**
  String get chatOpenTooltip;

  /// No description provided for @chatSentenceTitle.
  ///
  /// In en, this message translates to:
  /// **'AI Tutor'**
  String get chatSentenceTitle;

  /// No description provided for @chatInputPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Ask anything…'**
  String get chatInputPlaceholder;

  /// No description provided for @chatSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get chatSend;

  /// No description provided for @chatStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get chatStop;

  /// No description provided for @chatClear.
  ///
  /// In en, this message translates to:
  /// **'Clear chat'**
  String get chatClear;

  /// No description provided for @chatNewChat.
  ///
  /// In en, this message translates to:
  /// **'New chat'**
  String get chatNewChat;

  /// No description provided for @chatRegenerate.
  ///
  /// In en, this message translates to:
  /// **'Regenerate'**
  String get chatRegenerate;

  /// No description provided for @chatEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get chatEdit;

  /// No description provided for @chatEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit message'**
  String get chatEditTitle;

  /// No description provided for @chatCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get chatCopy;

  /// No description provided for @chatCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get chatCopied;

  /// No description provided for @chatContextLabel.
  ///
  /// In en, this message translates to:
  /// **'Discussing: {summary}'**
  String chatContextLabel(String summary);

  /// No description provided for @chatEmptyGreeting.
  ///
  /// In en, this message translates to:
  /// **'Ask me anything about this sentence.'**
  String get chatEmptyGreeting;

  /// No description provided for @chatErrorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network unavailable. Tap to retry.'**
  String get chatErrorNetwork;

  /// No description provided for @chatErrorGenerate.
  ///
  /// In en, this message translates to:
  /// **'Generation failed. Tap to retry.'**
  String get chatErrorGenerate;

  /// No description provided for @chatSignInTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in required'**
  String get chatSignInTitle;

  /// No description provided for @chatSignInMessage.
  ///
  /// In en, this message translates to:
  /// **'Sign in to use the AI Assistant.'**
  String get chatSignInMessage;

  /// No description provided for @chatScrollToBottom.
  ///
  /// In en, this message translates to:
  /// **'Scroll to bottom'**
  String get chatScrollToBottom;

  /// No description provided for @chatThinking.
  ///
  /// In en, this message translates to:
  /// **'Thinking…'**
  String get chatThinking;

  /// No description provided for @chatFollowUp.
  ///
  /// In en, this message translates to:
  /// **'Ask AI'**
  String get chatFollowUp;

  /// No description provided for @chatFollowUpExplain.
  ///
  /// In en, this message translates to:
  /// **'Explain'**
  String get chatFollowUpExplain;

  /// No description provided for @chatFollowUpTranslate.
  ///
  /// In en, this message translates to:
  /// **'Translate'**
  String get chatFollowUpTranslate;

  /// No description provided for @chatFollowUpExample.
  ///
  /// In en, this message translates to:
  /// **'Example'**
  String get chatFollowUpExample;

  /// No description provided for @chatFollowUpInstruction.
  ///
  /// In en, this message translates to:
  /// **'Answer the question based strictly on the quoted text below.'**
  String get chatFollowUpInstruction;

  /// No description provided for @chatQuoteRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove quote'**
  String get chatQuoteRemove;

  /// No description provided for @retellAiReviewTooltip.
  ///
  /// In en, this message translates to:
  /// **'AI review'**
  String get retellAiReviewTooltip;

  /// No description provided for @retellAiReviewTitle.
  ///
  /// In en, this message translates to:
  /// **'AI Retell Review'**
  String get retellAiReviewTitle;

  /// No description provided for @retellAiReviewKeyPoints.
  ///
  /// In en, this message translates to:
  /// **'Key point coverage'**
  String get retellAiReviewKeyPoints;

  /// No description provided for @retellAiReviewLabelOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get retellAiReviewLabelOriginal;

  /// No description provided for @retellAiReviewLabelYouSaid.
  ///
  /// In en, this message translates to:
  /// **'You said'**
  String get retellAiReviewLabelYouSaid;

  /// No description provided for @retellAiReviewLabelTip.
  ///
  /// In en, this message translates to:
  /// **'Tip'**
  String get retellAiReviewLabelTip;

  /// No description provided for @retellAiReviewSuggestion.
  ///
  /// In en, this message translates to:
  /// **'Suggestion'**
  String get retellAiReviewSuggestion;

  /// No description provided for @retellAiReviewStatusCovered.
  ///
  /// In en, this message translates to:
  /// **'Covered'**
  String get retellAiReviewStatusCovered;

  /// No description provided for @retellAiReviewStatusPartial.
  ///
  /// In en, this message translates to:
  /// **'Partial'**
  String get retellAiReviewStatusPartial;

  /// No description provided for @retellAiReviewStatusMissed.
  ///
  /// In en, this message translates to:
  /// **'Missed'**
  String get retellAiReviewStatusMissed;

  /// No description provided for @retellAiReviewStatusDistorted.
  ///
  /// In en, this message translates to:
  /// **'Distorted'**
  String get retellAiReviewStatusDistorted;

  /// No description provided for @retellAiReviewStatusAdded.
  ///
  /// In en, this message translates to:
  /// **'Added'**
  String get retellAiReviewStatusAdded;

  /// No description provided for @retellAiReviewCorrections.
  ///
  /// In en, this message translates to:
  /// **'Expression corrections'**
  String get retellAiReviewCorrections;

  /// No description provided for @retellAiReviewCorrectionTypeGrammar.
  ///
  /// In en, this message translates to:
  /// **'Grammar'**
  String get retellAiReviewCorrectionTypeGrammar;

  /// No description provided for @retellAiReviewCorrectionTypeWordChoice.
  ///
  /// In en, this message translates to:
  /// **'Word choice'**
  String get retellAiReviewCorrectionTypeWordChoice;

  /// No description provided for @retellAiReviewCorrectionTypeRedundancy.
  ///
  /// In en, this message translates to:
  /// **'Wordy'**
  String get retellAiReviewCorrectionTypeRedundancy;

  /// No description provided for @retellAiReviewCorrectionTypePhrasing.
  ///
  /// In en, this message translates to:
  /// **'Phrasing'**
  String get retellAiReviewCorrectionTypePhrasing;

  /// No description provided for @retellAiReviewCorrectionTypeCohesion.
  ///
  /// In en, this message translates to:
  /// **'Cohesion'**
  String get retellAiReviewCorrectionTypeCohesion;

  /// No description provided for @retellAiReviewEvaluating.
  ///
  /// In en, this message translates to:
  /// **'Evaluating…'**
  String get retellAiReviewEvaluating;

  /// No description provided for @retellAiReviewGenerating.
  ///
  /// In en, this message translates to:
  /// **'Generating…'**
  String get retellAiReviewGenerating;

  /// No description provided for @retellAiReviewRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retellAiReviewRetry;

  /// No description provided for @retellAiReviewError.
  ///
  /// In en, this message translates to:
  /// **'The AI review could not be completed. Please try again.'**
  String get retellAiReviewError;

  /// No description provided for @retellAiReviewAudioPreparationError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t prepare the recording for AI review.'**
  String get retellAiReviewAudioPreparationError;

  /// No description provided for @retellAiReviewAudioTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The prepared recording exceeds the 2 MB limit.'**
  String get retellAiReviewAudioTooLarge;

  /// No description provided for @retellAiReviewSignInRequiredTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to use AI retell review'**
  String get retellAiReviewSignInRequiredTitle;

  /// No description provided for @retellAiReviewSignInRequiredMessage.
  ///
  /// In en, this message translates to:
  /// **'AI retell review uses the cloud AI service. Sign in to get feedback on your retelling.'**
  String get retellAiReviewSignInRequiredMessage;

  /// No description provided for @retellAiReviewPlayRecording.
  ///
  /// In en, this message translates to:
  /// **'Play recording'**
  String get retellAiReviewPlayRecording;

  /// No description provided for @retellAiReviewStopRecording.
  ///
  /// In en, this message translates to:
  /// **'Stop recording'**
  String get retellAiReviewStopRecording;

  /// No description provided for @videoHideTrack.
  ///
  /// In en, this message translates to:
  /// **'Hide video'**
  String get videoHideTrack;

  /// No description provided for @mediaShowVisualTrack.
  ///
  /// In en, this message translates to:
  /// **'Show video'**
  String get mediaShowVisualTrack;

  /// No description provided for @mediaEnterFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Fullscreen'**
  String get mediaEnterFullscreen;

  /// No description provided for @mediaExitFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Exit fullscreen'**
  String get mediaExitFullscreen;

  /// No description provided for @mediaHideVideoSubtitles.
  ///
  /// In en, this message translates to:
  /// **'Hide video subtitles'**
  String get mediaHideVideoSubtitles;

  /// No description provided for @mediaShowVideoSubtitles.
  ///
  /// In en, this message translates to:
  /// **'Show video subtitles'**
  String get mediaShowVideoSubtitles;

  /// No description provided for @mediaShowSubtitleMask.
  ///
  /// In en, this message translates to:
  /// **'Cover on-screen subtitles'**
  String get mediaShowSubtitleMask;

  /// No description provided for @mediaHideSubtitleMask.
  ///
  /// In en, this message translates to:
  /// **'Remove subtitle cover'**
  String get mediaHideSubtitleMask;

  /// No description provided for @mediaSubtitleMaskLabel.
  ///
  /// In en, this message translates to:
  /// **'Subtitle cover. Drag to move, pinch or drag an edge handle to resize'**
  String get mediaSubtitleMaskLabel;

  /// No description provided for @videoLoopWhole.
  ///
  /// In en, this message translates to:
  /// **'Loop all'**
  String get videoLoopWhole;

  /// No description provided for @videoLoopSentence.
  ///
  /// In en, this message translates to:
  /// **'Sentence loop'**
  String get videoLoopSentence;

  /// No description provided for @videoLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading video…'**
  String get videoLoading;

  /// No description provided for @videoLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load video'**
  String get videoLoadFailed;

  /// No description provided for @videoNoTranscript.
  ///
  /// In en, this message translates to:
  /// **'No transcript'**
  String get videoNoTranscript;

  /// No description provided for @videoRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get videoRetry;

  /// No description provided for @pronunciationPlay.
  ///
  /// In en, this message translates to:
  /// **'Play pronunciation'**
  String get pronunciationPlay;

  /// No description provided for @audioDetailTitle.
  ///
  /// In en, this message translates to:
  /// **'File details'**
  String get audioDetailTitle;

  /// No description provided for @audioDetailDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get audioDetailDescription;

  /// No description provided for @communityTagFilterTitle.
  ///
  /// In en, this message translates to:
  /// **'Filter by tag'**
  String get communityTagFilterTitle;

  /// No description provided for @audioDetailKeyVocabulary.
  ///
  /// In en, this message translates to:
  /// **'Key vocabulary'**
  String get audioDetailKeyVocabulary;

  /// No description provided for @audioDetailNoDescription.
  ///
  /// In en, this message translates to:
  /// **'No description yet'**
  String get audioDetailNoDescription;

  /// No description provided for @learningPlanFromCollection.
  ///
  /// In en, this message translates to:
  /// **'From {collections}'**
  String learningPlanFromCollection(String collections);

  /// No description provided for @profileNickname.
  ///
  /// In en, this message translates to:
  /// **'Nickname'**
  String get profileNickname;

  /// No description provided for @profileNicknameHint.
  ///
  /// In en, this message translates to:
  /// **'1–30 characters'**
  String get profileNicknameHint;

  /// No description provided for @profileNicknameEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nickname can\'t be empty'**
  String get profileNicknameEmpty;

  /// No description provided for @profileNicknameTooLong.
  ///
  /// In en, this message translates to:
  /// **'Nickname can be up to 30 characters'**
  String get profileNicknameTooLong;

  /// No description provided for @profileNicknameInvalid.
  ///
  /// In en, this message translates to:
  /// **'Nickname can\'t contain line breaks or control characters'**
  String get profileNicknameInvalid;

  /// No description provided for @profileSection.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profileSection;

  /// No description provided for @signInSection.
  ///
  /// In en, this message translates to:
  /// **'Sign-in'**
  String get signInSection;

  /// No description provided for @profileAvatar.
  ///
  /// In en, this message translates to:
  /// **'Avatar'**
  String get profileAvatar;

  /// No description provided for @profileChangeAvatar.
  ///
  /// In en, this message translates to:
  /// **'Change avatar'**
  String get profileChangeAvatar;

  /// No description provided for @profileRemoveAvatar.
  ///
  /// In en, this message translates to:
  /// **'Remove avatar'**
  String get profileRemoveAvatar;

  /// No description provided for @profileCropTitle.
  ///
  /// In en, this message translates to:
  /// **'Crop avatar'**
  String get profileCropTitle;

  /// No description provided for @profileSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save your profile. Please try again.'**
  String get profileSaveFailed;

  /// No description provided for @profileImageUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This image can\'t be used. Try a JPEG, PNG or WebP photo.'**
  String get profileImageUnsupported;

  /// No description provided for @profileLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your profile. Tap to retry.'**
  String get profileLoadFailed;

  /// No description provided for @autoShowDailyShareToggle.
  ///
  /// In en, this message translates to:
  /// **'Auto-show Today’s Moment'**
  String get autoShowDailyShareToggle;

  /// No description provided for @autoShowDailyShareSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Automatically show your card when returning to Study after reaching your daily goal'**
  String get autoShowDailyShareSubtitle;

  /// No description provided for @shareCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Today’s Moment'**
  String get shareCardTitle;

  /// No description provided for @shareCardPreparing.
  ///
  /// In en, this message translates to:
  /// **'Your card is being prepared. Please try again shortly.'**
  String get shareCardPreparing;

  /// No description provided for @shareCardPreparationFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not prepare your card. Retrying; please try again shortly.'**
  String get shareCardPreparationFailed;

  /// No description provided for @shareCardNoCards.
  ///
  /// In en, this message translates to:
  /// **'No share cards are available right now. Please try again later.'**
  String get shareCardNoCards;

  /// No description provided for @shareCardNoAlternative.
  ///
  /// In en, this message translates to:
  /// **'No other cards are available.'**
  String get shareCardNoAlternative;

  /// No description provided for @shareCardSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get shareCardSave;

  /// No description provided for @shareCardSaveDesktop.
  ///
  /// In en, this message translates to:
  /// **'Save image'**
  String get shareCardSaveDesktop;

  /// No description provided for @shareCardShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get shareCardShare;

  /// No description provided for @shareCardChange.
  ///
  /// In en, this message translates to:
  /// **'Try another'**
  String get shareCardChange;

  /// No description provided for @shareCardSaved.
  ///
  /// In en, this message translates to:
  /// **'Image saved'**
  String get shareCardSaved;

  /// No description provided for @shareCardActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not complete the action. Please try again.'**
  String get shareCardActionFailed;

  /// No description provided for @shareCardPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Allow photo access in system settings to save your card.'**
  String get shareCardPermissionDenied;

  /// No description provided for @shareCardNotSignedIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in to share your card.'**
  String get shareCardNotSignedIn;

  /// Favorites tab overflow menu item that opens the export dialog
  ///
  /// In en, this message translates to:
  /// **'Export PDF'**
  String get favoritesExportMenu;

  /// Title of the favorites export options dialog
  ///
  /// In en, this message translates to:
  /// **'Export saved items'**
  String get favoritesExportDialogTitle;

  /// Checkbox to include saved sentences in the favorites export
  ///
  /// In en, this message translates to:
  /// **'Saved sentences ({count})'**
  String favoritesExportSentencesOption(int count);

  /// Checkbox to include saved words and phrases in the favorites export
  ///
  /// In en, this message translates to:
  /// **'Saved vocabulary ({count})'**
  String favoritesExportWordsOption(int count);

  /// Confirm button of the favorites export options dialog
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get favoritesExportConfirm;

  /// Document title of the exported favorites PDF
  ///
  /// In en, this message translates to:
  /// **'Saved Items'**
  String get favoritesExportTitle;

  /// Section heading of saved sentences in the favorites PDF
  ///
  /// In en, this message translates to:
  /// **'Sentences'**
  String get favoritesExportSentencesSection;

  /// Section heading of saved words in the favorites PDF
  ///
  /// In en, this message translates to:
  /// **'Vocabulary'**
  String get favoritesExportWordsSection;

  /// Placeholder for a favorite whose source material was deleted
  ///
  /// In en, this message translates to:
  /// **'Unknown source'**
  String get favoritesExportUnknownSource;

  /// No description provided for @mediaTrimMenu.
  ///
  /// In en, this message translates to:
  /// **'Trim'**
  String get mediaTrimMenu;

  /// No description provided for @mediaTrimTitle.
  ///
  /// In en, this message translates to:
  /// **'Trim'**
  String get mediaTrimTitle;

  /// No description provided for @mediaTrimSaveCount.
  ///
  /// In en, this message translates to:
  /// **'Save ({count})'**
  String mediaTrimSaveCount(int count);

  /// No description provided for @mediaTrimPlay.
  ///
  /// In en, this message translates to:
  /// **'Play (Space)'**
  String get mediaTrimPlay;

  /// No description provided for @mediaTrimPause.
  ///
  /// In en, this message translates to:
  /// **'Pause (Space)'**
  String get mediaTrimPause;

  /// No description provided for @mediaTrimPreviewClip.
  ///
  /// In en, this message translates to:
  /// **'Play clip'**
  String get mediaTrimPreviewClip;

  /// No description provided for @mediaTrimStopPreview.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get mediaTrimStopPreview;

  /// No description provided for @mediaTrimZoomIn.
  ///
  /// In en, this message translates to:
  /// **'Zoom in'**
  String get mediaTrimZoomIn;

  /// No description provided for @mediaTrimZoomOut.
  ///
  /// In en, this message translates to:
  /// **'Zoom out'**
  String get mediaTrimZoomOut;

  /// No description provided for @mediaTrimZoomFit.
  ///
  /// In en, this message translates to:
  /// **'Show all'**
  String get mediaTrimZoomFit;

  /// No description provided for @mediaTrimZoomToClip.
  ///
  /// In en, this message translates to:
  /// **'Zoom to clip'**
  String get mediaTrimZoomToClip;

  /// No description provided for @mediaTrimHideVideo.
  ///
  /// In en, this message translates to:
  /// **'Hide video'**
  String get mediaTrimHideVideo;

  /// No description provided for @mediaTrimShowVideo.
  ///
  /// In en, this message translates to:
  /// **'Show video'**
  String get mediaTrimShowVideo;

  /// No description provided for @mediaTrimClips.
  ///
  /// In en, this message translates to:
  /// **'Clips'**
  String get mediaTrimClips;

  /// No description provided for @mediaTrimAddClip.
  ///
  /// In en, this message translates to:
  /// **'New clip'**
  String get mediaTrimAddClip;

  /// No description provided for @mediaTrimAddClipTooltip.
  ///
  /// In en, this message translates to:
  /// **'New clip at playhead (N)'**
  String get mediaTrimAddClipTooltip;

  /// No description provided for @mediaTrimAutoSplit.
  ///
  /// In en, this message translates to:
  /// **'Auto split'**
  String get mediaTrimAutoSplit;

  /// No description provided for @mediaTrimEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No clips yet'**
  String get mediaTrimEmptyTitle;

  /// No description provided for @mediaTrimEmptyBodySentences.
  ///
  /// In en, this message translates to:
  /// **'Tap a sentence to play it and move the playhead there, then tap “New clip”. Drag the ends on the waveform to adjust. “Auto split” cuts everything at once.'**
  String get mediaTrimEmptyBodySentences;

  /// No description provided for @mediaTrimEmptyBodyFree.
  ///
  /// In en, this message translates to:
  /// **'Tap the waveform to move the playhead, then tap “New clip”. “Auto split” cuts everything into equal parts.'**
  String get mediaTrimEmptyBodyFree;

  /// No description provided for @mediaTrimStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get mediaTrimStart;

  /// No description provided for @mediaTrimEnd.
  ///
  /// In en, this message translates to:
  /// **'End'**
  String get mediaTrimEnd;

  /// No description provided for @mediaTrimEarlier.
  ///
  /// In en, this message translates to:
  /// **'Earlier'**
  String get mediaTrimEarlier;

  /// No description provided for @mediaTrimLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get mediaTrimLater;

  /// No description provided for @mediaTrimEditTime.
  ///
  /// In en, this message translates to:
  /// **'Enter time'**
  String get mediaTrimEditTime;

  /// No description provided for @mediaTrimRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get mediaTrimRename;

  /// No description provided for @mediaTrimDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get mediaTrimDelete;

  /// No description provided for @mediaTrimClipName.
  ///
  /// In en, this message translates to:
  /// **'Clip name'**
  String get mediaTrimClipName;

  /// No description provided for @mediaTrimSentenceCount.
  ///
  /// In en, this message translates to:
  /// **'{count} sentences'**
  String mediaTrimSentenceCount(int count);

  /// No description provided for @mediaTrimTranscript.
  ///
  /// In en, this message translates to:
  /// **'Transcript'**
  String get mediaTrimTranscript;

  /// No description provided for @mediaTrimTranscriptHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a sentence to play it and move the playhead there'**
  String get mediaTrimTranscriptHint;

  /// No description provided for @mediaTrimWaveformLoading.
  ///
  /// In en, this message translates to:
  /// **'Generating waveform {percent}%'**
  String mediaTrimWaveformLoading(int percent);

  /// No description provided for @mediaTrimWaveformFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t generate the waveform'**
  String get mediaTrimWaveformFailed;

  /// No description provided for @mediaTrimStartTime.
  ///
  /// In en, this message translates to:
  /// **'Start time'**
  String get mediaTrimStartTime;

  /// No description provided for @mediaTrimEndTime.
  ///
  /// In en, this message translates to:
  /// **'End time'**
  String get mediaTrimEndTime;

  /// No description provided for @mediaTrimTimeHint.
  ///
  /// In en, this message translates to:
  /// **'m:ss.mmm, e.g. 1:05.250'**
  String get mediaTrimTimeHint;

  /// No description provided for @mediaTrimTimeInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid time'**
  String get mediaTrimTimeInvalid;

  /// No description provided for @mediaTrimTimeSnapNote.
  ///
  /// In en, this message translates to:
  /// **'The time snaps to the nearest gap between sentences.'**
  String get mediaTrimTimeSnapNote;

  /// No description provided for @mediaTrimAutoSplitTitle.
  ///
  /// In en, this message translates to:
  /// **'Auto split'**
  String get mediaTrimAutoSplitTitle;

  /// No description provided for @mediaTrimAutoSplitTarget.
  ///
  /// In en, this message translates to:
  /// **'Length of each clip'**
  String get mediaTrimAutoSplitTarget;

  /// No description provided for @mediaTrimMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count} min'**
  String mediaTrimMinutes(int count);

  /// No description provided for @mediaTrimAutoSplitPreview.
  ///
  /// In en, this message translates to:
  /// **'Creates {count} clips'**
  String mediaTrimAutoSplitPreview(int count);

  /// No description provided for @mediaTrimAutoSplitBySentence.
  ///
  /// In en, this message translates to:
  /// **'Cuts only between sentences.'**
  String get mediaTrimAutoSplitBySentence;

  /// No description provided for @mediaTrimAutoSplitEqual.
  ///
  /// In en, this message translates to:
  /// **'Splits into parts of equal length.'**
  String get mediaTrimAutoSplitEqual;

  /// No description provided for @mediaTrimAutoSplitTooShort.
  ///
  /// In en, this message translates to:
  /// **'This item is {minutes} min or shorter, so there is nothing to auto split. Tap “New clip” to cut it manually.'**
  String mediaTrimAutoSplitTooShort(int minutes);

  /// No description provided for @mediaTrimAutoSplitReplace.
  ///
  /// In en, this message translates to:
  /// **'Replaces the current {count} clips.'**
  String mediaTrimAutoSplitReplace(int count);

  /// No description provided for @mediaTrimApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get mediaTrimApply;

  /// No description provided for @mediaTrimSaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Save {count} clips'**
  String mediaTrimSaveTitle(int count);

  /// No description provided for @mediaTrimSaveTo.
  ///
  /// In en, this message translates to:
  /// **'Save to'**
  String get mediaTrimSaveTo;

  /// No description provided for @mediaTrimNewCollection.
  ///
  /// In en, this message translates to:
  /// **'New collection'**
  String get mediaTrimNewCollection;

  /// No description provided for @mediaTrimCollectionName.
  ///
  /// In en, this message translates to:
  /// **'Collection name'**
  String get mediaTrimCollectionName;

  /// No description provided for @mediaTrimDefaultCollectionName.
  ///
  /// In en, this message translates to:
  /// **'{name} · Clips'**
  String mediaTrimDefaultCollectionName(String name);

  /// No description provided for @mediaTrimNoGapForClip.
  ///
  /// In en, this message translates to:
  /// **'Not enough free space for a new clip. Shorten or delete a clip first.'**
  String get mediaTrimNoGapForClip;

  /// No description provided for @mediaTrimSaveLocalOnly.
  ///
  /// In en, this message translates to:
  /// **'This item comes from a podcast or shared collection, which is maintained by its source. Clips can only be saved to your own local collections.'**
  String get mediaTrimSaveLocalOnly;

  /// No description provided for @mediaTrimSaveNote.
  ///
  /// In en, this message translates to:
  /// **'The original stays unchanged. Clips are saved together once all of them are ready.'**
  String get mediaTrimSaveNote;

  /// No description provided for @mediaTrimSaving.
  ///
  /// In en, this message translates to:
  /// **'Creating clip {current} of {total}'**
  String mediaTrimSaving(int current, int total);

  /// No description provided for @mediaTrimCancelling.
  ///
  /// In en, this message translates to:
  /// **'Cancelling…'**
  String get mediaTrimCancelling;

  /// No description provided for @mediaTrimSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved {count} clips'**
  String mediaTrimSaved(int count);

  /// No description provided for @mediaTrimSavedWithReused.
  ///
  /// In en, this message translates to:
  /// **'Saved {created} clips. {reused} matched existing items and were added to the collection.'**
  String mediaTrimSavedWithReused(int created, int reused);

  /// No description provided for @mediaTrimDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard these clips?'**
  String get mediaTrimDiscardTitle;

  /// No description provided for @mediaTrimDiscardBody.
  ///
  /// In en, this message translates to:
  /// **'Clips that haven\'t been saved will be lost.'**
  String get mediaTrimDiscardBody;

  /// No description provided for @mediaTrimKeepEditing.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get mediaTrimKeepEditing;

  /// No description provided for @mediaTrimDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get mediaTrimDiscard;

  /// No description provided for @mediaTrimLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the trim editor'**
  String get mediaTrimLoadFailed;

  /// No description provided for @mediaTrimFailureSourceMissing.
  ///
  /// In en, this message translates to:
  /// **'The media file is missing. Download it first.'**
  String get mediaTrimFailureSourceMissing;

  /// No description provided for @mediaTrimFailureTranscriptNotReady.
  ///
  /// In en, this message translates to:
  /// **'The transcript isn\'t ready yet. Try again later.'**
  String get mediaTrimFailureTranscriptNotReady;

  /// No description provided for @mediaTrimFailureTranscriptInvalid.
  ///
  /// In en, this message translates to:
  /// **'The transcript is invalid. Check it in the subtitle editor first.'**
  String get mediaTrimFailureTranscriptInvalid;

  /// No description provided for @mediaTrimFailureTranscriptOutOfRange.
  ///
  /// In en, this message translates to:
  /// **'Transcript times exceed the media length. Check the transcript first.'**
  String get mediaTrimFailureTranscriptOutOfRange;

  /// No description provided for @mediaTrimFailureDuration.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read the media length'**
  String get mediaTrimFailureDuration;

  /// No description provided for @mediaTrimFailureClipTooShort.
  ///
  /// In en, this message translates to:
  /// **'The clip is too short'**
  String get mediaTrimFailureClipTooShort;

  /// No description provided for @mediaTrimFailureClipOutOfRange.
  ///
  /// In en, this message translates to:
  /// **'The time is outside the media'**
  String get mediaTrimFailureClipOutOfRange;

  /// No description provided for @mediaTrimFailureSplitsSentence.
  ///
  /// In en, this message translates to:
  /// **'Clips can\'t cut through a sentence'**
  String get mediaTrimFailureSplitsSentence;

  /// No description provided for @mediaTrimFailureNoClips.
  ///
  /// In en, this message translates to:
  /// **'Add a clip first'**
  String get mediaTrimFailureNoClips;

  /// No description provided for @mediaTrimFailureInvalidCollection.
  ///
  /// In en, this message translates to:
  /// **'That collection is no longer available. Choose another one.'**
  String get mediaTrimFailureInvalidCollection;

  /// No description provided for @mediaTrimFailureCollectionName.
  ///
  /// In en, this message translates to:
  /// **'Enter a collection name'**
  String get mediaTrimFailureCollectionName;

  /// No description provided for @mediaTrimFailureEncode.
  ///
  /// In en, this message translates to:
  /// **'Encoding failed. This device may not support the format.'**
  String get mediaTrimFailureEncode;

  /// No description provided for @mediaTrimFailureOutput.
  ///
  /// In en, this message translates to:
  /// **'A clip failed verification. Please try again.'**
  String get mediaTrimFailureOutput;

  /// No description provided for @mediaTrimFailurePlayback.
  ///
  /// In en, this message translates to:
  /// **'Playback failed'**
  String get mediaTrimFailurePlayback;

  /// No description provided for @mediaTrimFailureCancelled.
  ///
  /// In en, this message translates to:
  /// **'Saving cancelled'**
  String get mediaTrimFailureCancelled;

  /// No description provided for @mediaTrimFailureUnexpected.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get mediaTrimFailureUnexpected;

  /// No description provided for @audioMenuExport.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get audioMenuExport;

  /// No description provided for @audioMenuMoreActions.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get audioMenuMoreActions;

  /// No description provided for @listenAndRepeatRecognitionQuotaExceeded.
  ///
  /// In en, this message translates to:
  /// **'Not enough AI credits. Recording saved.'**
  String get listenAndRepeatRecognitionQuotaExceeded;

  /// No description provided for @listenAndRepeatRecognitionAuthRequired.
  ///
  /// In en, this message translates to:
  /// **'Sign in to use cloud recognition. Recording saved.'**
  String get listenAndRepeatRecognitionAuthRequired;

  /// No description provided for @listenAndRepeatSignInRequiredTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to use cloud recognition'**
  String get listenAndRepeatSignInRequiredTitle;

  /// No description provided for @listenAndRepeatSignInRequiredMessage.
  ///
  /// In en, this message translates to:
  /// **'Shadowing and retelling scores use cloud recognition. Sign in to get your score.'**
  String get listenAndRepeatSignInRequiredMessage;

  /// No description provided for @aiQuotaFeatureListenRepeat.
  ///
  /// In en, this message translates to:
  /// **'Cloud recognition'**
  String get aiQuotaFeatureListenRepeat;

  /// No description provided for @userSyncTitle.
  ///
  /// In en, this message translates to:
  /// **'Enable sync'**
  String get userSyncTitle;

  /// No description provided for @userSyncDeferredSetupHint.
  ///
  /// In en, this message translates to:
  /// **'Continue later from Settings.'**
  String get userSyncDeferredSetupHint;

  /// No description provided for @userSyncStartFromSettings.
  ///
  /// In en, this message translates to:
  /// **'Start sync'**
  String get userSyncStartFromSettings;

  /// No description provided for @userSyncResetStateTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset sync state'**
  String get userSyncResetStateTitle;

  /// No description provided for @userSyncResetStateMessage.
  ///
  /// In en, this message translates to:
  /// **'This clears sync progress and pending uploads on this device, keeps local data, and starts sync setup again. Changes that have not reached the cloud will be lost.'**
  String get userSyncResetStateMessage;

  /// No description provided for @userSyncResetStatePending.
  ///
  /// In en, this message translates to:
  /// **'{count} unsent changes will be discarded.'**
  String userSyncResetStatePending(int count);

  /// No description provided for @userSyncResetStateConfirm.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get userSyncResetStateConfirm;

  /// No description provided for @userSyncResetStateDone.
  ///
  /// In en, this message translates to:
  /// **'Sync state reset. Sync is initializing again.'**
  String get userSyncResetStateDone;

  /// No description provided for @userSyncResetStateFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not reset sync state. Check the logs.'**
  String get userSyncResetStateFailed;

  /// No description provided for @userSyncScope.
  ///
  /// In en, this message translates to:
  /// **'Subscriptions and learning data for shared collections, podcasts, and cloud drive collections sync; local collections do not. Connect the cloud drive on each device to download its files.'**
  String get userSyncScope;

  /// No description provided for @favoriteSentenceTextPending.
  ///
  /// In en, this message translates to:
  /// **'Open and download the material and its subtitles to show this sentence'**
  String get favoriteSentenceTextPending;

  /// No description provided for @userSyncCloud.
  ///
  /// In en, this message translates to:
  /// **'Use cloud subscriptions'**
  String get userSyncCloud;

  /// No description provided for @userSyncMerge.
  ///
  /// In en, this message translates to:
  /// **'Merge both'**
  String get userSyncMerge;

  /// No description provided for @userSyncLocal.
  ///
  /// In en, this message translates to:
  /// **'Use this device'**
  String get userSyncLocal;

  /// No description provided for @userSyncStart.
  ///
  /// In en, this message translates to:
  /// **'Start syncing'**
  String get userSyncStart;

  /// No description provided for @userSyncLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get userSyncLater;

  /// No description provided for @userSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Sync failed. Retry, or update the app if the protocol is unsupported.'**
  String get userSyncFailed;

  /// No description provided for @userSyncCollectionPending.
  ///
  /// In en, this message translates to:
  /// **'Shared collection (details pending)'**
  String get userSyncCollectionPending;

  /// No description provided for @userSyncSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Multi-device sync'**
  String get userSyncSettingsTitle;

  /// No description provided for @userSyncSettingsOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get userSyncSettingsOn;

  /// No description provided for @userSyncSettingsOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get userSyncSettingsOff;

  /// No description provided for @userSyncMasterSwitchTitle.
  ///
  /// In en, this message translates to:
  /// **'Sync across devices'**
  String get userSyncMasterSwitchTitle;

  /// No description provided for @userSyncMasterSwitchSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Sync data across devices signed in to the same account'**
  String get userSyncMasterSwitchSubtitle;

  /// No description provided for @userSyncMembersOnlySubtitle.
  ///
  /// In en, this message translates to:
  /// **'A Plus feature. Upgrade to sync across your devices'**
  String get userSyncMembersOnlySubtitle;

  /// No description provided for @userSyncMembersOnlyTitle.
  ///
  /// In en, this message translates to:
  /// **'Multi-device sync is a Plus feature'**
  String get userSyncMembersOnlyTitle;

  /// No description provided for @userSyncMembersOnlyMessage.
  ///
  /// In en, this message translates to:
  /// **'Upgrade to Plus to sync subscriptions, favorites, learning progress, and study time across your devices.'**
  String get userSyncMembersOnlyMessage;

  /// No description provided for @userSyncViewMembership.
  ///
  /// In en, this message translates to:
  /// **'See Plus'**
  String get userSyncViewMembership;

  /// No description provided for @userSyncSignInRequiredTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to sync'**
  String get userSyncSignInRequiredTitle;

  /// No description provided for @userSyncSignInRequiredMessage.
  ///
  /// In en, this message translates to:
  /// **'Multi-device sync requires an account.'**
  String get userSyncSignInRequiredMessage;

  /// No description provided for @userSyncMembershipPaused.
  ///
  /// In en, this message translates to:
  /// **'Your Plus membership has ended, so sync is paused. It resumes when you renew.'**
  String get userSyncMembershipPaused;

  /// No description provided for @userSyncContentSection.
  ///
  /// In en, this message translates to:
  /// **'What to sync'**
  String get userSyncContentSection;

  /// No description provided for @userSyncCategoryCollections.
  ///
  /// In en, this message translates to:
  /// **'Subscribed collections'**
  String get userSyncCategoryCollections;

  /// No description provided for @userSyncCategoryCollectionsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Shared collections, podcasts, and cloud drive collections'**
  String get userSyncCategoryCollectionsSubtitle;

  /// No description provided for @userSyncCategoryFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get userSyncCategoryFavorites;

  /// No description provided for @userSyncCategoryFavoritesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Sentences, words, phrases, and their review progress'**
  String get userSyncCategoryFavoritesSubtitle;

  /// No description provided for @userSyncCategoryLearningProgress.
  ///
  /// In en, this message translates to:
  /// **'Learning progress'**
  String get userSyncCategoryLearningProgress;

  /// No description provided for @userSyncCategoryStudyTime.
  ///
  /// In en, this message translates to:
  /// **'Study time'**
  String get userSyncCategoryStudyTime;

  /// No description provided for @userSyncContentFooter.
  ///
  /// In en, this message translates to:
  /// **'Audio and saved sentences in local collections are not synced.'**
  String get userSyncContentFooter;

  /// No description provided for @userSyncStatusSection.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get userSyncStatusSection;

  /// No description provided for @userSyncNeverSynced.
  ///
  /// In en, this message translates to:
  /// **'Not synced yet'**
  String get userSyncNeverSynced;

  /// No description provided for @userSyncNow.
  ///
  /// In en, this message translates to:
  /// **'Sync now'**
  String get userSyncNow;

  /// No description provided for @userSyncSyncingNow.
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get userSyncSyncingNow;

  /// No description provided for @userSyncRetrying.
  ///
  /// In en, this message translates to:
  /// **'Sync failed. Retrying automatically.'**
  String get userSyncRetrying;

  /// No description provided for @userSyncIdentityHalted.
  ///
  /// In en, this message translates to:
  /// **'Sync is paused because this device\'s sync records do not match the cloud. Local data and unsent changes are kept.'**
  String get userSyncIdentityHalted;

  /// No description provided for @userSyncSignInExpired.
  ///
  /// In en, this message translates to:
  /// **'Your sign-in has expired. Please sign in again.'**
  String get userSyncSignInExpired;

  /// No description provided for @userSyncSignOutPendingMessage.
  ///
  /// In en, this message translates to:
  /// **'Some learning data hasn\'t synced to the cloud yet. We recommend syncing before you sign out.'**
  String get userSyncSignOutPendingMessage;

  /// No description provided for @userSyncSyncAndSignOut.
  ///
  /// In en, this message translates to:
  /// **'Sync and sign out'**
  String get userSyncSyncAndSignOut;

  /// No description provided for @userSyncSignOutDirectly.
  ///
  /// In en, this message translates to:
  /// **'Sign out anyway'**
  String get userSyncSignOutDirectly;

  /// No description provided for @userSyncSignOutSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Sync didn\'t finish. Check your connection and try again.'**
  String get userSyncSignOutSyncFailed;

  /// No description provided for @authWelcomeBackTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome back'**
  String get authWelcomeBackTitle;

  /// No description provided for @authWelcomeBackSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to continue learning English'**
  String get authWelcomeBackSubtitle;

  /// No description provided for @authLastSignedInAccount.
  ///
  /// In en, this message translates to:
  /// **'Last signed-in account'**
  String get authLastSignedInAccount;

  /// No description provided for @authContinueSignIn.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get authContinueSignIn;

  /// No description provided for @authUseAnotherAccount.
  ///
  /// In en, this message translates to:
  /// **'Use another account'**
  String get authUseAnotherAccount;

  /// No description provided for @authSwitchAccountTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in with another account'**
  String get authSwitchAccountTitle;

  /// No description provided for @authSwitchAccountMessage.
  ///
  /// In en, this message translates to:
  /// **'Continuing will clear all learning data on this device. Any data not synced to the cloud will be permanently lost. This action cannot be undone. You can then sign in with another account.'**
  String get authSwitchAccountMessage;

  /// No description provided for @authSwitchAccountConfirm.
  ///
  /// In en, this message translates to:
  /// **'Erase and continue'**
  String get authSwitchAccountConfirm;

  /// No description provided for @authEraseLocalDataFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t erase data on this device. Please try again.'**
  String get authEraseLocalDataFailed;

  /// No description provided for @authAccountMismatchTitle.
  ///
  /// In en, this message translates to:
  /// **'Switch account'**
  String get authAccountMismatchTitle;

  /// No description provided for @authAccountMismatchMessage.
  ///
  /// In en, this message translates to:
  /// **'This account is different from the one you last signed in with ({account}). Continuing will erase all learning data on this device and restore it to a fresh install. This cannot be undone.'**
  String authAccountMismatchMessage(String account);

  /// No description provided for @authAccountMismatchConfirm.
  ///
  /// In en, this message translates to:
  /// **'Erase and continue'**
  String get authAccountMismatchConfirm;

  /// No description provided for @authAccountMismatchCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel sign-in'**
  String get authAccountMismatchCancel;

  /// No description provided for @authResettingLocalData.
  ///
  /// In en, this message translates to:
  /// **'Erasing data on this device…'**
  String get authResettingLocalData;

  /// No description provided for @authResetLocalDataDone.
  ///
  /// In en, this message translates to:
  /// **'Switched accounts. Data on this device was erased.'**
  String get authResetLocalDataDone;

  /// No description provided for @authResetLocalDataFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t erase data on this device. Signed out of the new account; please try again.'**
  String get authResetLocalDataFailed;

  /// No description provided for @userSyncLastSynced.
  ///
  /// In en, this message translates to:
  /// **'Last synced: {time}'**
  String userSyncLastSynced(String time);

  /// No description provided for @englishLevelTitle.
  ///
  /// In en, this message translates to:
  /// **'English level'**
  String get englishLevelTitle;

  /// No description provided for @englishLevelRange.
  ///
  /// In en, this message translates to:
  /// **'{low}–{high}'**
  String englishLevelRange(String low, String high);

  /// No description provided for @englishLevelCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current level'**
  String get englishLevelCurrent;

  /// No description provided for @englishLevelNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get englishLevelNotSet;

  /// No description provided for @englishLevelNotSetTitle.
  ///
  /// In en, this message translates to:
  /// **'No English level yet'**
  String get englishLevelNotSetTitle;

  /// No description provided for @englishLevelNotSetHint.
  ///
  /// In en, this message translates to:
  /// **'Test your listening level to find material that suits you.'**
  String get englishLevelNotSetHint;

  /// No description provided for @englishLevelSourceAssessment.
  ///
  /// In en, this message translates to:
  /// **'From your listening test'**
  String get englishLevelSourceAssessment;

  /// No description provided for @englishLevelSourceManual.
  ///
  /// In en, this message translates to:
  /// **'Set by you'**
  String get englishLevelSourceManual;

  /// No description provided for @englishLevelSourceSelfAssessment.
  ///
  /// In en, this message translates to:
  /// **'Based on your own estimate'**
  String get englishLevelSourceSelfAssessment;

  /// No description provided for @englishLevelLastAssessed.
  ///
  /// In en, this message translates to:
  /// **'Last tested: {date}'**
  String englishLevelLastAssessed(String date);

  /// No description provided for @englishLevelSetManually.
  ///
  /// In en, this message translates to:
  /// **'Set manually'**
  String get englishLevelSetManually;

  /// No description provided for @englishLevelManualTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose your level'**
  String get englishLevelManualTitle;

  /// No description provided for @englishLevelManualHint.
  ///
  /// In en, this message translates to:
  /// **'Pick the description closest to what you can understand by ear.'**
  String get englishLevelManualHint;

  /// No description provided for @englishLevelUpdated.
  ///
  /// In en, this message translates to:
  /// **'English level set to {level}'**
  String englishLevelUpdated(String level);

  /// No description provided for @englishLevelTakeTest.
  ///
  /// In en, this message translates to:
  /// **'Take the test'**
  String get englishLevelTakeTest;

  /// No description provided for @englishLevelPreA1Description.
  ///
  /// In en, this message translates to:
  /// **'Can barely understand spoken English'**
  String get englishLevelPreA1Description;

  /// No description provided for @englishLevelA1Description.
  ///
  /// In en, this message translates to:
  /// **'Can only understand simple words and short sentences'**
  String get englishLevelA1Description;

  /// No description provided for @englishLevelA2Description.
  ///
  /// In en, this message translates to:
  /// **'Can understand slow, simple everyday conversations'**
  String get englishLevelA2Description;

  /// No description provided for @englishLevelB1Description.
  ///
  /// In en, this message translates to:
  /// **'Can understand the main points of familiar topics'**
  String get englishLevelB1Description;

  /// No description provided for @englishLevelB2Description.
  ///
  /// In en, this message translates to:
  /// **'Can understand fairly complex conversations and extended speech'**
  String get englishLevelB2Description;

  /// No description provided for @englishLevelC1PlusDescription.
  ///
  /// In en, this message translates to:
  /// **'Can understand complex and unfamiliar topics, including details and implied meanings'**
  String get englishLevelC1PlusDescription;

  /// No description provided for @levelAssessmentTitle.
  ///
  /// In en, this message translates to:
  /// **'Listening test'**
  String get levelAssessmentTitle;

  /// No description provided for @levelAssessmentStart.
  ///
  /// In en, this message translates to:
  /// **'Start test'**
  String get levelAssessmentStart;

  /// No description provided for @levelAssessmentDurationShort.
  ///
  /// In en, this message translates to:
  /// **'3–5 min'**
  String get levelAssessmentDurationShort;

  /// No description provided for @levelAssessmentRestart.
  ///
  /// In en, this message translates to:
  /// **'Retake test'**
  String get levelAssessmentRestart;

  /// No description provided for @levelAssessmentSelfRatingTitle.
  ///
  /// In en, this message translates to:
  /// **'First, rate your own listening'**
  String get levelAssessmentSelfRatingTitle;

  /// No description provided for @levelAssessmentSelfRatingHint.
  ///
  /// In en, this message translates to:
  /// **'How much spoken English do you usually understand? Pick the closest option.'**
  String get levelAssessmentSelfRatingHint;

  /// No description provided for @levelAssessmentSelfRatingNext.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get levelAssessmentSelfRatingNext;

  /// No description provided for @levelAssessmentIntroTitle.
  ///
  /// In en, this message translates to:
  /// **'How the test works'**
  String get levelAssessmentIntroTitle;

  /// No description provided for @levelAssessmentIntroListen.
  ///
  /// In en, this message translates to:
  /// **'Listen without subtitles'**
  String get levelAssessmentIntroListen;

  /// No description provided for @levelAssessmentIntroListenDetail.
  ///
  /// In en, this message translates to:
  /// **'Clips are about 5–20 seconds. You can play each one twice.'**
  String get levelAssessmentIntroListenDetail;

  /// No description provided for @levelAssessmentIntroAnswer.
  ///
  /// In en, this message translates to:
  /// **'Answer one question'**
  String get levelAssessmentIntroAnswer;

  /// No description provided for @levelAssessmentIntroAnswerDetail.
  ///
  /// In en, this message translates to:
  /// **'Didn’t understand? Choose “I didn’t catch it” instead of guessing.'**
  String get levelAssessmentIntroAnswerDetail;

  /// No description provided for @levelAssessmentIntroTime.
  ///
  /// In en, this message translates to:
  /// **'Takes about 3–5 minutes'**
  String get levelAssessmentIntroTime;

  /// No description provided for @levelAssessmentExampleLabel.
  ///
  /// In en, this message translates to:
  /// **'Sample question'**
  String get levelAssessmentExampleLabel;

  /// No description provided for @levelAssessmentExampleQuestion.
  ///
  /// In en, this message translates to:
  /// **'How is the speaker getting to work today?'**
  String get levelAssessmentExampleQuestion;

  /// No description provided for @levelAssessmentExampleOptionWalk.
  ///
  /// In en, this message translates to:
  /// **'On foot'**
  String get levelAssessmentExampleOptionWalk;

  /// No description provided for @levelAssessmentExampleOptionBus.
  ///
  /// In en, this message translates to:
  /// **'By bus'**
  String get levelAssessmentExampleOptionBus;

  /// No description provided for @levelAssessmentExampleOptionCar.
  ///
  /// In en, this message translates to:
  /// **'By car'**
  String get levelAssessmentExampleOptionCar;

  /// No description provided for @levelAssessmentRatingUnsure.
  ///
  /// In en, this message translates to:
  /// **'I’m not sure about my level'**
  String get levelAssessmentRatingUnsure;

  /// No description provided for @levelAssessmentUsePreA1.
  ///
  /// In en, this message translates to:
  /// **'Use this level'**
  String get levelAssessmentUsePreA1;

  /// No description provided for @levelAssessmentTestAnyway.
  ///
  /// In en, this message translates to:
  /// **'Take the test anyway'**
  String get levelAssessmentTestAnyway;

  /// No description provided for @levelAssessmentPlay.
  ///
  /// In en, this message translates to:
  /// **'Play audio'**
  String get levelAssessmentPlay;

  /// No description provided for @levelAssessmentPlaying.
  ///
  /// In en, this message translates to:
  /// **'Playing…'**
  String get levelAssessmentPlaying;

  /// No description provided for @levelAssessmentPlaysLeft.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 play left} other{{count} plays left}}'**
  String levelAssessmentPlaysLeft(int count);

  /// No description provided for @levelAssessmentPlaysUsed.
  ///
  /// In en, this message translates to:
  /// **'No plays left'**
  String get levelAssessmentPlaysUsed;

  /// No description provided for @levelAssessmentPlaybackFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t play the audio. Tap to try again; this play wasn’t counted.'**
  String get levelAssessmentPlaybackFailed;

  /// No description provided for @levelAssessmentListenFirst.
  ///
  /// In en, this message translates to:
  /// **'The question appears after you’ve listened once.'**
  String get levelAssessmentListenFirst;

  /// No description provided for @levelAssessmentUnsure.
  ///
  /// In en, this message translates to:
  /// **'I didn’t catch it'**
  String get levelAssessmentUnsure;

  /// No description provided for @levelAssessmentNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get levelAssessmentNext;

  /// No description provided for @levelAssessmentLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading question'**
  String get levelAssessmentLoading;

  /// No description provided for @levelAssessmentLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load the question. Check your connection and try again.'**
  String get levelAssessmentLoadFailed;

  /// No description provided for @levelAssessmentViewResult.
  ///
  /// In en, this message translates to:
  /// **'See result'**
  String get levelAssessmentViewResult;

  /// No description provided for @levelAssessmentKeepGoing.
  ///
  /// In en, this message translates to:
  /// **'Keep going'**
  String get levelAssessmentKeepGoing;

  /// No description provided for @levelAssessmentOfferTitle.
  ///
  /// In en, this message translates to:
  /// **'Your result is ready'**
  String get levelAssessmentOfferTitle;

  /// No description provided for @levelAssessmentOfferMessage.
  ///
  /// In en, this message translates to:
  /// **'Answer a few more questions for a more accurate result.'**
  String get levelAssessmentOfferMessage;

  /// No description provided for @levelAssessmentExitTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave the test?'**
  String get levelAssessmentExitTitle;

  /// No description provided for @levelAssessmentExitMessage.
  ///
  /// In en, this message translates to:
  /// **'The test isn’t finished, so you won’t get a result yet.'**
  String get levelAssessmentExitMessage;

  /// No description provided for @levelAssessmentExitWithResultMessage.
  ///
  /// In en, this message translates to:
  /// **'Your result so far will be saved.'**
  String get levelAssessmentExitWithResultMessage;

  /// No description provided for @levelAssessmentExitResultSaved.
  ///
  /// In en, this message translates to:
  /// **'Test result saved'**
  String get levelAssessmentExitResultSaved;

  /// No description provided for @levelAssessmentExitLevelKept.
  ///
  /// In en, this message translates to:
  /// **'Test not finished. Your level is unchanged.'**
  String get levelAssessmentExitLevelKept;

  /// No description provided for @levelAssessmentExitNotFinished.
  ///
  /// In en, this message translates to:
  /// **'Test not finished. Your level isn’t set yet.'**
  String get levelAssessmentExitNotFinished;

  /// No description provided for @levelAssessmentResultTitle.
  ///
  /// In en, this message translates to:
  /// **'Your listening level'**
  String get levelAssessmentResultTitle;

  /// No description provided for @levelAssessmentMoreAccurate.
  ///
  /// In en, this message translates to:
  /// **'Answer a few more questions for a more accurate result.'**
  String get levelAssessmentMoreAccurate;

  /// No description provided for @levelAssessmentSavedNote.
  ///
  /// In en, this message translates to:
  /// **'Saved as your English level. You can change it anytime in Me.'**
  String get levelAssessmentSavedNote;

  /// No description provided for @levelAssessmentContinue.
  ///
  /// In en, this message translates to:
  /// **'Answer a few more'**
  String get levelAssessmentContinue;

  /// No description provided for @levelAssessmentReminderTitle.
  ///
  /// In en, this message translates to:
  /// **'Find your English listening level'**
  String get levelAssessmentReminderTitle;

  /// No description provided for @levelAssessmentReminderMessage.
  ///
  /// In en, this message translates to:
  /// **'Listen to a few short clips and answer multiple-choice questions. It takes about 3–5 minutes.'**
  String get levelAssessmentReminderMessage;

  /// No description provided for @guidedLessonTitle.
  ///
  /// In en, this message translates to:
  /// **'Listen closely'**
  String get guidedLessonTitle;

  /// No description provided for @guidedLessonPreparing.
  ///
  /// In en, this message translates to:
  /// **'Finding a sentence worth another listen…'**
  String get guidedLessonPreparing;

  /// No description provided for @guidedLessonOfferTitle.
  ///
  /// In en, this message translates to:
  /// **'Replay a sentence you missed'**
  String get guidedLessonOfferTitle;

  /// No description provided for @guidedLessonOfferMessage.
  ///
  /// In en, this message translates to:
  /// **'Take 1 minute to understand it fully'**
  String get guidedLessonOfferMessage;

  /// No description provided for @guidedLessonListenTitle.
  ///
  /// In en, this message translates to:
  /// **'Listen Without Text'**
  String get guidedLessonListenTitle;

  /// No description provided for @guidedLessonListenHint.
  ///
  /// In en, this message translates to:
  /// **'Try to understand the sentence without reading.'**
  String get guidedLessonListenHint;

  /// No description provided for @guidedLessonShowGroupsTitle.
  ///
  /// In en, this message translates to:
  /// **'Break it into chunks'**
  String get guidedLessonShowGroupsTitle;

  /// No description provided for @guidedLessonShowGroupsHint.
  ///
  /// In en, this message translates to:
  /// **'Tap “Chunks” to split the sentence into short parts.'**
  String get guidedLessonShowGroupsHint;

  /// No description provided for @guidedLessonGroupTitle.
  ///
  /// In en, this message translates to:
  /// **'Listen one chunk at a time'**
  String get guidedLessonGroupTitle;

  /// No description provided for @guidedLessonGroupHint.
  ///
  /// In en, this message translates to:
  /// **'Tap this chunk to hear just that part.'**
  String get guidedLessonGroupHint;

  /// No description provided for @guidedLessonPlayGroup.
  ///
  /// In en, this message translates to:
  /// **'Play this chunk'**
  String get guidedLessonPlayGroup;

  /// No description provided for @guidedLessonGroupNoteUnderstood.
  ///
  /// In en, this message translates to:
  /// **'Got it, continue'**
  String get guidedLessonGroupNoteUnderstood;

  /// No description provided for @guidedLessonAnalysisTitle.
  ///
  /// In en, this message translates to:
  /// **'View Analysis'**
  String get guidedLessonAnalysisTitle;

  /// No description provided for @guidedLessonAnalysisHint.
  ///
  /// In en, this message translates to:
  /// **'Explore key vocabulary, listening challenges, and grammar.'**
  String get guidedLessonAnalysisHint;

  /// No description provided for @guidedLessonUnderstood.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get guidedLessonUnderstood;

  /// No description provided for @guidedLessonPlaybackFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t play the audio.'**
  String get guidedLessonPlaybackFailed;

  /// No description provided for @guidedLessonContinueWithoutAudio.
  ///
  /// In en, this message translates to:
  /// **'Continue without audio'**
  String get guidedLessonContinueWithoutAudio;

  /// No description provided for @guidedLessonCannotSkip.
  ///
  /// In en, this message translates to:
  /// **'Just a few taps left. Finish this sentence first.'**
  String get guidedLessonCannotSkip;

  /// No description provided for @guidedLessonDoneTitle.
  ///
  /// In en, this message translates to:
  /// **'You’ve cracked this sentence!'**
  String get guidedLessonDoneTitle;

  /// No description provided for @guidedLessonDoneMessage.
  ///
  /// In en, this message translates to:
  /// **'You can work through any long sentence this way.'**
  String get guidedLessonDoneMessage;

  /// No description provided for @guidedLessonMethodsTitle.
  ///
  /// In en, this message translates to:
  /// **'From one sentence to fluent conversation'**
  String get guidedLessonMethodsTitle;

  /// No description provided for @guidedLessonMethodListenTitle.
  ///
  /// In en, this message translates to:
  /// **'Listen closely'**
  String get guidedLessonMethodListenTitle;

  /// No description provided for @guidedLessonMethodListenBody.
  ///
  /// In en, this message translates to:
  /// **'Break down long sentences and hear every part.'**
  String get guidedLessonMethodListenBody;

  /// No description provided for @guidedLessonMethodSpeakTitle.
  ///
  /// In en, this message translates to:
  /// **'Repeat and retell'**
  String get guidedLessonMethodSpeakTitle;

  /// No description provided for @guidedLessonMethodSpeakBody.
  ///
  /// In en, this message translates to:
  /// **'Turn what you understand into what you can say.'**
  String get guidedLessonMethodSpeakBody;

  /// No description provided for @guidedLessonMethodReviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Spaced review'**
  String get guidedLessonMethodReviewTitle;

  /// No description provided for @guidedLessonMethodReviewBody.
  ///
  /// In en, this message translates to:
  /// **'Review just before you forget, so it sticks.'**
  String get guidedLessonMethodReviewBody;

  /// No description provided for @guidedLessonStartJourney.
  ///
  /// In en, this message translates to:
  /// **'Start Your Learning Journey'**
  String get guidedLessonStartJourney;

  /// No description provided for @guidedLessonDoneEncouragement.
  ///
  /// In en, this message translates to:
  /// **'A little practice each day steadily builds your listening and speaking.'**
  String get guidedLessonDoneEncouragement;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
