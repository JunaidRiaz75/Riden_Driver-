import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/services/connection_monitor.dart';
import 'package:riden_driver_app/services/offline_action_queue.dart';
import 'package:riden_driver_app/services/ride_action_replayer.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

/// Wires the offline layer (P1_OFFLINE_QUEUE) to the app: starts the
/// connection monitor, gives the action queue its HTTP replayer, and answers
/// "should this tap / post be saved instead of sent?".
///
/// With the flag off every question answers "no" and nothing is started, so
/// the app behaves exactly as before.
class OfflineLayer {
  const OfflineLayer._();

  static bool _started = false;

  /// Starts the monitor and the queue (once). [onActionSent] runs after a
  /// replayed tap the server took, with the response body.
  static void ensureStarted({
    void Function(QueuedKind kind, String rideId, String body)? onActionSent,
  }) {
    if (!FeatureFlags.offlineActionQueue || _started) return;
    _started = true;
    installReplayer(onActionSent: onActionSent);
    ConnectionMonitor.I.start();
    unawaited(OfflineActionQueue.I.init());
  }

  /// Gives the queue its HTTP replayer (everything [ensureStarted] does except
  /// watching the network and loading saved items).
  @visibleForTesting
  static void installReplayer({
    void Function(QueuedKind kind, String rideId, String body)? onActionSent,
  }) {
    final queue = OfflineActionQueue.I;
    queue.replayer = RideActionReplayer(
      readStatus: _readStatus,
      postAction: _postAction,
      postLocation: _postLocation,
      onActionSent: onActionSent,
      onPinRequired: () => onPickupPinRequired?.call(),
    ).call;
    queue.onNotice = (message) =>
        RidenSnackbar.warning(title: 'A saved tap needs you', message: message);
  }

  /// Set by the booking layer (see BookingController.pickupPinSeen).
  static void Function()? onPickupPinRequired;

  @visibleForTesting
  static void resetForTests() => _started = false;

  /// True while a driver tap should be saved rather than sent: the phone is
  /// offline.
  static bool get shouldSaveTaps =>
      FeatureFlags.offlineActionQueue && ConnectionMonitor.I.isOffline;

  /// True while a location post should go through the queue: offline, or
  /// older saved posts are still waiting (a newer post must not overtake them).
  static bool get shouldBufferLocation {
    if (!FeatureFlags.offlineActionQueue) return false;
    final q = OfflineActionQueue.I;
    return ConnectionMonitor.I.isOffline || !q.isEmpty || q.isFlushing;
  }

  /// A request just failed with a network error.
  static void reportNetworkFailure() {
    if (!FeatureFlags.offlineActionQueue) return;
    unawaited(ConnectionMonitor.I.reportFailure());
  }

  // ---- HTTP -----------------------------------------------------------------

  static Future<String?> _readStatus(String rideId) async {
    final res = await authedGet(
      Uri.parse(ApiConstants.driverRideLiveEndpoint(rideId)),
      timeout: const Duration(seconds: 8),
    );
    if (res.statusCode >= 500) throw StateError('server ${res.statusCode}');
    if (res.statusCode != 200) return null;
    return RideActionReplayer.statusFromLiveBody(res.body);
  }

  static Future<ReplayPost> _postAction(QueuedKind kind, String rideId) async {
    final url = switch (kind) {
      QueuedKind.arrive => ApiConstants.arrivedRideEndpoint(rideId),
      QueuedKind.start => ApiConstants.startRideEndpoint(rideId),
      QueuedKind.complete => ApiConstants.completeRideEndpoint(rideId),
      QueuedKind.location => ApiConstants.driverLocationEndpoint(rideId),
    };
    try {
      final res = await authedPost(
        Uri.parse(url),
        timeout: const Duration(seconds: 10),
      );
      return ReplayPost(status: res.statusCode, body: res.body);
    } catch (_) {
      return const ReplayPost.network();
    }
  }

  static Future<ReplayPost> _postLocation(QueuedItem item) async {
    try {
      final res = await authedPost(
        Uri.parse(ApiConstants.driverLocationEndpoint(item.rideId)),
        body: json.encode({
          'lat': item.data['lat'],
          'lng': item.data['lng'],
          'heading': item.data['heading'],
        }),
        timeout: const Duration(seconds: 10),
      );
      return ReplayPost(status: res.statusCode, body: res.body);
    } catch (_) {
      return const ReplayPost.network();
    }
  }
}
