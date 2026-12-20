import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/pickup_move.dart';
import 'package:riden_driver_app/models/pickup_spot.dart';
import 'package:riden_driver_app/services/client_config.dart';
import 'package:riden_driver_app/services/pickup_move_api.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

/// Where the driver's "ask the rider to move" stands for one ride.
enum PickupMovePhase {
  idle,

  /// Sent; the rider has [PickupMoveState.expiresAt] to answer.
  waiting,

  /// The rider kept their pickup ([PickupMoveState.expired]: they did not
  /// answer in time). The no-fault "couldn't stop safely" cancel is offered.
  declined,

  /// The rider is meeting the driver at the new point.
  moved,
}

@immutable
class PickupMoveState {
  const PickupMoveState({
    this.phase = PickupMovePhase.idle,
    this.rideId = '',
    this.request,
    this.expiresAt,
    this.expired = false,
    this.road,
  });

  static const PickupMoveState idle = PickupMoveState();

  final PickupMovePhase phase;
  final String rideId;
  final PickupMoveRequest? request;

  /// Local (phone clock) deadline while [PickupMovePhase.waiting].
  final DateTime? expiresAt;
  final bool expired;

  /// The new pickup's road after [PickupMovePhase.moved].
  final String? road;

  bool isFor(String id) => phase != PickupMovePhase.idle && rideId == id;
}

/// Part D on the driver's side: sends the request, waits for the rider and
/// applies the answer (`pickup_moved` / `pickup_move_declined` socket
/// frames, or the local 90 s expiry).
///
/// On `pickup_moved` the ride's pickup becomes the new point: the booking's
/// pickup (marker, address line), the navigation target and so the pickup
/// leg's route — which [TrackingService] redraws and shares (SharedRouteSync
/// posts a new `to_pickup` leg because its target changed).
class PickupMoveController {
  PickupMoveController({
    PickupMoveApi? api,
    DateTime Function()? clock,
    this.enabled,
    this.currentBooking,
    this.bookingChanged,
    this.retarget,
    this.toast,
    this.reread,
  }) : api = api ?? PickupMoveApi(),
       _clock = clock ?? DateTime.now;

  static PickupMoveController I = PickupMoveController();

  final PickupMoveApi api;
  final DateTime Function() _clock;

  /// Tests swap these; the defaults go to the app's services.
  @visibleForTesting
  bool Function()? enabled;
  @visibleForTesting
  BookingModel? Function()? currentBooking;
  @visibleForTesting
  VoidCallback? bookingChanged;
  @visibleForTesting
  Future<void> Function(LatLng point)? retarget;
  @visibleForTesting
  void Function(String title, String message)? toast;
  @visibleForTesting
  Future<void> Function(String rideId)? reread;

  final ValueNotifier<PickupMoveState> state = ValueNotifier(
    PickupMoveState.idle,
  );

  /// Rides whose server answered 404 (older server): no button for them.
  final Set<String> _unsupported = {};
  Timer? _expiry;

  bool get _on =>
      (enabled ?? () => ClientConfigService.I.lastGood?.pickupMove == true)();

  /// The button shows: flag on, the server knows the feature for this ride,
  /// and no request is waiting for the rider.
  bool canAsk(String rideId) =>
      rideId.isNotEmpty &&
      _on &&
      !_unsupported.contains(rideId) &&
      !(state.value.isFor(rideId) &&
          state.value.phase == PickupMovePhase.waiting);

  @visibleForTesting
  bool unsupportedFor(String rideId) => _unsupported.contains(rideId);

  /// The rider declined (or let the request expire) on this ride.
  bool declinedFor(String rideId) =>
      state.value.isFor(rideId) &&
      state.value.phase == PickupMovePhase.declined;

  /// The server's hazards + safer spot (no suggestion when unknown). A 404
  /// hides the button for this ride.
  Future<PickupMoveSuggestResult> suggest(String rideId) async {
    final r = await api.suggest(rideId);
    if (r.notSupported) _markUnsupported(rideId);
    return r;
  }

  Future<PickupMoveSendResult> send(String rideId, PickupMoveDraft d) async {
    final r = await api.send(rideId, d);
    switch (r.status) {
      case PickupMoveSendStatus.sent:
        final req =
            r.request ??
            PickupMoveRequest(id: '', lat: d.lat, lng: d.lng, road: d.road);
        _wait(rideId, req);
      case PickupMoveSendStatus.notSupported:
        _markUnsupported(rideId);
      default:
        break;
    }
    return r;
  }

  void _markUnsupported(String rideId) {
    _unsupported.add(rideId);
    _notify();
  }

  // ValueNotifier skips equal values; the button visibility also depends on
  // [_unsupported], so poke listeners explicitly.
  final ValueNotifier<int> changes = ValueNotifier(0);
  void _notify() => changes.value++;

