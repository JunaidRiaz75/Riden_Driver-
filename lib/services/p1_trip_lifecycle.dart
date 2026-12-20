import 'dart:async';

import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/models/gps_fix.dart';
import 'package:riden_driver_app/services/arsb_card_queue.dart';
import 'package:riden_driver_app/services/auto_arrive.dart';
import 'package:riden_driver_app/services/near_destination.dart';
import 'package:riden_driver_app/widgets/trip_prompt_cards.dart';

/// Where the driver is in a trip, as the Phase 1 gates see it.
enum TripLeg {
  /// No trip (online, offline, or an offer on the table).
  none,

  /// Heading to the pickup; not yet arrived.
  toPickup,

  /// Arrived at the pickup; waiting for the rider.
  atPickup,

  /// The trip is under way, heading for the drop-off.
  onTrip,
}

/// The ride facts the two trip cards print.
class TripInfo {
  const TripInfo({
    required this.rideId,
    this.passengerName = '',
    this.pickupAddress = '',
    this.destinationAddress = '',
    this.earnLabel,
  });

  final String rideId;
  final String passengerName;
  final String pickupAddress;
  final String destinationAddress;

  /// The driver's own estimate, "C$24.60"; null when the server sent none.
  final String? earnLabel;
}

/// Runs the two GPS-driven trip prompts (P1_AUTO_ARRIVE, P1_AT_DESTINATION)
/// and keeps their cards in the [ArsbCardQueue]. Home calls [sync] whenever the
/// trip's leg may have changed; it is idempotent.
///
///  * toPickup: an [AutoArriveController] watches GPS and, on a steady
///    accurate fix within 40 m, asks the server to mark the driver arrived.
///    Home applies the arrival, then the "You've arrived at pickup" card shows.
///  * onTrip: near the drop-off (the server's `near_destination`, else a local
///    60 m check on a good fix) the "At destination?" card offers a one-tap
///    Complete. It never completes by itself; "Not yet" hides it until the
///    driver has left the area and come back.
class P1TripLifecycle {
  P1TripLifecycle({
    required this.queue,
    required this.fixes,
    required this.pickup,
    required this.destination,
    required this.hasPendingStops,
    required this.serverNear,
    required this.serverNearChanges,
    required this.postAutoArrive,
    required this.applyArrival,
    required this.completeTrip,
  });

  final ArsbCardQueue queue;
  final Stream<GpsFix> fixes;
  final List<double> Function() pickup;
  final List<double> Function() destination;
  final bool Function() hasPendingStops;

  /// `near_destination` from the last live read; null when absent.
  final bool? Function() serverNear;
  final Stream<bool?> serverNearChanges;

  final Future<AutoArriveResult> Function(
    String rideId,
    double accuracyM,
    double speedKmh,
  )
  postAutoArrive;

  /// Home's post-arrival steps (the wait ticker, the drop-off route, "Start
  /// Ride"). Returns when the arrival was applied, or null if it could not be.
  final Future<DateTime?> Function() applyArrival;

  /// The ordinary complete flow.
  final Future<void> Function() completeTrip;

  TripLeg _leg = TripLeg.none;
  TripInfo? _info;

  AutoArriveController? _auto;
  String? _autoRide;
  String? _autoCard;

  StreamSubscription<GpsFix>? _destFixes;
  StreamSubscription<bool?>? _destServer;
  final LocalNearDestination _local = LocalNearDestination();
  final AtDestinationGate _gate = AtDestinationGate();
  String? _destRide;

  TripLeg get leg => _leg;

  /// Moves to [leg] for [info]'s ride and starts or stops what that leg needs.
  void sync(TripLeg leg, [TripInfo? info]) {
    _leg = leg;
    if (info != null) _info = info;
    queue.setTripActive(leg != TripLeg.none);
    _syncAutoArrive();
    _syncDestination();
    if (leg == TripLeg.none) _info = null;
  }

  void dispose() {
    _stopAuto();
    _stopDestination();
    final id = _autoCard;
    if (id != null) queue.remove(id);
  }

  // ---- auto-arrive ----------------------------------------------------------

  void _syncAutoArrive() {
    final info = _info;
    final want =
        FeatureFlags.autoArrive && _leg == TripLeg.toPickup && info != null;
    if (!want) {
      _stopAuto();
      // The card belongs to the pickup; it goes once the trip starts or ends.
      if (_leg != TripLeg.atPickup) _removeAutoCard();
      return;
    }
    if (_auto != null && _autoRide == info.rideId) return;
    _stopAuto();
    final rideId = info.rideId;
    _autoRide = rideId;
    _auto = AutoArriveController(
      fixes: fixes,
      pickup: pickup,
      post: (acc, speed) => postAutoArrive(rideId, acc, speed),
      onArrived: () => unawaited(_onAutoArrived(rideId)),
    )..start();
  }

  Future<void> _onAutoArrived(String rideId) async {
    final arrivedAt = await applyArrival();
    final info = _info;
    if (arrivedAt == null || info == null || info.rideId != rideId) return;
    final id = autoArriveCardId(rideId);
    _autoCard = id;
    queue.submit(
      autoArriveCard(
        rideId: rideId,
        passengerName: info.passengerName,
        pickupAddress: info.pickupAddress,
        arrivedAt: arrivedAt,
        onWrongLocation: () => queue.remove(id),
      ),
    );
  }

  void _stopAuto() {
    _auto?.stop();
    _auto = null;
    _autoRide = null;
  }

  void _removeAutoCard() {
    final id = _autoCard;
    if (id == null) return;
    queue.remove(id);
    _autoCard = null;
  }

  // ---- at destination -------------------------------------------------------

  void _syncDestination() {
    final info = _info;
    final want =
        FeatureFlags.atDestinationPrompt &&
        _leg == TripLeg.onTrip &&
        info != null;
    if (!want) {
      if (_destRide != null) {
        _hideDestinationCard(_destRide!);
        _stopDestination();
      }
      return;
    }
    if (_destRide == info.rideId) {
      _evaluateDestination(null);
      return;
    }
    _stopDestination();
    _destRide = info.rideId;
    _destFixes = fixes.listen(_evaluateDestination);
    _destServer = serverNearChanges.listen((_) => _evaluateDestination(null));
    _evaluateDestination(null);
  }

  void _evaluateDestination(GpsFix? fix) {
    final info = _info;
    final rideId = _destRide;
    if (info == null || rideId == null || _leg != TripLeg.onTrip) return;
    final bool near;
    if (hasPendingStops()) {
      near = false;
    } else {
      final server = serverNear();
      final d = destination();
      if (server != null) {
        near = server;
      } else if (fix != null && d.length >= 2) {
        near = _local.update(fix, d[0], d[1]);
      } else {
        near = _local.near;
      }
    }
    if (_gate.update(near)) {
      queue.submitIfAbsent(_destinationCard(rideId, info));
    } else {
      _hideDestinationCard(rideId);
    }
  }

  ArsbCard _destinationCard(String rideId, TripInfo info) {
    return atDestinationCard(
      rideId: rideId,
      destinationAddress: info.destinationAddress,
      earnLabel: info.earnLabel,
      onComplete: completeTrip,
      onNotYet: () {
        _gate.dismiss();
        _hideDestinationCard(rideId);
      },
    );
  }

  void _hideDestinationCard(String rideId) =>
      queue.remove(atDestinationCardId(rideId));

  void _stopDestination() {
    _destFixes?.cancel();
    _destServer?.cancel();
    _destFixes = null;
    _destServer = null;
    _destRide = null;
    _local.reset();
    _gate.reset();
  }
}
