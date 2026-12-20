import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../controllers/auth_controller.dart';
import '../controllers/booking_controller.dart';
import '../controllers/location_controller.dart';
import '../controllers/earning_controller.dart';
import '../models/booking_model.dart';
import '../models/driver_sos.dart';
import '../models/offer_window.dart';
import '../models/ride_completion.dart';
import '../services/driver_sos.dart';
import '../services/go_online_email_policy.dart';
import '../services/hos_api.dart';
import '../services/map_cache_service.dart';
import '../services/offer_risk_gate.dart';
import '../services/tracking_service.dart';
import '../utils/money_format.dart';
import '../utils/riden_snackbar.dart';

/// Which car screen is on show (Phase K Item 6). One screen at a time, all
/// template UI: no free text, no long lists, one or two big actions.
enum CarPhase { idle, offer, toPickup, waiting, inRide, complete }

/// The `phase` value native receives for each [CarPhase].
const carPhaseKeys = <CarPhase, String>{
  CarPhase.idle: 'idle',
  CarPhase.offer: 'offer',
  CarPhase.toPickup: 'to_pickup',
  CarPhase.waiting: 'waiting',
  CarPhase.inRide: 'in_ride',
  CarPhase.complete: 'complete',
};

/// What a car action did.
enum CarActionResult {
  /// It went through.
  done,

  /// The server or a gate said no; `notice` / `actionNotice` says why.
  refused,

  /// It needs the phone (a risk challenge, a PIN): nothing was done.
  checkPhone,

  /// Nothing to act on (no offer, no ride).
  ignored,
}

/// The car's actions, wired to the SAME paths the phone uses, so the car is
/// never a way around a gate:
///  - Go Online: the phone's Go Online gates in the phone's order — vehicle
///    guard → driver verification (approval) → email gate → the server's
///    presence/duty gate (`POST /driver-rides/presence/online`) — and only
///    then the driver is marked online. Like the phone, it never touches the
///    vehicle's own active flag (`PATCH /driver/vehicle/{id}/activate`): that
///    is a different switch, and flipping it from the car re-activated a
///    vehicle the driver had deactivated elsewhere (roomi's 8e4a4b6).
///  - Accept: the risk challenge (ARSB D-4) first; a challenged offer is
///    never accepted from the car, it shows "Check your phone". Then the
///    phone's own `acceptAvailableRide`.
///  - Decline: the phone's `declineRide` (`POST /driver-rides/{id}/decline`).
///
/// Every dependency is a function so tests drive the real decisions without
/// GetX controllers or HTTP.
class CarActions {
  CarActions({
    required this.emailOk,
    required this.hasVehicle,
    required this.approved,
    required this.openDuty,
    required this.markOnline,
    required this.currentBooking,
    required this.accept,
    required this.decline,
    required this.isOnline,
    required this.resumePolling,
    bool Function(BookingModel)? needsRiskChallenge,
    this.stopRequestSound,
    this.onAccepted,
    this.onDeclined,
  }) : needsRiskChallenge = needsRiskChallenge ?? OfferRiskGate.needsChallenge;

  /// The phone's email gate: true when the driver may go online.
  final Future<bool> Function() emailOk;

  /// The phone's "Vehicle Required" guard.
  final bool Function() hasVehicle;

  /// The phone's "Verification Pending" gate
  /// ([AuthController.ensureApprovedForOnline]): true when approved.
  final Future<bool> Function() approved;

  /// The server gate: null when the duty session opened, else the car's one
  /// short line ([GoOnlineRefusal.carNotice]).
  final Future<String?> Function() openDuty;

  /// Heartbeat + online flag + auto-assign polling, after the gate passed.
  final Future<void> Function() markOnline;
  final BookingModel? Function() currentBooking;
  final Future<bool> Function(String rideId) accept;
  final Future<void> Function(String rideId) decline;
  final bool Function() isOnline;
  final void Function() resumePolling;
  final bool Function(BookingModel) needsRiskChallenge;
  final void Function()? stopRequestSound;
  final void Function(BookingModel)? onAccepted;
  final void Function(String rideId)? onDeclined;

  /// Why the last car Go Online was refused ('' when it wasn't); the idle
  /// screen shows it while offline.
  String offlineNotice = '';

  /// One short line for the screen on show ('' for none), e.g. "Check your
  /// phone to accept". Cleared by the next action.
  String actionNotice = '';

  static const checkPhoneToAccept = 'Check your phone to accept';
  static const verifyEmailNotice =
      "Can't go online: verify your email on your phone";
  static const addVehicleNotice =
      "Can't go online: add a vehicle on your phone";
  static const verificationPendingNotice =
      "Can't go online: account verification pending";
  static const offerGoneNotice = 'Ride no longer available';

