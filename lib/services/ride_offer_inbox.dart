import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:get/get.dart';

import 'package:riden_driver_app/controllers/booking_controller.dart';

/// Where an offer signal came from.
enum OfferSignal {
  /// The `ride_offer` socket frame.
  socket,

  /// A `ride_offer` push that arrived while the app was open.
  push,

  /// The driver tapped a `ride_offer` push (background tap or cold start).
  pushOpened,
}

/// One place for every "you have a ride offer" signal (Phase K Item 9 F1).
///
/// The server sends each offer as a socket frame AND an urgent push
/// (`type: ride_offer`, net-only), and the app also polls
/// `/driver-rides/available`. All three must make ONE card:
///
///  * socket frame and foreground push take the same path — record the offer
///    window and stops, then re-read `/driver-rides/available` (the poll's
///    card presentation already dedupes by ride id);
///  * a second signal for the same ride while its window is open is dropped;
///  * a tapped push (background / terminated) re-reads `/available`;
///  * a push whose `offer_expires_at` is over even allowing for clock skew
///    is ignored (the socket frame is real time and keeps today's
///    behaviour). `offer_expires_at` is the SERVER's clock: a phone running
///    a few seconds fast must not drop a fresh offer, so the gate allows
///    [clockSkewAllowance] and the duplicate window prefers "received +
///    `offer_timeout_seconds`", like OfferWindows.record.
class RideOfferInbox {
  RideOfferInbox({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static RideOfferInbox I = RideOfferInbox();

  static const String kind = 'ride_offer';
  static const Duration _defaultWindow = Duration(seconds: 10);
  static const Duration _maxWindow = Duration(minutes: 5);

  /// How far the phone's clock may run ahead of the server's before a push
  /// is judged by `offer_expires_at` alone. Offer windows are ~10–15 s, so
  /// a tighter check dropped fresh offers on a phone a few seconds fast; a
  /// late tap that slips through only re-reads /available.
  static const Duration clockSkewAllowance = Duration(seconds: 60);

  final DateTime Function() _clock;

  /// ride id -> until when a repeat signal is a duplicate.
  final Map<String, DateTime> _seen = {};

  /// Test seams: what an admitted offer does (default: BookingController).
  @visibleForTesting
  void Function(Map<String, dynamic> offer)? recordHook;
  @visibleForTesting
  void Function()? refreshHook;

  /// The payload's kind is `ride_offer` (`type` on pushes, `event` on frames).
  static bool isKind(Map<String, dynamic> data) =>
      (data['type'] ?? data['event'] ?? '').toString().trim() == kind;

  /// Handles one offer signal. Returns true when the payload was consumed
  /// (acted on, or dropped as a duplicate / expired offer), so no generic
  /// notice is shown for it.
  bool receive(Map<String, dynamic> raw, {required OfferSignal source}) {
    final p = normalize(raw);
    final rideId = p['ride_id']?.toString().trim() ?? '';
    if (rideId.isEmpty) return false;
    final now = _clock();
    _seen.removeWhere((_, until) => !until.isAfter(now));

    final expiresAt = parseUtc(p['offer_expires_at']);
    if (source != OfferSignal.socket &&
        expiresAt != null &&
        !expiresAt.add(clockSkewAllowance).isAfter(now)) {
      return true; // over before it reached us, whatever the clock skew
    }

    // Stops only ever come on the frame; keep them even when the push won.
    _recordStops(p);

    final duplicate = _seen.containsKey(rideId);
    if (duplicate && source != OfferSignal.pushOpened) return true;

    if (!duplicate) {
      _seen[rideId] = _until(now, expiresAt, p['offer_timeout_seconds']);
      _recordWindow(p);
    }
    _refresh();
    return true;
  }

  /// A signal for [rideId] was handled and its window is still open.
  bool isOpen(String rideId) {
    final until = _seen[rideId];
    return until != null && until.isAfter(_clock());
  }

  /// Forget everything (logout / tests).
  void clear() => _seen.clear();

  /// FCM data values are all strings; the socket frame's are typed. The
  /// offer window reads numbers.
  @visibleForTesting
  static Map<String, dynamic> normalize(Map<String, dynamic> raw) {
    final p = Map<String, dynamic>.from(raw);
    for (final key in const [
      'offer_timeout_seconds',
      'driver_earning_estimate',
      'pickup_eta_minutes',
      'pickup_distance_km',
      'stop_count',
    ]) {
      final v = p[key];
      if (v is String) {
        final n = num.tryParse(v.trim());
        if (n == null) {
          p.remove(key);
        } else {
          p[key] = n;
        }
      }
    }
    return p;
  }

  /// `offer_expires_at` is a Python isoformat of a UTC datetime; a bare
  /// value is UTC.
  @visibleForTesting
  static DateTime? parseUtc(Object? v) {
    if (v == null) return null;
    final s = v.toString().trim();
    if (s.isEmpty) return null;
    final hasZone = RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(s);
    return DateTime.tryParse(hasZone ? s : '${s}Z');
  }

  /// Until when a repeat signal for the ride is a duplicate: received +
  /// `offer_timeout_seconds` (no clock agreement needed), tightened by
  /// `offer_expires_at` only while that is still ahead on this phone's
  /// clock — the same rule as OfferWindows.record.
  DateTime _until(DateTime now, DateTime? expiresAt, Object? secs) {
    final timeout = secs is num && secs > 0
        ? Duration(milliseconds: (secs * 1000).round())
        : null;
    var until = now.add(timeout ?? _defaultWindow);
    if (timeout == null && expiresAt != null && expiresAt.isAfter(now)) {
      until = expiresAt; // the server's deadline is all we have
    } else if (expiresAt != null &&
        expiresAt.isAfter(now) &&
        expiresAt.isBefore(until)) {
      until = expiresAt;
    }
    final cap = now.add(_maxWindow);
    return until.isAfter(cap) ? cap : until;
  }

  void _recordWindow(Map<String, dynamic> p) {
    if (recordHook != null) {
      recordHook!(p);
      return;
    }
    try {
      // Recorded before the fetch, so the card's countdown has it.
      Get.find<BookingController>().offerWindows.record(p);
    } catch (_) {}
  }

  void _recordStops(Map<String, dynamic> p) {
    if (recordHook != null) return;
    try {
      Get.find<BookingController>().recordOfferStops(p);
    } catch (_) {}
  }

  void _refresh() {
    if (refreshHook != null) {
      refreshHook!();
      return;
    }
    // Deliberately no sound here: the fetch surfaces the request through
    // home.dart's _presentRideRequest(), which rings once per ride.
    try {
      Get.find<BookingController>().fetchAvailableRides();
    } catch (_) {}
  }
}
