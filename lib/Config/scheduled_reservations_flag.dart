import 'package:flutter/foundation.dart';

/// Whether this server lets drivers browse and reserve scheduled rides:
/// `scheduled_reservations_enabled` on the public GET /config/client-flags.
///
/// Only the JSON literal `true` turns it on. A missing key (an older server),
/// any other value, or no answer yet is off, and then nothing new is shown:
/// no "Scheduled rides" entry in the Menu or Home Options.
///
/// [ClientConfigService] hands every good client-flags answer here. A 404
/// from the scheduled-rides routes themselves (the server switched the
/// feature off after the flag was read) turns it off for the rest of the
/// session via [markUnavailable].
class ScheduledReservationsFlag extends ValueNotifier<bool> {
  ScheduledReservationsFlag._() : super(false);
  static final ScheduledReservationsFlag I = ScheduledReservationsFlag._();

  bool _serverLacksRoutes = false;

  /// Pure: the switch in a client-flags body.
  static bool enabledFrom(Object? body) =>
      body is Map && body['scheduled_reservations_enabled'] == true;

  /// True while the entry should show.
  bool get enabled => value;

  /// Takes a fresh server answer (notifies only when it changed).
  void apply(bool on) {
    value = on && !_serverLacksRoutes;
  }

  /// The routes answered 404/405: hide the entry for this session.
  void markUnavailable() {
    _serverLacksRoutes = true;
    value = false;
  }

  @visibleForTesting
  void resetForTests() {
    _serverLacksRoutes = false;
    value = false;
  }
}