  Future<CarActionResult> goOnline() async {
    actionNotice = '';
    // Same order as the phone's Go Online tap (home.dart), so the car tells
    // the driver about the same first missing step.
    if (!hasVehicle()) {
      offlineNotice = addVehicleNotice;
      return CarActionResult.refused;
    }
    if (!await approved()) {
      offlineNotice = verificationPendingNotice;
      return CarActionResult.refused;
    }
    if (!await emailOk()) {
      offlineNotice = verifyEmailNotice;
      return CarActionResult.refused;
    }
    final notice = await openDuty();
    if (notice != null) {
      // Stays offline.
      offlineNotice = notice;
      return CarActionResult.refused;
    }
    offlineNotice = '';
    await markOnline();
    return CarActionResult.done;
  }

  Future<CarActionResult> acceptOffer() async {
    actionNotice = '';
    final b = currentBooking();
    if (b == null || !b.isOpenRequest) return CarActionResult.ignored;
    if (needsRiskChallenge(b)) {
      // The challenge takes typed input: phone only. Nothing is accepted.
      actionNotice = checkPhoneToAccept;
      return CarActionResult.checkPhone;
    }
    stopRequestSound?.call();
    final ok = await accept(OfferRiskGate.idOf(b));
    if (!ok) {
      actionNotice = offerGoneNotice;
      // Same as the phone's failed accept: back to waiting for offers.
      if (isOnline()) resumePolling();
      return CarActionResult.refused;
    }
    onAccepted?.call(b);
    return CarActionResult.done;
  }

  Future<CarActionResult> declineOffer() async {
    actionNotice = '';
    final b = currentBooking();
    if (b == null || !b.isOpenRequest) return CarActionResult.ignored;
    final id = OfferRiskGate.idOf(b);
    stopRequestSound?.call();
    await decline(id);
    onDeclined?.call(id);
    // Polling restarts once the server has the decline, so the next poll
    // can't bring the same offer straight back (as on the phone).
    if (isOnline()) resumePolling();
    return CarActionResult.done;
  }
}

/// Bridge between the Flutter app and the in-car surfaces (Apple CarPlay /
/// Android Auto). Native side renders template screens and calls back here
/// for actions; we push driver/ride state whenever it changes.
///
/// Channel contract (both platforms), see docs/CAR_SCREENS.md:
///  Dart -> native  'state'   {phase, online, notice, actionNotice,
///                             todayEarning, passengerName, passengerRating,
///                             pickupTitle, pickupDistance, pickupEta, earning,
///                             requestPhoneCheck, address, addressLabel,
///                             primaryAction, waitingSinceMs, canNavigate,
///                             completedNet, completedTip, sosTitle,
///                             sosDetail, sosActive, + the legacy row keys,
///                             canCancel, canEndEarly}
///  native -> Dart  'goOnline' | 'goOffline' | 'acceptRide' | 'declineRide'
///                  | 'advanceRide' | 'sendSos' | 'navigate' (returns
///                  {lat, lng, label} or null) | 'doneTrip' | 'refresh'
///                  (reply: bool success unless noted)
///                  | 'cancelRide' | 'endTripEarly' (arguments: the reason
///                  string; reply: null on success, else a String the car
///                  shows as the failure)
class CarBridgeService extends GetxService {
  static const _channel = MethodChannel('riden/car');

  /// HomeScreen keeps its own screen in step when the car accepts or
  /// declines (set in its initState, cleared in dispose).
  static void Function(BookingModel booking)? onCarAccepted;
  static void Function(String rideId)? onCarDeclined;

  /// HomeScreen leaves the ride screen when the car cancelled the ride or
  /// ended it early (set in its initState, cleared in dispose).
  static void Function(String rideId)? onCarCancelled;
  static void Function(String rideId)? onCarEndedEarly;

  /// The car's Arrived / Start / Complete: HomeScreen runs the same
  /// phone-side steps as its own buttons (route, tracking, rating screen).
  /// Without a mounted HomeScreen the bridge does the essentials itself.
  static void Function(String rideId)? onCarArrived;
  static void Function(String rideId)? onCarStarted;
  static void Function(String rideId)? onCarCompleted;

  /// The car's Go Online / Go Offline went through: HomeScreen follows.
  static void Function(bool online)? onCarOnlineChanged;

  // True while a car Arrived / Start / Complete is out, so a second tap on a
  // laggy head unit is dropped instead of stacking another request (a second
  // /start would ask for the pickup PIN twice).
  bool _advancing = false;

  AuthController get _auth => Get.find<AuthController>();
  BookingController get _booking => Get.find<BookingController>();
  EarningController? get _earnings => Get.isRegistered<EarningController>()
      ? Get.find<EarningController>()
      : null;

