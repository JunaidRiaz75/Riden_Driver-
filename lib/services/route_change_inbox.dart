import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/models/route_change_event.dart';

/// One door for every signal that the rider changed the route: the socket
/// frames, the FCM push and the ride poll's catch-up. [RouteChangeGate]
/// decides whether a signal is new; the [BookingController] re-reads the ride,
/// redraws and (when told to) shows the banner.
class RouteChangeInbox {
  RouteChangeInbox._();
  static final RouteChangeInbox I = RouteChangeInbox._();

  RouteChangeGate gate = RouteChangeGate();

  /// Tests: where a delivered change goes instead of the controller.
  void Function(Map<String, dynamic> payload, bool announce)? sink;

  /// Push kinds (`type`) that mean the route changed.
  static bool isRouteChangeKind(String kind) =>
      kind == 'ride_route_updated' || kind == 'destination_changed';

  /// Hands [payload] on unless it is a copy of a change already handled.
  /// The `destination_changed` alias carries no `change_type`; it is filled in
  /// so the banner says "New destination".
  RouteChangeDecision receive(
    Map<String, dynamic> payload,
    RouteChangeSource source,
  ) {
    final p =
        (payload['change_type'] == null &&
            RouteChangeKind.of(payload) == RouteChangeKind.destinationChanged)
        ? <String, dynamic>{...payload, 'change_type': 'destination_changed'}
        : payload;
    final decision = gate.decide(p, source);
    if (decision == RouteChangeDecision.drop) return decision;
    final announce = decision == RouteChangeDecision.announce;
    final s = sink;
    if (s != null) {
      s(p, announce);
    } else {
      try {
        Get.find<BookingController>().onRouteUpdated(p, announce: announce);
      } catch (_) {}
    }
    return decision;
  }

  @visibleForTesting
  void resetForTests() {
    gate = RouteChangeGate();
    sink = null;
  }
}
