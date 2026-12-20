import 'package:get/get.dart';

import '../Config/arsb_ui_flags.dart';
import '../models/booking_model.dart';

/// The risk-challenge gate (ARSB D-4) shared by every place a driver can
/// accept an offer: the phone's request screen and the CarPlay / Android
/// Auto surface. Before this lived inside HomeScreen, so the car's Accept
/// skipped it entirely.
///
/// An offer whose `risk_action` is `challenge` needs the verification screen
/// on the phone first (it takes typed input, so it can never be done in the
/// car). Once passed, the ride id is remembered here so neither surface asks
/// again for the same offer.
class OfferRiskGate {
  OfferRiskGate._();

  /// Ride ids whose challenge was passed this session. Observable so the car
  /// can drop its "Check your phone" line the moment the phone verifies.
  static final RxSet<String> verified = <String>{}.obs;

  static String idOf(BookingModel b) => b.stringId ?? b.id.toString();

  /// True while [b] may not be accepted yet: the flag is on, the offer is
  /// challenged, and the driver has not passed the challenge on the phone.
  static bool needsChallenge(BookingModel b) =>
      ArsbUiFlags.riskChallenge &&
      b.risk.isChallenge &&
      !verified.contains(idOf(b));
}