  Timer? _debounce;
  late final CarActions actions = CarActions(
    emailOk: () async =>
        _auth.emailVerified.value ||
        !await GoOnlineEmailPolicy.I.emailRequired() ||
        await _auth.checkEmailVerification(),
    hasVehicle: () => !_auth.needsVehicleForOnline,
    approved: () => _auth.ensureApprovedForOnline(),
    openDuty: () async {
      // The duty call refuses without a position: get one fix first, as the
      // phone's Go Online does.
      if (MapCacheService().cachedLocation == null &&
          Get.isRegistered<LocationController>()) {
        await Get.find<LocationController>().refreshLocation();
      }
      final loc = MapCacheService().cachedLocation;
      return openDuty(loc?.latitude, loc?.longitude);
    },
    markOnline: () async {
      HosApi.startHeartbeat(
        () => MapCacheService().cachedLocation?.latitude,
        () => MapCacheService().cachedLocation?.longitude,
      );
      await _auth.setOnlineStatus(true);
      _booking.startAutoAssignPolling();
      onCarOnlineChanged?.call(true);
    },
    currentBooking: () => _booking.currentBooking,
    accept: (id) => _booking.acceptAvailableRide(id),
    decline: (id) => _booking.declineRide(id),
    isOnline: () => _auth.isOnline.value,
    resumePolling: () => _booking.startAutoAssignPolling(),
    stopRequestSound: RidenSnackbar.stopRideRequestSound,
    onAccepted: (b) => onCarAccepted?.call(b),
    onDeclined: (id) => onCarDeclined?.call(id),
  );

  @override
  void onInit() {
    super.onInit();
    _channel.setMethodCallHandler(_onNativeCall);
    // Re-push whenever the driver's online flag or the current booking moves.
    ever(_auth.isOnline, (_) => _push());
    ever(_booking.rxCurrentBooking, (_) => _push());
    ever(_booking.lastCompletion, (_) => _push());
    // The phone passing a risk challenge unlocks the car's Accept.
    ever(OfferRiskGate.verified, (_) => _push());
    // The SOS row follows the phone's SOS (countdown, sending, alerted).
    DriverSos.I.addListener(_push);
    // The car map follows the driver (throttled: see locationWorthPushing).
    MapCacheService().addListener(_onDriverMoved);
    _push();
  }

  (double, double)? _lastPushedFix;
  DateTime _lastFixPushAt = DateTime.fromMillisecondsSinceEpoch(0);

  void _onDriverMoved() {
    final loc = MapCacheService().cachedLocation;
    if (loc == null) return;
    final now = (loc.latitude, loc.longitude);
    if (!locationWorthPushing(
      last: _lastPushedFix,
      now: now,
      sinceLast: DateTime.now().difference(_lastFixPushAt),
    )) {
      return;
    }
    _push();
  }

  @override
  void onReady() {
    super.onReady();
    // EarningController is registered right after this service.
    final e = _earnings;
    if (e != null) {
      ever(e.todayEarning, (_) => _push());
      ever(e.currency, (_) => _push());
    }
    _push();
  }

