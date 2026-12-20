import 'package:riden_driver_app/services/arsb_voice_consent_service.dart';
import 'package:riden_driver_app/services/arsb_ws_service.dart';
import 'package:riden_driver_app/services/drive_report_service.dart';

/// The voice-safety side of signing out.
///
/// Voice check-ins, the consent answer and drive reports all belong to the
/// signed-in driver, so logging out closes the check-in socket, forgets the
/// consent answer (the next account on this phone is asked afresh) and stops
/// waiting for reports. One call from AuthController.logout().
class ArsbSession {
  const ArsbSession._();

  /// Safe to call repeatedly: logout calls it up front, again once the token is
  /// cleared (a booking poll can re-open the channel while the logout request
  /// is in flight), and once more at the end.
  static void end({
    ArsbWsService? ws,
    ArsbVoiceConsentService? consent,
    DriveReportService? reports,
  }) {
    try {
      (ws ?? ArsbWsService.I).disconnect();
      (consent ?? ArsbVoiceConsentService.I).clear();
      (reports ?? DriveReportService.I).clear();
    } catch (_) {
      // Signing out must never fail because of a safety-feature cleanup.
    }
  }
}