  void _wait(String rideId, PickupMoveRequest req) {
    _expiry?.cancel();
    final until = _clock().add(req.window);
    state.value = PickupMoveState(
      phase: PickupMovePhase.waiting,
      rideId: rideId,
      request: req,
      expiresAt: until,
    );
    // A small grace past the deadline so the server's own expiry frame
    // (when it sends one) usually lands first.
    _expiry = Timer(req.window + const Duration(seconds: 2), () {
      final s = state.value;
      if (s.isFor(rideId) &&
          s.phase == PickupMovePhase.waiting &&
          s.request?.id == req.id) {
        _declined(rideId, expired: true);
      }
    });
    _notify();
  }

  void _declined(String rideId, {required bool expired}) {
    _expiry?.cancel();
    _expiry = null;
    state.value = PickupMoveState(
      phase: PickupMovePhase.declined,
      rideId: rideId,
      request: state.value.isFor(rideId) ? state.value.request : null,
      expired: expired,
    );
    _notify();
  }

  /// The driver closed the "Rider kept their pickup" card.
  void dismiss(String rideId) {
    if (!state.value.isFor(rideId)) return;
    if (state.value.phase == PickupMovePhase.waiting) return;
    state.value = PickupMoveState.idle;
    _notify();
  }

  /// The ride ended: forget it.
  void reset() {
    _expiry?.cancel();
    _expiry = null;
    state.value = PickupMoveState.idle;
    _notify();
  }

  /// A socket frame (`pickup_moved` / `pickup_move_declined`), flat or with
  /// its fields under `payload` / `data`.
  void onFrame(Map<String, dynamic> frame) {
    final f = flatten(frame);
    final event = f['event']?.toString() ?? f['type']?.toString() ?? '';
    final rideId = f['ride_id']?.toString() ?? '';
    if (rideId.isEmpty) return;
    if (event == 'pickup_move_declined') {
      final s = state.value;
      if (!s.isFor(rideId) || s.phase != PickupMovePhase.waiting) return;
      final reqId = f['request_id']?.toString() ?? '';
      final mine = s.request?.id ?? '';
      if (reqId.isNotEmpty && mine.isNotEmpty && reqId != mine) return;
      _declined(rideId, expired: f['expired'] == true);
    } else if (event == 'pickup_moved') {
      final p = f['pickup'];
      if (p is! Map) return;
      double? n(Object? v) {
        final d = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
        return d != null && d.isFinite ? d : null;
      }

      final lat = n(p['lat']);
      final lng = n(p['lng']);
      if (lat == null || lng == null) return;
      unawaited(
        _applyMoved(
          rideId,
          lat,
          lng,
          PickupSpot.text(p['road']),
          PickupKind.parse(p['kind']) ?? PickupKind.moved,
        ),
      );
    }
  }

  static Map<String, dynamic> flatten(Map<String, dynamic> frame) {
    final out = <String, dynamic>{};
    for (final k in const ['data', 'payload']) {
      final inner = frame[k];
      if (inner is Map) {
        inner.forEach((key, v) => out['$key'] = v);
      }
    }
    frame.forEach((k, v) {
      if (k != 'data' && k != 'payload') out.putIfAbsent(k, () => v);
    });
    return out;
  }

  BookingModel? _booking() {
    final f = currentBooking;
    if (f != null) return f();
    try {
      return Get.find<BookingController>().currentBooking;
    } catch (_) {
      return null;
    }
  }

  Future<void> _applyMoved(
    String rideId,
    double lat,
    double lng,
    String? road,
    PickupKind kind,
  ) async {
    final b = _booking();
    if (b == null || (b.stringId ?? b.id.toString()) != rideId) return;
    _expiry?.cancel();
    _expiry = null;
    final previous = b.pickupSpot;
    final label = road ?? 'New pickup spot';
    b.updatePickupLocation(
      latitude: lat,
      longitude: lng,
      title: label,
      address: label,
    );
    b.pickupSpot = PickupSpot(
      road: road,
      kind: kind,
      note: previous.note,
      driverNote: previous.driverNote,
    );
    state.value = PickupMoveState(
      phase: PickupMovePhase.moved,
      rideId: rideId,
      road: road,
    );
    _notify();
    try {
      (bookingChanged ??
          () => Get.find<BookingController>().rxCurrentBooking.refresh())();
    } catch (_) {}
    (toast ?? _toast)(
      'Pickup moved',
      road == null
          ? 'Rider is meeting you at the new spot'
          : 'Rider is meeting you at $road',
    );
    try {
      await (retarget ??
          (LatLng p) =>
              Get.find<TrackingService>().movePickup(p))(LatLng(lat, lng));
    } catch (e) {
      debugPrint('[PickupMove] reroute failed (${e.runtimeType})');
    }
    // The server's own address line for the new point.
    try {
      await (reread ??
          (String id) => Get.find<BookingController>().rereadRide(id))(rideId);
    } catch (_) {}
  }

  static void _toast(String title, String message) =>
      RidenSnackbar.success(title: title, message: message);
}
