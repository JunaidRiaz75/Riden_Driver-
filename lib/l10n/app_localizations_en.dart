// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get arsbSheetHandleLabel => 'Drag handle';

  @override
  String arsbCountdownSemantics(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds seconds remaining',
      one: '1 second remaining',
    );
    return '$_temp0';
  }

  @override
  String get arsbLoadingSemantics => 'Loading';

  @override
  String get aiPillActive => 'AI Active';

  @override
  String get aiPillManual => 'Manual Mode';

  @override
  String get aiPillActiveSemantics =>
      'AI supervision is active. Tap for details.';

  @override
  String get aiPillManualSemantics =>
      'AI supervision is paused: manual mode. Tap for details.';

  @override
  String get aiSheetActiveBody =>
      'Your ride sessions are being monitored by Riden\'s AI safety system. No action needed.';

  @override
  String get aiSheetManualBody =>
      'AI monitoring is temporarily paused. Standard safety protocols are still in effect.';

  @override
  String get commonGotIt => 'Got it';

  @override
  String get commonContinue => 'Continue';

  @override
  String get livenessVerified => 'Voice verified';

  @override
  String get livenessRetryTitle => 'Let\'s try that again';

  @override
  String get livenessRetryFallbackReason =>
      'We couldn\'t verify that recording. Please try once more.';

  @override
  String livenessAttempt(int current, int total) {
    return 'Attempt $current of $total';
  }

  @override
  String get livenessTryAgain => 'Try Again';

  @override
  String get livenessFailTitle => 'Unable to verify voice';

  @override
  String get livenessFailBody =>
      'Your check-in has been escalated to dispatch.';

  @override
  String docBannerExpiresIn(String docType, int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days days',
      one: '1 day',
    );
    return '$docType expires in $_temp0 - tap to update';
  }

  @override
  String docBannerExpiresToday(String docType) {
    return '$docType expires today - tap to update';
  }

  @override
  String docBannerExpired(String docType) {
    return '$docType has expired - tap to update';
  }

  @override
  String docBannerUrgentSemantics(String message) {
    return 'Urgent: $message';
  }

  @override
  String get docBannerDismiss => 'Dismiss reminder';

  @override
  String get riskTitle => 'Booking Verification';

  @override
  String get riskFallbackReason =>
      'Please verify this booking before accepting.';

  @override
  String riskCodeSemantics(int length) {
    return 'Verification code, $length digits';
  }

  @override
  String riskDigitsEntered(int count, int length) {
    return '$count of $length digits entered';
  }

  @override
  String get riskVerify => 'Verify';

  @override
  String get riskIncorrect => 'Incorrect code';

  @override
  String riskAttempt(int current, int total) {
    return 'Attempt $current of $total';
  }

  @override
  String get riskTimesUp => 'Time\'s up';

  @override
  String get riskTooManyAttempts => 'Too many incorrect attempts';

  @override
  String get riskUnavailable => 'Couldn\'t verify right now. Please try again.';

  @override
  String get riskFlagTooltip => 'Flagged for review';

  @override
  String get forecastRowLabel => 'Forecast this week';

  @override
  String forecastRowSemantics(String range) {
    return 'Forecast this week: $range';
  }

  @override
  String get forecastRowHiddenSemantics => 'Forecast this week: amount hidden';

  @override
  String get forecastInfoTooltip => 'About this forecast';

  @override
  String get forecastInfoBody =>
      'Based on your recent activity and local demand';

  @override
  String get matchingHintDismiss => 'Dismiss hint';

  @override
  String matchingHintSemantics(String severity, String message, String zone) {
    String _temp0 = intl.Intl.selectLogic(severity, {
      'warning': 'Warning',
      'other': 'Tip',
    });
    String _temp1 = intl.Intl.selectLogic(zone, {
      'none': '',
      'other': '. $zone',
    });
    return '$_temp0: $message$_temp1';
  }

  @override
  String get deadheadEstimateOnly => 'Estimate only · you decide';

  @override
  String get deadheadPlanTitle => 'Plan your way back';

  @override
  String get deadheadPlanSub => 'Busier places close to your drop-off:';

  @override
  String get deadheadPlanFooter =>
      'Estimate only · you decide where to go next';

  @override
  String deadheadThrustChip(String multiplier) {
    return 'Thrust $multiplier×';
  }

  @override
  String deadheadDistanceKm(String km) {
    return '$km km';
  }
}
