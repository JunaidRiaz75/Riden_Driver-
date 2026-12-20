import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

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

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// Screen-reader label of the grab bar at the top of a bottom sheet.
  ///
  /// In en, this message translates to:
  /// **'Drag handle'**
  String get arsbSheetHandleLabel;

  /// Screen-reader label of a countdown ring.
  ///
  /// In en, this message translates to:
  /// **'{seconds, plural, =1{1 second remaining} other{{seconds} seconds remaining}}'**
  String arsbCountdownSemantics(int seconds);

  /// Screen-reader label of a loading skeleton.
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get arsbLoadingSemantics;

  /// Header pill: AI safety supervision is on.
  ///
  /// In en, this message translates to:
  /// **'AI Active'**
  String get aiPillActive;

  /// Header pill: AI supervision is paused.
  ///
  /// In en, this message translates to:
  /// **'Manual Mode'**
  String get aiPillManual;

  /// Screen-reader label of the AI Active pill.
  ///
  /// In en, this message translates to:
  /// **'AI supervision is active. Tap for details.'**
  String get aiPillActiveSemantics;

  /// Screen-reader label of the Manual Mode pill.
  ///
  /// In en, this message translates to:
  /// **'AI supervision is paused: manual mode. Tap for details.'**
  String get aiPillManualSemantics;

  /// Body of the AI Active sheet.
  ///
  /// In en, this message translates to:
  /// **'Your ride sessions are being monitored by Riden\'s AI safety system. No action needed.'**
  String get aiSheetActiveBody;

  /// Body of the Manual Mode sheet.
  ///
  /// In en, this message translates to:
  /// **'AI monitoring is temporarily paused. Standard safety protocols are still in effect.'**
  String get aiSheetManualBody;

  /// A button that closes an informational sheet.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get commonGotIt;

  /// A button that moves on.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get commonContinue;

  /// Shown with a tick after a voice check-in passes.
  ///
  /// In en, this message translates to:
  /// **'Voice verified'**
  String get livenessVerified;

  /// Title of the voice check-in retry sheet.
  ///
  /// In en, this message translates to:
  /// **'Let\'s try that again'**
  String get livenessRetryTitle;

  /// Retry sheet body when the server gave no reason.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t verify that recording. Please try once more.'**
  String get livenessRetryFallbackReason;

  /// Attempt counter on the retry sheet.
  ///
  /// In en, this message translates to:
  /// **'Attempt {current} of {total}'**
  String livenessAttempt(int current, int total);

  /// Retry sheet button: record again.
  ///
  /// In en, this message translates to:
  /// **'Try Again'**
  String get livenessTryAgain;

  /// Title of the voice check-in escalation sheet.
  ///
  /// In en, this message translates to:
  /// **'Unable to verify voice'**
  String get livenessFailTitle;

  /// Body of the voice check-in escalation sheet.
  ///
  /// In en, this message translates to:
  /// **'Your check-in has been escalated to dispatch.'**
  String get livenessFailBody;

  /// Expiring-document banner.
  ///
  /// In en, this message translates to:
  /// **'{docType} expires in {days, plural, =1{1 day} other{{days} days}} - tap to update'**
  String docBannerExpiresIn(String docType, int days);

  /// Expiring-document banner on the last valid day.
  ///
  /// In en, this message translates to:
  /// **'{docType} expires today - tap to update'**
  String docBannerExpiresToday(String docType);

  /// Expired-document banner.
  ///
  /// In en, this message translates to:
  /// **'{docType} has expired - tap to update'**
  String docBannerExpired(String docType);

  /// Screen-reader prefix for the red document banner.
  ///
  /// In en, this message translates to:
  /// **'Urgent: {message}'**
  String docBannerUrgentSemantics(String message);

  /// Tooltip / label of the amber banner close button.
  ///
  /// In en, this message translates to:
  /// **'Dismiss reminder'**
  String get docBannerDismiss;

  /// Title of the booking-offer verification screen.
  ///
  /// In en, this message translates to:
  /// **'Booking Verification'**
  String get riskTitle;

  /// Subtitle when the server gave no reason for the challenge.
  ///
  /// In en, this message translates to:
  /// **'Please verify this booking before accepting.'**
  String get riskFallbackReason;

  /// Screen-reader label of the code boxes.
  ///
  /// In en, this message translates to:
  /// **'Verification code, {length} digits'**
  String riskCodeSemantics(int length);

  /// Screen-reader value of the code boxes.
  ///
  /// In en, this message translates to:
  /// **'{count} of {length} digits entered'**
  String riskDigitsEntered(int count, int length);

  /// Button that submits the verification code.
  ///
  /// In en, this message translates to:
  /// **'Verify'**
  String get riskVerify;

  /// Shown under the code boxes after a wrong code.
  ///
  /// In en, this message translates to:
  /// **'Incorrect code'**
  String get riskIncorrect;

  /// Attempt counter on the verification screen.
  ///
  /// In en, this message translates to:
  /// **'Attempt {current} of {total}'**
  String riskAttempt(int current, int total);

  /// Shown when the verification countdown reaches zero.
  ///
  /// In en, this message translates to:
  /// **'Time\'s up'**
  String get riskTimesUp;

  /// Shown after the last wrong code.
  ///
  /// In en, this message translates to:
  /// **'Too many incorrect attempts'**
  String get riskTooManyAttempts;

  /// Shown when the verification request failed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t verify right now. Please try again.'**
  String get riskUnavailable;

  /// Tooltip of the amber dot on a flagged booking offer.
  ///
  /// In en, this message translates to:
  /// **'Flagged for review'**
  String get riskFlagTooltip;

  /// Label of the weekly earnings forecast row.
  ///
  /// In en, this message translates to:
  /// **'Forecast this week'**
  String get forecastRowLabel;

  /// Screen-reader label of the forecast row.
  ///
  /// In en, this message translates to:
  /// **'Forecast this week: {range}'**
  String forecastRowSemantics(String range);

  /// Screen-reader label of the forecast row while amounts are hidden.
  ///
  /// In en, this message translates to:
  /// **'Forecast this week: amount hidden'**
  String get forecastRowHiddenSemantics;

  /// Tooltip / label of the forecast info button.
  ///
  /// In en, this message translates to:
  /// **'About this forecast'**
  String get forecastInfoTooltip;

  /// Body of the forecast info sheet.
  ///
  /// In en, this message translates to:
  /// **'Based on your recent activity and local demand'**
  String get forecastInfoBody;

  /// Tooltip / label of a matching hint card close button.
  ///
  /// In en, this message translates to:
  /// **'Dismiss hint'**
  String get matchingHintDismiss;

  /// Screen-reader label of a matching hint card.
  ///
  /// In en, this message translates to:
  /// **'{severity, select, warning{Warning} other{Tip}}: {message}{zone, select, none{} other{. {zone}}}'**
  String matchingHintSemantics(String severity, String message, String zone);

  /// Small line under the long-drive-back strip on a ride offer, when the server sent no disclaimer.
  ///
  /// In en, this message translates to:
  /// **'Estimate only · you decide'**
  String get deadheadEstimateOnly;

  /// Title of the collapsible card on the trip that suggests busier places near the drop-off.
  ///
  /// In en, this message translates to:
  /// **'Plan your way back'**
  String get deadheadPlanTitle;

  /// Line above the suggestions on the Plan your way back card, when the server sent no detail text.
  ///
  /// In en, this message translates to:
  /// **'Busier places close to your drop-off:'**
  String get deadheadPlanSub;

  /// Footer of the Plan your way back card.
  ///
  /// In en, this message translates to:
  /// **'Estimate only · you decide where to go next'**
  String get deadheadPlanFooter;

  /// Chip on a suggestion where Thrust (surge) is active, e.g. Thrust 1.3×.
  ///
  /// In en, this message translates to:
  /// **'Thrust {multiplier}×'**
  String deadheadThrustChip(String multiplier);

  /// Distance to a suggestion, e.g. 27 km.
  ///
  /// In en, this message translates to:
  /// **'{km} km'**
  String deadheadDistanceKm(String km);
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
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
