import 'package:flutter/foundation.dart';
import 'package:riden_driver_app/models/scheduled_pickup.dart';
import 'package:riden_driver_app/screens/scheduled_rides/scheduled_rides_screen.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

/// Pushes about the driver's reserved scheduled rides:
///
///  * `scheduled_go_online`        — be online soon to keep a pickup;
///  * `scheduled_reservation_lost` — not online in time, the ride went back;
///  * `scheduled_time_changed`     — the rider moved the pickup (released);
///  * `scheduled_ride_cancelled`   — the rider cancelled.
///
/// Every one bumps [changes] (an open Scheduled rides screen re-reads). In the
/// foreground the driver gets a short notice; a tap on the notification (or a
/// cold start from it) opens the Scheduled rides screen. Logs ids only.
class ScheduledRidePush {
  const ScheduledRidePush._();

  static const String goOnline = 'scheduled_go_online';
  static const String reservationLost = 'scheduled_reservation_lost';
  static const String timeChanged = 'scheduled_time_changed';
  static const String rideCancelled = 'scheduled_ride_cancelled';

  static const Set<String> kinds = {
    goOnline,
    reservationLost,
    timeChanged,
    rideCancelled,
  };

  static bool isKind(String kind) => kinds.contains(kind);

  /// Bumped on every one of these pushes; the screen listens and re-reads.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  /// Opens the Scheduled rides screen (or refreshes it when it is already
  /// open). Tests swap it.
  @visibleForTesting
  static void Function() openScreen = ScheduledRidesScreen.open;

  /// Shows the foreground notice. Tests swap it.
  @visibleForTesting
  static void Function(String kind, String title, String message) notice =
      _snackbar;

  static void _snackbar(String kind, String title, String message) {
    if (kind == goOnline) {
      RidenSnackbar.warning(
        title: title,
        message: message,
        playFeedback: false,
      );
      RidenSnackbar.playAttentionSound();
    } else {
      RidenSnackbar.success(
        title: title,
        message: message,
        playFeedback: false,
      );
      RidenSnackbar.playStatusChangeSound();
    }
  }

  static final Map<String, DateTime> _seen = {};

  /// Default copy when the push carries no body of its own.
  static ({String title, String message}) copyFor(
    String kind,
    Map<String, dynamic> data, {
    DateTime? now,
  }) {
    final at = ScheduledPickup.parse(data['scheduled_at']);
    final by =
        ScheduledPickup.parse(data['online_by']) ??
        at?.subtract(const Duration(minutes: 30));
    final pickup = at == null
        ? 'your'
        : 'your ${ScheduledPickup.time(at, now: now)}';
    switch (kind) {
      case goOnline:
        return (
          title: 'Go online for your pickup',
          message: by == null
              ? 'Go online soon to keep $pickup pickup.'
              : 'Go online by ${ScheduledPickup.time(by, now: now)} to keep $pickup pickup.',
        );
      case reservationLost:
        return (
          title: 'Pickup released',
          message:
              "You weren't online in time, so $pickup pickup went back to other drivers.",
        );
      case timeChanged:
        return (
          title: 'Pickup time changed',
          message:
              "The rider changed the time of $pickup pickup. It's back in the list.",
        );
      default:
        return (
          title: 'Pickup cancelled',
          message: 'The rider cancelled $pickup pickup.',
        );
    }
  }

  /// Returns true when [data] was one of these. [opened] is a tap on the
  /// notification (or a cold start from it). [title]/[body] are the push's
  /// own text, preferred over the default copy.
  static bool handle(
    Map<String, dynamic> data, {
    required bool opened,
    String? title,
    String? body,
  }) {
    final kind = (data['type'] ?? data['event'] ?? '').toString().trim();
    if (!isKind(kind)) return false;
    final rideId = (data['ride_id'] ?? '').toString();
    debugPrint(
      '[scheduled] $kind ${rideId.isEmpty ? '?' : rideId}'
      '${opened ? ' (opened)' : ''}',
    );
    changes.value++;
    if (opened) {
      try {
        openScreen();
      } catch (_) {}
      return true;
    }
    // onMessage and a replay of the same push: one notice.
    final t = DateTime.now();
    _seen.removeWhere((_, at) => t.difference(at) > const Duration(minutes: 2));
    final key = '$kind|$rideId|${data['scheduled_at'] ?? ''}';
    if (rideId.isNotEmpty && _seen.containsKey(key)) return true;
    _seen[key] = t;
    final copy = copyFor(kind, data);
    final heading = (title ?? '').trim();
    final text = (body ?? '').trim();
    try {
      notice(
        kind,
        heading.isNotEmpty ? heading : copy.title,
        text.isNotEmpty ? text : copy.message,
      );
    } catch (_) {}
    return true;
  }

  @visibleForTesting
  static void resetForTests() {
    _seen.clear();
    notice = _snackbar;
    openScreen = ScheduledRidesScreen.open;
  }
}