  Future<dynamic> _onNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'refresh':
        // A car screen connected: fresh today's figure for the idle screen.
        final e = _earnings;
        if (e != null && _auth.token.value.isNotEmpty) {
          unawaited(e.fetchEarnings());
        }
        _push();
        return true;
      case 'goOnline':
        final r = await actions.goOnline();
        // Sent now, not debounced: the car reads the refusal reason
        // ('notice') as soon as this call returns false.
        _debounce?.cancel();
        await _pushNow();
        return r == CarActionResult.done;
      case 'goOffline':
        actions.offlineNotice = '';
        actions.actionNotice = '';
        // Same as the phone's Go Offline: the online flag and the duty
        // session only. The vehicle's own active flag is left alone (it used
        // to be PATCHed inactive here, a switch the phone never touches).
        await _auth.setOnlineStatus(false);
        _booking.stopAutoAssignPolling();
        unawaited(HosApi.endDuty());
        onCarOnlineChanged?.call(false);
        _push();
        return true;
      case 'acceptRide':
        final r = await actions.acceptOffer();
        _push();
        return r == CarActionResult.done;
      case 'declineRide':
        final r = await actions.declineOffer();
        _push();
        return r == CarActionResult.done;
      case 'cancelRide':
        // Reply: null on success, else the reason it failed (shown on the
        // car), so a refused cancel is never dismissed as if it worked.
        actions.actionNotice = '';
        final b = _booking.currentBooking;
        if (b == null) return 'No active ride to cancel.';
        final id = b.stringId ?? b.id.toString();
        if (!canCancelFor(_statusOf(b))) {
          return "A started trip can't be cancelled. Use End trip early.";
        }
        final err = await _booking.cancelRide(id, reasonArg(call.arguments));
        // cancelRide can clear the ride on a "not your ride" refusal; the
        // phone leaves the ride screen either way then.
        if (err == null || _booking.currentBooking == null) {
          onCarCancelled?.call(id);
        }
        final failure =
            err == null ? null : (err.isEmpty ? 'Could not cancel the ride.' : err);
        // Also on the screen's title, in case the car drops the alert.
        actions.actionNotice = failure ?? '';
        _push();
        return failure;
      case 'endTripEarly':
        // Same null = success / String = failure reply as cancelRide.
        // endRideEarly only reports a bool (its own message goes to a phone
        // snackbar), so the car gets a generic line.
        actions.actionNotice = '';
        final b = _booking.currentBooking;
        if (b == null) return 'No active ride to end.';
        final id = b.stringId ?? b.id.toString();
        if (!canEndEarlyFor(_statusOf(b))) {
          return 'The trip has not started yet. Cancel the ride instead.';
        }
        final ok = await _booking.endRideEarly(id, reasonArg(call.arguments));
        if (ok) onCarEndedEarly?.call(id);
        const failure = 'Could not end the trip. Check your phone.';
        actions.actionNotice = ok ? '' : failure;
        _push();
        return ok ? null : failure;
      case 'sendSos':
        return onCarSos(DriverSos.I);
      case 'navigate':
        final b = _booking.currentBooking;
        if (b == null) return null;
        final t = Get.isRegistered<TrackingService>()
            ? Get.find<TrackingService>().currentTarget
            : null;
        return navTargetFor(
          b,
          _statusOf(b),
          tracked: t == null
              ? null
              : (t.point.latitude, t.point.longitude, t.label),
        );
      case 'doneTrip':
        _booking.lastCompletion.value = null;
        _push();
        return true;
      case 'advanceRide':
        // A duplicate tap while one is out is dropped without touching the
        // screen's notice: the first tap's result is what the car shows.
        if (_advancing) return false;
        actions.actionNotice = '';
        final b = _booking.currentBooking;
        if (b == null) return false;
        _advancing = true;
        try {
          return await _advanceRide(b);
        } finally {
          _advancing = false;
        }
    }
    return null;
  }

  Future<bool> _advanceRide(BookingModel b) async {
    final id = b.stringId ?? b.id.toString();
    bool ok = false;
    // Real RideStatus values (see BookingModel) — the legacy /bookings
    // spellings are kept alongside them. Anything else does nothing:
    // defaulting to "complete" here meant one tap on a freshly assigned
    // ride ended the trip instead of marking arrival.
    switch (_statusOf(b)) {
      case 'driver_assigned':
      case 'accepted': // legacy
        ok = await _booking.arrivedRide(id);
        if (ok) {
          _setOverride(id, 'driver_arrived');
          _markWaiting(id);
          onCarArrived?.call(id);
        }
        break;
      case 'driver_arrived':
      case 'arrived': // legacy
        // A market with the pickup PIN asks for it on the phone.
        // Never a question on a moving car's screen: no trip check prompt.
        ok = await _booking.startRide(id, canAsk: false);
        if (ok) {
          _setOverride(id, 'started');
          _afterCarStart(id);
        }
        break;
      case 'started':
      case 'ongoing': // legacy
      case 'active': // legacy
        ok = await _booking.completeRideFastApi(id, canAsk: false);
        if (ok) {
          _setOverride(id, 'completed');
          _afterCarComplete(id);
        }
        break;
      default:
        ok = false;
    }
    if (!ok) actions.actionNotice = 'Check your phone';
    _push();
    return ok;
  }

  /// The phone's Start Ride tail: leave the pickup leg for the drop-off.
  /// HomeScreen does it (with its own screen state) when mounted.
  void _afterCarStart(String id) {
    if (onCarStarted != null) return onCarStarted!(id);
    if (!Get.isRegistered<TrackingService>()) return;
    unawaited(Get.find<TrackingService>().startDropoff().catchError(
        (Object e) => debugPrint('Car start: drop-off route failed: $e')));
  }

  /// The phone's Drop Off Complete tail: stop tracking, clear the finished
  /// ride and resume polling. The summary stays on the car through
  /// `lastCompletion`. HomeScreen does it (and shows its rating) when mounted.
  void _afterCarComplete(String id) {
    if (onCarCompleted != null) return onCarCompleted!(id);
    if (Get.isRegistered<TrackingService>()) {
      Get.find<TrackingService>().stopTracking();
    }
    _booking.clearCompletedRideState();
    if (_auth.isOnline.value) _booking.startAutoAssignPolling();
  }

  /// "Emergency — alert Riden" in the car. A tap starts the same 3 s
  /// countdown as the phone (tap again to cancel), always silent: nothing
  /// dials from the car screen. Once Riden has it, more taps do nothing.
  @visibleForTesting
  static bool onCarSos(DriverSos sos, {SosSource? source}) {
    switch (sos.phase) {
      case SosPhase.countdown:
        sos.cancelCountdown();
        return true;
      case SosPhase.closed:
        sos.dismiss();
        sos.begin(source: source ?? DriverSos.carSource, silent: true);
        return true;
      case SosPhase.idle:
        sos.begin(source: source ?? DriverSos.carSource, silent: true);
        return true;
      default:
        return true;
    }
  }

  /// The car's SOS row for [phase]: its title and the line under it.
  static Map<String, dynamic> carSosRow({
    required SosPhase phase,
    int countdownLeft = 0,
    String closedMessage = '',
  }) {
    String title = 'Emergency — alert Riden';
    String detail = "Silent alert to Riden's safety team. No call is placed.";
    switch (phase) {
      case SosPhase.idle:
        break;
      case SosPhase.countdown:
        title = 'Alerting Riden in $countdownLeft…';
        detail = 'Tap again to cancel';
        break;
      case SosPhase.sending:
        title = 'Emergency — Sending…';
        detail = 'Telling Riden where you are';
        break;
      case SosPhase.retrying:
        title = 'Emergency — Not sent, retrying';
        detail = 'Check your signal. Your phone keeps trying.';
        break;
      case SosPhase.alerted:
      case SosPhase.legacyAlerted:
        title = 'Riden alerted';
        detail = 'The safety team can see where you are';
        break;
      case SosPhase.acknowledged:
        title = 'Riden alerted';
        detail = 'A Riden safety agent is on it';
        break;
      case SosPhase.closed:
        detail = closedMessage.isEmpty ? 'Alert closed' : closedMessage;
        break;
    }
    return <String, dynamic>{
      'sosTitle': title,
      'sosDetail': detail,
      'sosActive': phase != SosPhase.idle && phase != SosPhase.closed,
    };
  }

  /// The car's duty step of Go Online: null when the server opened the duty
  /// session, else the one short line the status row shows (the vehicle
  /// gate, HOS rest, no GPS, network). The phone shows the full reason.
  static Future<String?> openDuty(double? lat, double? lng) async =>
      (await HosApi.goOnline(lat, lng))?.carNotice;

  /// Which screen [booking] in [status] puts on the car. A pending offer
  /// beats everything; with no live ride, an unacknowledged [completion]
  /// shows the trip-complete screen, else idle.
  static CarPhase phaseFor(
    BookingModel? booking,
    String status, {
    RideCompletion? completion,
  }) {
    final b = booking;
    if (b != null) {
      final active = BookingModel.activeStatuses.contains(status) ||
          status == 'arrived'; // legacy
      final finished = BookingModel.finishedStatuses.contains(status);
      if (!active && !finished) return CarPhase.offer;
      if (active) {
        switch (status) {
          case 'driver_arrived':
          case 'arrived': // legacy
            return CarPhase.waiting;
          case 'started':
          case 'ongoing': // legacy
          case 'active': // legacy
            return CarPhase.inRide;
          default:
            return CarPhase.toPickup;
        }
      }
    }
    return completion != null ? CarPhase.complete : CarPhase.idle;
  }

  /// [amount] with [symbol] (the API's currency symbol), defaulting to the
  /// driver's market symbol (then the GPS guess) when the server hasn't said.
  static String carMoney(double amount, {String symbol = ''}) =>
      formatMoneyWith(amount, symbol.isEmpty ? moneySymbol(null) : symbol);

  /// The passenger's first name for the offer, '' when the offer carries no
  /// real name (offers usually don't before accept; the model then holds
  /// the placeholder "Passenger").
  static String firstNameOf(BookingModel b) {
    final name = b.passenger.name.trim();
    if (name.isEmpty || name.toLowerCase() == 'passenger') return '';
    return name.split(RegExp(r'\s+')).first;
  }

  /// "4.9" for a rated passenger, '' for none (0 = no rating yet).
  static String ratingOf(BookingModel b) {
    final r = b.passenger.rating;
    return r > 0 ? r.toStringAsFixed(1) : '';
  }

  /// The reason sent with a car cancel / end-early: the car's chosen
  /// reason, 'Other' when native sent none.
  @visibleForTesting
  static String reasonArg(Object? arguments) {
    final r = arguments is String ? arguments.trim() : '';
    return r.isEmpty ? 'Other' : r;
  }

  /// Driver-facing wording for a raw ride status — the car showed the wire
  /// value (e.g. "driver_assigned") verbatim.
  static String humanStatus(String status) {
    switch (status) {
      case 'driver_assigned':
      case 'accepted': // legacy
        return 'Driver assigned';
      case 'driver_arrived':
      case 'arrived': // legacy
        return 'Arrived at pickup';
      case 'started':
      case 'ongoing': // legacy
      case 'active': // legacy
        return 'Trip in progress';
      default:
        return status;
    }
  }

  /// Cancel only works server-side before the trip is started (see
  /// BookingController.cancelRide); once started, End Trip Early is the
  /// only way to stop it.
  static bool canCancelFor(String status) {
    switch (status) {
      case 'driver_assigned':
      case 'accepted': // legacy
      case 'driver_arrived':
      case 'arrived': // legacy
        return true;
      default:
        return false;
    }
  }

  static bool canEndEarlyFor(String status) {
    switch (status) {
      case 'started':
      case 'ongoing': // legacy
      case 'active': // legacy
        return true;
      default:
        return false;
    }
  }

  /// The car's big action for an active ride.
  static String primaryActionFor(CarPhase phase) => switch (phase) {
        CarPhase.toPickup => 'Arrived',
        CarPhase.waiting => 'Start Ride',
        CarPhase.inRide => 'Complete Ride',
        _ => '',
      };

  /// Where "Navigate" sends the driver's nav app: the tracked target when
  /// the phone has one (curb point, next stop), else the pickup before the
  /// trip starts and the drop-off after. Null without usable coordinates.
  static Map<String, dynamic>? navTargetFor(
    BookingModel b,
    String status, {
    (double, double, String)? tracked,
  }) {
    final phase = phaseFor(b, status);
    if (phase != CarPhase.toPickup &&
        phase != CarPhase.waiting &&
        phase != CarPhase.inRide) {
      return null;
    }
    if (tracked != null && (tracked.$1 != 0 || tracked.$2 != 0)) {
      return {'lat': tracked.$1, 'lng': tracked.$2, 'label': tracked.$3};
    }
    final toPickup = phase != CarPhase.inRide;
    final lat = toPickup ? b.pickupLat : b.dropoffLat;
    final lng = toPickup ? b.pickupLng : b.dropoffLng;
    if (lat == 0 && lng == 0) return null;
    return {'lat': lat, 'lng': lng, 'label': toPickup ? 'pickup' : 'drop-off'};
  }

  /// The `state` map pushed to the car. [notice] only shows while offline.
  /// Money on every screen is the driver's own: the net estimate, today's
  /// net, or the settled net + tip. Never the rider's fare (Amendment 3).
  static Map<String, dynamic> carState({
    required bool online,
    required BookingModel? booking,
    required String status,
    String notice = '',
    String actionNotice = '',
    String todayEarning = '',
    RideCompletion? completion,
    int waitingSinceMs = 0,
    int offerDeadlineMs = 0,
    double? driverLat,
    double? driverLng,
  }) {
    final b = booking;
    final st = b == null ? '' : status;
    final phase = phaseFor(b, st, completion: completion);
    // Classify with BookingModel's own sets rather than inline strings: the
    // old list missed driver_assigned/driver_arrived (so a live ride never
    // showed in the car), and treating "anything not completed" as pending
    // offered cancelled/ended_early/expired rides as acceptable requests.
    final pending = phase == CarPhase.offer;
    final active = phase == CarPhase.toPickup ||
        phase == CarPhase.waiting ||
        phase == CarPhase.inRide;
    final c = phase == CarPhase.complete ? completion : null;
    final sym = EarningController.currencySymbol(c?.currency);
    final tip = c?.tip ?? 0;
    return <String, dynamic>{
      'phase': carPhaseKeys[phase],
      'online': online,
      'notice': online ? '' : notice,
      'actionNotice': actionNotice,
      'todayEarning': phase == CarPhase.idle ? todayEarning : '',
      // ── offer ──
      'hasRequest': pending,
      'passengerName': pending ? firstNameOf(b!) : '',
      'passengerRating': pending ? ratingOf(b!) : '',
      'pickupTitle': pending ? b!.pickupTitle : '',
      // The pickup address on its own line of the car's request card.
      'pickupAddress': pending ? b!.pickupAddress : '',
      // The drop-off row on the car's request (its pin: dropLat/dropLng).
      'dropAddress': pending ? b!.destinationAddress : '',
      'tripLine': pending ? tripLineOf(b!) : '',
      // When the offer closes (epoch ms) for the car's countdown; 0 = none.
      'offerDeadlineMs': pending ? offerDeadlineMs : 0,
      'pickupDistance': pending ? b!.pickupDistance : '',
      'pickupEta': pending && b!.driverOffer?.driverToPickupDurationMin != null
          ? b.pickupEtaLabel
          : '',
      'requestPhoneCheck': pending && OfferRiskGate.needsChallenge(b!),
      // Same amount as the phone's offer card: the driver's net estimate,
      // "—" when none. Never the rider's fare (Amendment 3).
      'requestTitle': pending ? '${b!.offerAmountLabel} · ${b.pickupTitle}' : '',
      // A ride booked ahead leads with its pickup time; on-demand
      // offers are unchanged.
      'requestSubtitle': pending
          ? '${b!.scheduledOfferBadge == null ? '' : '${b.scheduledOfferBadge} · '}'
              '${b.pickupAddress} → ${b.destinationAddress}'
          : '',
      // ── active ride ──
      'hasActive': active,
      'address': !active
          ? ''
          : phase == CarPhase.inRide
              ? b!.destinationAddress
              : b!.pickupAddress,
      'addressLabel': !active
          ? ''
          : phase == CarPhase.inRide
              ? 'Drop-off'
              : 'Pickup',
      'primaryAction': primaryActionFor(phase),
      'waitingSinceMs': phase == CarPhase.waiting ? waitingSinceMs : 0,
      'canNavigate': phase == CarPhase.toPickup || phase == CarPhase.inRide,
      'activeTitle': active ? '${b!.pickupTitle} → ${b.destinationTitle}' : '',
      'activeSubtitle': active
          ? humanStatus(st) +
              (b!.estimateLabel != null
                  ? ' · Est. earnings ${b.estimateLabel}'
                  : '') +
              // Until pickup, a ride booked ahead says when the rider
              // expects the car.
              (phase != CarPhase.inRide && b.scheduledPickupLine != null
                  ? ' · ${b.scheduledPickupLine}'
                  : '')
          : '',
      // The driver's own amount for the screen on show (net estimate while
      // live), for the car templates; '' with nothing to show.
      'earning': pending
          ? b!.offerAmountLabel
          : active
              ? b!.activeEarningLabel
              : '',
      'nextAction': active ? nextActionFor(st) : '',
      // ── trip complete ──
      'completedNet': c == null ? '' : carMoney(c.net, symbol: sym),
      'completedTip': c == null || tip <= 0 ? '' : carMoney(tip, symbol: sym),
      'status': st,
      'canCancel': active && canCancelFor(st),
      'canEndEarly': active && canEndEarlyFor(st),
      // ── live map (CarPlay map with pins) ──
      ...mapPinsFor(b, phase, driverLat: driverLat, driverLng: driverLng),
    };
  }

  /// The car map's pins: the driver ("You", 0/0 when no fix yet) and the
  /// ride's point for this phase — the pickup until the trip starts, then
  /// the drop-off; 0/0 with no ride or no usable coordinates.
  static Map<String, dynamic> mapPinsFor(
    BookingModel? b,
    CarPhase phase, {
    double? driverLat,
    double? driverLng,
  }) {
    final hasDriver = driverLat != null &&
        driverLng != null &&
        (driverLat != 0 || driverLng != 0);
    double tLat = 0, tLng = 0;
    String tLabel = '';
    if (b != null &&
        (phase == CarPhase.offer ||
            phase == CarPhase.toPickup ||
            phase == CarPhase.waiting)) {
      tLat = b.pickupLat;
      tLng = b.pickupLng;
      tLabel = 'Pickup';
    } else if (b != null && phase == CarPhase.inRide) {
      tLat = b.dropoffLat;
      tLng = b.dropoffLng;
      tLabel = 'Drop-off';
    }
    if (tLat == 0 && tLng == 0) tLabel = '';
    // On a request the drop-off is shown too, so the map frames the whole
    // trip (CarPlay can't draw the route line itself).
    final showDrop = b != null &&
        phase == CarPhase.offer &&
        (b.dropoffLat != 0 || b.dropoffLng != 0);
    return {
      'dropLat': showDrop ? b.dropoffLat : 0.0,
      'dropLng': showDrop ? b.dropoffLng : 0.0,
      'driverLat': hasDriver ? driverLat : 0.0,
      'driverLng': hasDriver ? driverLng : 0.0,
      'targetLat': tLabel.isEmpty ? 0.0 : tLat,
      'targetLng': tLabel.isEmpty ? 0.0 : tLng,
      'targetLabel': tLabel,
    };
  }

  /// "6.4 km · 14 min trip" for the request's drop-off row; parts the
  /// server didn't send (shown as 0) are left out, '' with neither.
  @visibleForTesting
  static String tripLineOf(BookingModel b) {
    bool known(String v) =>
        v.isNotEmpty && double.tryParse(v.split(' ').first) != 0;
    final parts = [
      b.offerDistanceLine.replaceAll(' trip', '').trim(),
      b.offerTimeLine.replaceAll(' trip', '').trim(),
    ].where(known).toList();
    return parts.isEmpty ? '' : '${parts.join(' · ')} trip';
  }

  /// Re-push for a moved driver only when the car map would show it: at
  /// least [minMetres] since the last pushed fix, or any move after
  /// [maxAge] — never more often than [minGap].
  @visibleForTesting
  static bool locationWorthPushing({
    required (double, double)? last,
    required (double, double) now,
    required Duration sinceLast,
    double minMetres = 25,
    Duration minGap = const Duration(seconds: 3),
    Duration maxAge = const Duration(seconds: 15),
  }) {
    if (last == null) return true;
    if (sinceLast < minGap) return false;
    final d = _metres(last.$1, last.$2, now.$1, now.$2);
    return d >= minMetres || (sinceLast >= maxAge && d >= 3);
  }

  static double _metres(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371000.0;
    final p1 = lat1 * math.pi / 180, p2 = lat2 * math.pi / 180;
    final dp = p2 - p1, dl = (lng2 - lng1) * math.pi / 180;
    final a = math.sin(dp / 2) * math.sin(dp / 2) +
        math.cos(p1) * math.cos(p2) * math.sin(dl / 2) * math.sin(dl / 2);
    return 2 * r * math.asin(math.min(1.0, math.sqrt(a)));
  }

  // BookingModel.status is immutable and the poller refreshes it with a lag,
  // so remember our own last successful transition per ride for instant car UI.
  String? _overrideStatus;
  String? _overrideForId;

  // When the driver reached the pickup of the ride in [_waitingForId], for
  // the waiting screen's timer. Set by the car's Arrived, or the first time
  // the car sees the ride arrived (an Arrived tapped on the phone).
  String? _waitingForId;

  // The offer on the car's countdown: the server's window (`ride_offer`
  // frame) when there is one, else the phone's default 10 s from when the
  // car first saw it — fixed per ride so re-pushes don't restart it.
  String? _offerId;
  int _offerDeadline = 0;

  int _offerDeadlineMs(String? rideId) {
    if (rideId == null) {
      _offerId = null;
      _offerDeadline = 0;
      return 0;
    }
    final server = _booking.offerWindows.openWindowFor(rideId);
    if (server != null) {
      _offerId = rideId;
      _offerDeadline = server.deadline.millisecondsSinceEpoch;
    } else if (_offerId != rideId) {
      _offerId = rideId;
      _offerDeadline = DateTime.now()
          .add(OfferWindows.defaultWindow)
          .millisecondsSinceEpoch;
    }
    return _offerDeadline;
  }
  int _waitingSinceMs = 0;

  void _setOverride(String id, String status) {
    _overrideForId = id;
    _overrideStatus = status;
  }

  void _markWaiting(String id) {
    _waitingForId = id;
    _waitingSinceMs = DateTime.now().millisecondsSinceEpoch;
  }

  String _statusOf(BookingModel b) {
    final id = b.stringId ?? b.id.toString();
    final override = _overrideStatus;
    if (_overrideForId != id || override == null) return b.status;
    return preferredStatus(override: override, server: b.status);
  }

  /// Ride order: requested < driver_assigned < driver_arrived < started <
  /// terminal. Unknown statuses rank as requested.
  static int _rank(String status) {
    if (BookingModel.finishedStatuses.contains(status) ||
        status == 'canceled') {
      return 4;
    }
    switch (status) {
      case 'driver_assigned':
      case 'accepted': // legacy
        return 1;
      case 'driver_arrived':
      case 'arrived': // legacy
        return 2;
      case 'started':
      case 'ongoing': // legacy
      case 'active': // legacy
        return 3;
      default:
        return 0;
    }
  }

  /// The status the car shows: the car's own last transition only while the
  /// poller hasn't caught up (it is at least as far along as the server's);
  /// once the server reports the same or a later step, the server wins, and
  /// a terminal server status (completed, cancelled, …) always wins.
  @visibleForTesting
  static String preferredStatus({
    required String override,
    required String server,
  }) {
    final s = _rank(server);
    if (s >= 4) return server;
    return _rank(override) > s ? override : server;
  }

  /// Human next-step for the active ride, mirroring the phone UI's flow.
  /// Static so the mapping can be pinned by tests without a GetX container.
  static String nextActionFor(String status) {
    switch (status) {
      case 'driver_assigned':
      case 'accepted': // legacy
        return 'Arrived at pickup';
      case 'driver_arrived':
      case 'arrived': // legacy
        return 'Start trip';
      case 'started':
      case 'ongoing': // legacy
      case 'active': // legacy
        return 'Complete trip';
      default:
        return '';
    }
  }

  /// Coalesces bursts into one push at most 150 ms after the first request.
  /// A pending push is left alone rather than restarted: MapCacheService
  /// notifies on every 50 ms car-glide tick, so restarting the timer here
  /// meant the push never fired while the car was moving (no position, no
  /// offer, no status on CarPlay / Android Auto). [_pushNow] reads the
  /// current state, so requests that arrive while one is pending are
  /// covered by it.
  void _push() {
    if (_debounce?.isActive ?? false) return;
    _debounce = Timer(const Duration(milliseconds: 150), _pushNow);
  }

  Future<void> _pushNow() async {
    final BookingModel? b = _booking.currentBooking;
    final status = b == null ? '' : _statusOf(b);
    final completion = _booking.lastCompletion.value;
    if (b != null && phaseFor(b, status) == CarPhase.waiting) {
      final id = b.stringId ?? b.id.toString();
      if (_waitingForId != id) _markWaiting(id);
    }
    final offerDeadlineMs = b != null && phaseFor(b, status) == CarPhase.offer
        ? _offerDeadlineMs(b.stringId ?? b.id.toString())
        : _offerDeadlineMs(null);
    final e = _earnings;
    final sos = DriverSos.I;
    final state = carState(
      online: _auth.isOnline.value,
      booking: b,
      status: status,
      notice: actions.offlineNotice,
      actionNotice: actions.actionNotice,
      todayEarning: e == null
          ? ''
          : carMoney(e.todayEarning.value, symbol: e.currency.value),
      completion: completion,
      waitingSinceMs: _waitingSinceMs,
      offerDeadlineMs: offerDeadlineMs,
      driverLat: MapCacheService().cachedLocation?.latitude,
      driverLng: MapCacheService().cachedLocation?.longitude,
    )..addAll(carSosRow(
        phase: sos.phase,
        countdownLeft: sos.countdownLeft,
        closedMessage: sos.phase == SosPhase.closed ? sos.statusLine : '',
      ));
    final fix = MapCacheService().cachedLocation;
    if (fix != null) {
      _lastPushedFix = (fix.latitude, fix.longitude);
      _lastFixPushAt = DateTime.now();
    }
    try {
      await _channel.invokeMethod('state', state);
    } on MissingPluginException {
      // No car surface connected on this platform build — fine.
    } on PlatformException {
      // Car session not active; ignore.
    }
  }

  @override
  void onClose() {
    DriverSos.I.removeListener(_push);
    MapCacheService().removeListener(_onDriverMoved);
    _debounce?.cancel();
    super.onClose();
  }
}
