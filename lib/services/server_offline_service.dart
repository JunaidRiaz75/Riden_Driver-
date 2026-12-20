import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/services/hos_api.dart';

/// Where the server's "you are offline" came from.
enum ServerOfflineSource { socket, heartbeat }

/// The server took this driver offline by itself.
class ServerOfflineNotice {
  const ServerOfflineNotice({
    required this.message,
    required this.source,
    this.reason,
  });

  /// `OUTSIDE_JURISDICTION`, `HOS_LIMIT_REACHED`, … or null (a heartbeat
  /// that only said `is_online: false`).
  final String? reason;
  final String message;
  final ServerOfflineSource source;

  static const outsideJurisdiction = 'OUTSIDE_JURISDICTION';
  static const hosLimitReached = 'HOS_LIMIT_REACHED';
  static const hosDrivingLimit = 'HOS_DRIVING_LIMIT';
  static const hosWeeklyLimit = 'HOS_WEEKLY_LIMIT';

  /// An admin suspended, deactivated or re-tagged the active vehicle so it
  /// can no longer take rides.
  static const vehicleNotDispatchable = 'VEHICLE_NOT_DISPATCHABLE';

  /// Shown when the server gave no words of its own.
  static const generic = "You've been taken offline.";

  /// The snackbar title.
  String get title => switch (reason) {
    outsideJurisdiction => "You're outside your area",
    hosLimitReached || hosDrivingLimit => 'Driving limit reached',
    hosWeeklyLimit => 'Weekly limit reached',
    vehicleNotDispatchable => 'Vehicle unavailable',
    _ => "You're offline",
  };

  factory ServerOfflineNotice.fromPayload(
    Map<String, dynamic> p,
    ServerOfflineSource source,
  ) {
    final reason = p['reason']?.toString().trim() ?? '';
    final message = p['message']?.toString().trim() ?? '';
    return ServerOfflineNotice(
      reason: reason.isEmpty ? null : reason,
      message: message.isEmpty ? generic : message,
      source: source,
    );
  }

  @override
  String toString() => 'ServerOfflineNotice($reason: $message)';
}

/// The backend takes a driver offline by itself: the 14 h HOS limit, or
/// leaving the licensed jurisdiction. It closes the duty session and sends
/// the `presence_offline` socket event; the presence heartbeat answers
/// `is_online: false` from then on (the belt-and-braces signal).
///
/// Either signal flips the app offline exactly like the Go Offline tap —
/// online flag, auto-assign polling, position heartbeat — WITHOUT posting
/// /presence/offline again (the server already closed the session). Home
/// listens to [notice] for the screen state and the message.
///
/// Never during a ride: the server doesn't send it then, but a notice that
/// arrives anyway is held and its words reused by the heartbeat's
/// `is_online: false` once the ride is over.
class ServerOfflineService {
  ServerOfflineService._();
  static final ServerOfflineService I = ServerOfflineService._();

  /// The last notice that took the driver offline (a new instance each
  /// time, so listeners fire on every one).
  final notice = Rxn<ServerOfflineNotice>();

  ServerOfflineNotice? _held;

  /// A notice that arrived during a ride, if any.
  @visibleForTesting
  ServerOfflineNotice? get held => _held;

  /// True while the app thinks the driver is online.
  @visibleForTesting
  static bool Function() isOnline = _isOnline;

  /// True while a ride holds the driver (accepted, arrived, started).
  @visibleForTesting
  static bool Function() rideActive = _rideActive;

  /// The screen's own "on a ride screen" check (offer, pickup, trip, rating),
  /// registered by Home while it is mounted.
  static bool Function()? onRideScreen;

  /// The local half of Go Offline. Tests swap it.
  @visibleForTesting
  static Future<void> Function() goOfflineLocally = _goOfflineLocally;

  static bool _isOnline() {
    try {
      if (Get.isRegistered<AuthController>()) {
        return Get.find<AuthController>().isOnline.value;
      }
    } catch (_) {}
    return false;
  }

  static bool _rideActive() {
    try {
      if (Get.isRegistered<BookingController>()) {
        final b = Get.find<BookingController>().currentBooking;
        if (b != null && b.isActiveRide) return true;
      }
    } catch (_) {}
    return false;
  }

  static Future<void> _goOfflineLocally() async {
    // No endDuty(): the server already closed the session.
    HosApi.stopHeartbeat();
    try {
      if (Get.isRegistered<BookingController>()) {
        Get.find<BookingController>().stopAutoAssignPolling();
      }
    } catch (_) {}
    try {
      if (Get.isRegistered<AuthController>()) {
        await Get.find<AuthController>().setOnlineStatus(false);
      }
    } catch (_) {}
  }

  bool _busy() {
    if (rideActive()) return true;
    try {
      return onRideScreen?.call() ?? false;
    } catch (_) {
      return false;
    }
  }

  /// The `presence_offline` socket frame. True when it took the driver
  /// offline.
  Future<bool> onSocketFrame(Map<String, dynamic> p) =>
      _apply(ServerOfflineNotice.fromPayload(p, ServerOfflineSource.socket));

  /// A heartbeat answered `is_online: false` (its body may carry
  /// `reason` / `message` too). True when it took the driver offline.
  Future<bool> onHeartbeatOffline(Map<String, dynamic> body) {
    var n = ServerOfflineNotice.fromPayload(
      body,
      ServerOfflineSource.heartbeat,
    );
    // The socket frame came first but during a ride: its words, not the
    // generic line.
    final held = _held;
    if (n.reason == null && held != null) {
      n = ServerOfflineNotice(
        reason: held.reason,
        message: held.message,
        source: ServerOfflineSource.heartbeat,
      );
    }
    return _apply(n);
  }

  Future<bool> _apply(ServerOfflineNotice n) async {
    // Already offline (Go Offline tapped, or the other signal got here
    // first): nothing to flip and no second message.
    if (!isOnline()) {
      _held = null;
      return false;
    }
    if (_busy()) {
      _held = n;
      return false;
    }
    _held = null;
    await goOfflineLocally();
    notice.value = n;
    return true;
  }

  /// Sign-out / tests.
  void reset() {
    _held = null;
    notice.value = null;
  }
}
