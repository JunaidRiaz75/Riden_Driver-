import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/services/mapbox_web_service.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/chat/call_service.dart';
import 'package:riden_driver_app/chat/chat_service.dart';
import 'package:riden_driver_app/chat/incoming_call_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/earning_controller.dart';
import 'package:riden_driver_app/controllers/location_controller.dart';
import 'package:riden_driver_app/controllers/notification_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/driver_sos.dart';
import 'package:riden_driver_app/models/go_online_refusal.dart';
import 'package:riden_driver_app/models/no_show.dart';
import 'package:riden_driver_app/models/offer_window.dart';
import 'package:riden_driver_app/models/passenger_ride_prefs.dart';
import 'package:riden_driver_app/models/ride_completion.dart';
import 'package:riden_driver_app/models/ride_ending.dart';
import 'package:riden_driver_app/models/ride_swap.dart';
import 'package:riden_driver_app/models/dropoff_spot.dart';
import 'package:riden_driver_app/models/pickup_spot.dart';
import 'package:riden_driver_app/models/scheduled_pickup.dart';
import 'package:riden_driver_app/models/route_change_event.dart';
import 'package:riden_driver_app/models/route_change_notice.dart';
import 'package:riden_driver_app/models/waiting_fee_notice.dart';
import 'package:riden_driver_app/services/arsb_telemetry_policy.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/services/arsb_ws_service.dart';
import 'package:riden_driver_app/services/arsb_card_queue.dart';
import 'package:riden_driver_app/services/auto_arrive.dart';
import 'package:riden_driver_app/services/drive_report_service.dart';
import 'package:riden_driver_app/services/driver_activation_service.dart';
import 'package:riden_driver_app/services/activity_dropoff_override_store.dart';
import 'package:riden_driver_app/services/driver_sos_api.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';
import 'package:riden_driver_app/services/offline_action_queue.dart';
import 'package:riden_driver_app/services/connection_monitor.dart';
import 'package:riden_driver_app/services/offline_layer.dart';
import 'package:riden_driver_app/services/road_routes.dart';
import 'package:riden_driver_app/services/ride_offer_inbox.dart';
import 'package:riden_driver_app/services/driver_cards_feed.dart';
import 'package:riden_driver_app/services/ride_swap_api.dart';
import 'package:riden_driver_app/services/swap_offer_push.dart';
import 'package:riden_driver_app/services/route_change_inbox.dart';
import 'package:riden_driver_app/services/stop_progress_api.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:riden_driver_app/services/tts_service.dart';
import 'package:riden_driver_app/utils/api_error.dart';
import 'package:riden_driver_app/models/trip_check.dart';
import 'package:riden_driver_app/services/hos_api.dart' show HosCodes;
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/utils/map_markers.dart';
import 'package:riden_driver_app/utils/money_format.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/route_gradient.dart';
import 'package:riden_driver_app/widgets/pickup_pin_dialog.dart';
import 'package:riden_driver_app/widgets/trip_check_dialog.dart';
import 'package:riden_driver_app/widgets/ride_swap_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

/// True for the accept 409s that can clear on their own
/// (driver_passenger_api ride_routes.py accept_ride): another driver's
/// targeted offer is live, the rider's payment isn't authorized yet, or this
/// driver still has a ride open. Those must not trigger /decline.
bool isTransientAcceptRefusal(String message) {
  final m = message.toLowerCase();
  return m.contains('offered to another driver') ||
      (m.contains('payment') && m.contains('authori')) ||
      m.contains('finish or cancel your current ride');
}

/// What a wrong-PIN Start does after the "This rider booked another car"
/// dialog: the driver took the other trip, went Back to the PIN dialog, or
/// the take failed.
enum _SwapStep { taken, back, failed }

/// The ride on screen is further along on the server than on this phone:
/// [status] is 'driver_arrived' or 'started'. See
/// [BookingController.rideStatusAhead].
typedef RideStatusAhead = ({String rideId, String status});

class BookingController extends GetxController {
  final _currentBooking = Rxn<BookingModel>();
  String? _pickupLocationOverrideRideId;
  String? _destinationLocationOverrideRideId;

  /// Offer windows from `ride_offer` socket frames (`offer_expires_at` /
  /// `offer_timeout_seconds`); the request card counts down to them.
  final OfferWindows offerWindows = OfferWindows();

  /// The ride this driver just finished (complete or end early): net earning
  /// + tip only. The car's "Trip complete" screen reads it.
  final Rxn<RideCompletion> lastCompletion = Rxn<RideCompletion>();
  final _bookingHistory = <BookingModel>[].obs;
  final _isLoading = false.obs;
  final _isAccepting = false.obs;
  Timer? _pollingTimer;
  Timer? _chatNotifyTimer;
  bool _chatNotifyInit = false;
  final Set<String> _seenRideChatMessageKeys = <String>{};
  String? _chatRideId;
  ChatService? _chatService;
  bool _chatPollInFlight = false;
  Timer? _callListenerTimer;
  String? _shownCallId;
  final Set<String> _countedMissedIncomingCallIds = <String>{};
  Timer? _cancellationWatcherTimer;

  /// The ride the cancellation watcher above was started for.
  String? _watchedRideId;
  Timer? _supportNotifyTimer;
  bool _supportNotifyInit = false;
  final Set<String> _seenSupportMessageKeys = <String>{};
  Timer? _documentRequestTimer;
  // In-memory only: re-alerting once after a restart is acceptable, and this
  // matches the other pollers here (none persist their "already seen" state).
  final Set<String> _seenDocumentRequestIds = <String>{};

  // Guards arrive/start/complete/end-early against a duplicate tap (or two
  // separate tap targets — e.g. the persistent bottom action button and the
  // active-ride sheet's own button — both bound to the same status change)
  // firing a second request while the first is still in flight. Keyed by the
  // request's own endpoint, which already encodes both the ride id and the
  // specific action. Without this, the second request lands after the first
  // already succeeded, the backend rejects it ("already accepted" / "cannot
  // change COMPLETED to COMPLETED"), and — worse — the resulting stale/racing
  // caller can read cleared ride state a moment after a completion, crashing
  // on effectiveBooking's null check.
  final Set<String> _inFlightRideActions = <String>{};

  /// SharedPreferences key holding the ride the driver currently has accepted,
  /// so a cancellation that happens while the app is closed can be detected on
  /// the next launch.
  static const String _activeRideKey = 'active_ride_id';

  /// The ride request currently on screen but NOT yet accepted. The
  /// cancellation watcher only covers accepted rides, so this is what lets us
  /// notice a passenger cancelling during the requesting phase.
  String? _pendingRequestRideId;
  String? _acceptedRideIdValue;

  /// Bumped every time the accepted ride changes (accept, reconcile,
  /// restore, end). An /available reply that started under an older epoch
  /// is stale: the accept landed (or the ride ended) while it was in flight.
  int _acceptEpoch = 0;
  String? get _acceptedRideId => _acceptedRideIdValue;
  set _acceptedRideId(String? id) {
    if (id != _acceptedRideIdValue) _acceptEpoch++;
    _acceptedRideIdValue = id;
  }

  /// Ride ids already status-checked after vanishing from /available, so a
  /// 2s poll can't fire the same check repeatedly.
  final Set<String> _vanishChecked = <String>{};

  /// Last status seen by the cancellation watcher, so the poll logs only
  /// transitions rather than a line every 5 seconds.
  String? _lastWatchedStatus;

  /// Set by the 5 s watcher when the server has the ride on screen at
  /// 'driver_arrived' or 'started' but this phone never got a success for
  /// that step: an Arrive/Start whose reply was lost (timeout, error toast)
  /// and that reached the server anyway. The screen kept offering the same
  /// button and the free wait kept counting while the trip was under way.
  /// HomeScreen moves its screen forward.
  final Rxn<RideStatusAhead> rideStatusAhead = Rxn<RideStatusAhead>();

  /// The status this phone's own last successful action produced, per ride
  /// (from [_expectedStatusAfterAction]), so the watcher only reports a
  /// status the phone did not reach itself.
  final Map<String, String> _confirmedStatus = <String, String>{};

  /// Human-readable reason the active ride ended, paired with
  /// [cancelledRideAlert] so the UI can say what actually happened.
  String? cancelledRideMessage;

  /// Title for [cancelledRideMessage] ("Ride Cancelled", "Marked as no-show").
  String? cancelledRideTitle;

  /// The server's `waiting_fee_started` notice for the ride at the pickup,
  /// or null. Display only — the amount is the server's, at /start.
  final Rxn<WaitingFeeNotice> waitingFeeNotice = Rxn<WaitingFeeNotice>();

  /// No-show button state for this session (hidden after a 404, countdown
  /// after a 409 too-early).
  final NoShowGate noShowGate = NoShowGate();

  /// Whether the arrived sheet's wait countdown is on screen (and for which
  /// ride) — the evidence the no-show call reports as `countdown_shown`.
  final WaitCountdownExposure waitCountdown = WaitCountdownExposure();

  // Unread passenger-message count for the active ride's chat badge (shown
  // on the floating/persistent chat icon). Cleared when the chat is opened.
  final RxInt unreadMessageCount = 0.obs;
  final RxString lastMessagePreview = ''.obs;

  /// Unanswered incoming passenger calls for the active ride, shown on the
  /// call action in the ride sheet and cleared when the driver opens it.
  final RxInt missedIncomingCallCount = 0.obs;

  // Unread admin/dispatch (Instant Support) message count for the badge on
  // the Support sheet's Instant Support button. Cleared when that chat opens.
  final RxInt unreadSupportCount = 0.obs;

  /// Fires (holding the cancelled ride's id) when the cancellation watcher
  /// detects the passenger cancelled an in-progress ride. HomeScreen listens
  /// for this to alert the driver and reset back to the online/idle state.
  final Rxn<String> cancelledRideAlert = Rxn<String>();

  List<dynamic> _currentAssignments = [];
  int _currentAssignmentIndex = 0;
  DateTime? _lastCycleTime;

  Rxn<BookingModel> get rxCurrentBooking => _currentBooking;
  BookingModel? get currentBooking => _currentBooking.value;
  List<BookingModel> get bookingHistory => _bookingHistory;
  bool get isLoading => _isLoading.value;
  bool get isAccepting => _isAccepting.value;

  // Callers that need ride details must only use this after a live booking
  // has been received from the API.
  BookingModel get effectiveBooking => _currentBooking.value!;

  Future<void> updateLivePickupLocation(double latitude, double longitude) =>
      _updateLiveRideLocation(latitude, longitude, isPickup: true);

  Future<void> updateLiveDestinationLocation(
    double latitude,
    double longitude,
  ) => _updateLiveRideLocation(latitude, longitude, isPickup: false);

  Future<void> recordCompletedActivityDropoff(
    BookingModel booking,
    LatLng destination,
  ) async {
    booking.updateDestinationLocation(
      latitude: destination.latitude,
      longitude: destination.longitude,
      title: 'Drop-off location',
      address:
          'Lat: ${destination.latitude.toStringAsFixed(5)}, '
          'Lng: ${destination.longitude.toStringAsFixed(5)}',
    );

    try {
      await ActivityDropoffOverrideStore.save(booking);
    } catch (error) {
      debugPrint('Could not save the actual drop-off for Activities: $error');
      return;
    }

    unawaited(_resolveCompletedActivityDropoffAddress(booking, destination));
  }

  Future<void> _resolveCompletedActivityDropoffAddress(
    BookingModel booking,
    LatLng destination,
  ) async {
    try {
      final result = await _reverseGeocode(
        destination.latitude,
        destination.longitude,
      );
      if (booking.dropoffLat != destination.latitude ||
          booking.dropoffLng != destination.longitude) {
        return;
      }
      booking.updateDestinationLocation(
        latitude: destination.latitude,
        longitude: destination.longitude,
        title: result['title']!,
        address: result['address']!,
      );
      await ActivityDropoffOverrideStore.save(booking);
    } catch (error) {
      debugPrint(
        'Could not resolve the actual Activities drop-off address: $error',
      );
    }
  }

  Future<void> _updateLiveRideLocation(
    double latitude,
    double longitude, {
    required bool isPickup,
  }) async {
    final booking = _currentBooking.value;
    if (booking == null) return;

    final rideId = _rideKey(booking);
    if (isPickup) {
      _pickupLocationOverrideRideId = rideId;
      booking.updatePickupLocation(
        latitude: latitude,
        longitude: longitude,
        title: 'Pickup location',
        address: 'Resolving address…',
      );
    } else {
      _destinationLocationOverrideRideId = rideId;
      booking.updateDestinationLocation(
        latitude: latitude,
        longitude: longitude,
        title: 'Drop-off location',
        address: 'Resolving address…',
      );
    }
    _currentBooking.refresh();

    final result = await _reverseGeocode(latitude, longitude);
    if (isPickup) {
      if (booking.pickupLat == latitude && booking.pickupLng == longitude) {
        booking.updatePickupLocation(
          latitude: latitude,
          longitude: longitude,
          title: result['title']!,
          address: result['address']!,
        );
      }
    } else if (booking.dropoffLat == latitude &&
        booking.dropoffLng == longitude) {
      booking.updateDestinationLocation(
        latitude: latitude,
        longitude: longitude,
        title: result['title']!,
        address: result['address']!,
      );
    }

    final current = _currentBooking.value;
    if (current != null && _rideKey(current) == rideId) {
      if (isPickup) {
        if (current.pickupLat == latitude && current.pickupLng == longitude) {
          current.updatePickupLocation(
            latitude: latitude,
            longitude: longitude,
            title: result['title']!,
            address: result['address']!,
          );
        }
      } else if (current.dropoffLat == latitude &&
          current.dropoffLng == longitude) {
        current.updateDestinationLocation(
          latitude: latitude,
          longitude: longitude,
          title: result['title']!,
          address: result['address']!,
        );
      }

      _currentBooking.refresh();
    }

    final point = LatLng(latitude, longitude);
    if (isPickup) {
      if (booking.pickupLat == latitude && booking.pickupLng == longitude) {
        final tracking = Get.isRegistered<TrackingService>()
            ? Get.find<TrackingService>()
            : null;
        if (tracking == null ||
            (tracking.currentPhase != 'EN_ROUTE_DROPOFF' &&
                tracking.currentPhase != 'IDLE')) {
          await MapCacheService().setPickupMarker(
            point,
            title: result['title'],
            address: result['address'],
          );
        }
      }
    } else if (booking.dropoffLat == latitude &&
        booking.dropoffLng == longitude) {
      MapCacheService().setDestinationMarker(
        point,
        title: result['title'],
        address: result['address'],
      );
    }
  }

  @override
  void onInit() {
    super.onInit();
    fetchBookingHistory();
    checkMissedCancellation();
    // Polling will be started manually by the UI when in 'moving' state
    startSupportChatNotifications();
    startDocumentRequestNotifications();
    // Phase 1 offline layer (P1_OFFLINE_QUEUE): a no-op while the flag is off.
    OfflineLayer.ensureStarted(onActionSent: _onReplayedAction);
    SwapOfferPush.I.onControllerReady();
  }

  /// Resolves a raw list entry's id the same way `BookingModel._firstId` does.
  /// `_pendingRequestRideId` comes from `BookingModel.stringId`, so anything
  /// looser here would fail to match on payloads keyed by `_id` or `ride_id`
  /// and report a ride still on offer as vanished.
  String? _rawRideId(dynamic item) {
    if (item is! Map) return null;
    for (final key in ['id', '_id', 'ride_id', 'booking_id']) {
      final v = item[key];
      if (v == null) continue;
      final str = v.toString().trim();
      if (str.isEmpty || str == '0' || str == 'null') continue;
      return str;
    }
    return null;
  }

  /// One-shot status read. Returns null when the ride can't be read (no token,
  /// network error, or the driver no longer has access to it).
  /// Reads the ride, preferring `GET /rides/{id}`.
  ///
  /// That endpoint is the only place the driver app ever asks for a ride by id,
  /// so if the backend scopes it to the passenger who owns the ride, it fails
  /// for drivers and cancellation detection never fires. The driver-scoped
  /// activities list is used as a fallback — the Activities sheet already reads
  /// it successfully, so it is known to be permitted.
  Future<Map<dynamic, dynamic>?> _fetchRide(String rideId) async {
    if (rideId.isEmpty) return null;
    final direct = await _fetchRideDetail(rideId);
    if (direct != null) return direct;
    return _fetchRideFromActivities(rideId);
  }

  /// GET /driver-rides/{id}/live — the driver-scoped snapshot. Returns the
  /// ride map with the passenger / vehicle / eta blocks folded in. (The
  /// previous GET /rides/{id} is passenger-only → 403 for drivers, so every
  /// 5 s watcher tick fell back to scanning the whole activities list.)
  Future<Map<dynamic, dynamic>?> _fetchRideDetail(
    String rideId, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    try {
      final token = Get.find<AuthController>().token.value;
      if (token.isEmpty) return null;
      final res = await authedGet(
        Uri.parse(ApiConstants.driverRideLiveEndpoint(rideId)),
        timeout: timeout,
      );
      if (res.statusCode != 200) {
        debugLog(
          '[ride-fetch] live $rideId -> HTTP ${res.statusCode} ${res.body}',
        );
        return null;
      }
      final data = json.decode(res.body);
      if (data is Map) {
        return BookingModel.normalizeLiveRidePayload(data);
      }
    } catch (e) {
      debugLog('[ride-fetch] live $rideId error: $e');
    }
    return null;
  }

  /// Fills the rider's name / phone / photo onto the current booking from
  /// the live snapshot — the accept and list responses carry no passenger
  /// object, so chat, calls and the waybill showed "Passenger" forever.
  Future<void> hydratePassenger(String rideId) async {
    final data = await _fetchRideDetail(rideId);
    final b = _currentBooking.value;
    if (b == null) return;
    _syncPassengerLocationFromRideData(rideId, data ?? const {});
    if (data == null) return;
    try {
      final p = BookingModel.displayPassengerJson(data);
      final photo = (p['passenger_photo_url'] ?? p['profile_picture'] ?? '')
          .toString();
      final abs = photo.startsWith('/')
          ? '${ApiConstants.baseUrl.replaceAll('/auth', '')}$photo'
          : photo;
      b.passenger = PassengerModel(
        b.passenger.id,
        (p['name'] ?? '').toString().trim().isEmpty
            ? b.passenger.name
            : p['name'].toString().trim(),
        b.passenger.email,
        (p['phone'] ?? b.passenger.phone ?? '').toString(),
        abs.isEmpty ? b.passenger.profilePicture : abs,
        (p['rating'] as num?)?.toDouble() ?? b.passenger.rating,
        p['_is_third_party'] == true,
      );
      _currentBooking.refresh();
    } catch (e) {
      debugLog('[ride-fetch] passenger hydrate failed: $e');
    }
  }

  void _syncPassengerLocationFromRideData(
    String rideId,
    Map<dynamic, dynamic> data,
  ) {
    final booking = _currentBooking.value;
    if (booking == null ||
        (booking.stringId ?? booking.id.toString()) != rideId) {
      return;
    }
    final coordinates = BookingModel.passengerCurrentCoordinates(data);
    if (coordinates == null) return;
    booking.passengerCurrentLat = coordinates.$1;
    booking.passengerCurrentLng = coordinates.$2;
    MapCacheService().setPassengerMarker(
      LatLng(coordinates.$1, coordinates.$2),
    );
    _currentBooking.refresh();
  }

  /// POST /driver-rides/{id}/cancel {reason} — tells the backend the driver
  /// is dropping the ride so the rider is re-matched (and any cancellation
  /// fee applied). Until now the cancel popups only reset local state and
  /// the ride stayed assigned to this driver server-side, with the rider
  /// stuck on "driver on the way". Returns the server's refusal text, or
  /// null on success.
  ///
  /// [reasonCode] goes next to `reason` when set: `UNSAFE_PICKUP` (the
  /// car could not stop safely at the pickup) is a no-fault cancel that the
  /// server leaves out of the driver's cancellation rate.
  Future<String?> cancelRide(
    String rideId,
    String reason, {
    String? reasonCode,
  }) async {
    final token = Get.find<AuthController>().token.value;
    if (token.isEmpty || rideId.isEmpty) return 'Not signed in';
    try {
      final res = await http
          .post(
            Uri.parse(ApiConstants.driverCancelRideEndpoint(rideId)),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: json.encode({
              'reason': reason,
              'reason_code': ?reasonCode,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        // 200 doesn't guarantee the ride was actually cancelled — the
        // backend can return success while putting the ride back to
        // "requested" (unassigned, re-matchable) instead of "cancelled".
        // Treating any 2xx as done cleared local state while the ride was
        // still live server-side, so the next poll picked the same ride
        // straight back up — "stuck in cancelling" from the driver's side.
        //
        // The one exception is the pre-pickup re-match: the backend hands
        // the ride back to matching and answers 200 with status "requested"
        // and driver_id cleared (or another driver). The ride is no longer
        // this driver's, so that is a successful cancel too.
        String? bodyStatus;
        var releasedToMatching = false;
        try {
          final body = json.decode(res.body);
          if (body is Map) {
            bodyStatus = body['status']?.toString();
            final me = Get.find<AuthController>().userId.value;
            final driverId = body['driver_id']?.toString() ?? '';
            releasedToMatching =
                bodyStatus == 'requested' ||
                (body.containsKey('driver_id') &&
                    (driverId.isEmpty || (me.isNotEmpty && driverId != me)));
          }
        } catch (_) {}
        if (bodyStatus != null &&
            !releasedToMatching &&
            !BookingModel.finishedStatuses.contains(bodyStatus)) {
          await _refreshAfterStateChange(rideId);
          return rideStateChangedMessage;
        }
        _forgetActiveRide();
        stopCancellationWatcher();
        stopCallListener();
        stopChatNotifications();
        waitingFeeNotice.value = null;
        try {
          ArsbTelemetryService.I.stop();
          ArsbWsService.I.disconnect();
        } catch (_) {}
        _currentBooking.value = null;
        return null;
      }
      final err = ApiError.rideAction(
        res.body,
        'Could not cancel this ride (HTTP ${res.statusCode}).',
      );
      // Lost a race (the passenger cancelled, or the trip moved on): re-read
      // the ride so the screen shows what actually happened.
      if (err.isRideStateChanged) {
        await _refreshAfterStateChange(rideId);
        return err.message;
      }
      if (res.statusCode == 403 &&
          err.message.trim().toLowerCase() == 'not your ride') {
        // The /cancel endpoint's own authorization check just said this
        // driver isn't assigned to this ride — that's already the server's
        // confirmation, so it's trusted directly rather than re-reading the
        // ride over GET: that endpoint can disagree (still report this
        // driver as driver_assigned) even right after /cancel refuses them,
        // which left the stale ride on screen in a "refreshing" loop that
        // never resolved. Scoped to this exact message only: any other 403
        // (a genuine authorization failure) still returns as a normal error
        // below rather than silently clearing a valid active ride. Guarded
        // on the id so a reply that lands after the driver has already
        // moved to a different ride can't clear the wrong one.
        final onScreen = _currentBooking.value;
        if (onScreen != null &&
            (onScreen.stringId ?? onScreen.id.toString()) == rideId) {
          _forgetActiveRide();
          stopCancellationWatcher();
          stopCallListener();
          stopChatNotifications();
          waitingFeeNotice.value = null;
          try {
            ArsbTelemetryService.I.stop();
            ArsbWsService.I.disconnect();
          } catch (_) {}
          _currentBooking.value = null;
        }
        return rideStateChangedMessage;
      }
      return err.message;
    } catch (e) {
      return 'Connection error. Please try again.';
    }
  }

  Future<Map<dynamic, dynamic>?> _fetchRideFromActivities(
    String rideId, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    try {
      final token = Get.find<AuthController>().token.value;
      if (token.isEmpty) return null;
      final res = await http
          .get(
            Uri.parse(
              '${ApiConstants.driverActivitiesEndpoint}?filter=all&page=1&limit=50',
            ),
            headers: {
              'Authorization': 'Bearer $token',
              'Accept': 'application/json',
            },
          )
          .timeout(timeout);
      if (res.statusCode != 200) {
        debugLog('[ride-fetch] activities -> HTTP ${res.statusCode}');
        return null;
      }
      final decoded = json.decode(res.body);
      final items = decoded is Map ? decoded['items'] : decoded;
      if (items is! List) return null;
      for (final item in items) {
        if (item is Map && _rawRideId(item) == rideId) {
          debugLog('[ride-fetch] activities $rideId status=${item['status']}');
          return item;
        }
      }
      debugLog(
        '[ride-fetch] activities $rideId not in ${items.length} entries',
      );
    } catch (e) {
      debugLog('[ride-fetch] activities $rideId error: $e');
    }
    return null;
  }

  Future<void> _rememberActiveRide(String rideId) async {
    if (rideId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_activeRideKey, rideId);
    } catch (_) {}
  }

  Future<void> _forgetActiveRide() async {
    ArsbTelemetryService.I.stop(); // supervision ends with the ride
    ArsbWsService.I.disconnect(); // ...and so does the voice check-in channel
    // Every call site here is a genuine "this ride is over" moment
    // (completed, cancelled, ended early, or a passenger-side cancellation
    // detected mid-ride) — clear the in-memory accepted-ride guard too, not
    // just the persisted breadcrumb, or fetchAvailableRides()'s
    // already-has-a-ride guard would stay stuck forever after anything
    // other than a normal completion.
    _acceptedRideId = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_activeRideKey);
    } catch (_) {}
  }

  /// A ride the driver had accepted can be cancelled while the app is closed.
  /// Nothing re-arms the cancellation watcher for it on relaunch — a cancelled
  /// ride stops coming back from /available — so without this the driver would
  /// simply never find out. Runs once at startup.
  Future<void> checkMissedCancellation() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rideId = prefs.getString(_activeRideKey);
      if (rideId == null || rideId.isEmpty) return;

      // AuthController restores its token from storage asynchronously, so at
      // this point it is usually still empty. Wait for it rather than skipping
      // the check outright.
      final authController = Get.find<AuthController>();
      for (var i = 0; i < 15 && authController.token.value.isEmpty; i++) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (authController.token.value.isEmpty) return;

      final data = await _fetchRide(rideId);
      if (data == null) return; // Unreadable — retry on the next launch.
      final status = data['status']?.toString() ?? '';

      final ending = RideEnding.detect(data);
      if (ending != null) {
        AppNotify.rideCancelled(
          rideId,
          '${ending.message} (while the app was closed)',
          title: ending.title,
        );
        await _forgetActiveRide();
      } else if (BookingModel.finishedStatuses.contains(status)) {
        await _forgetActiveRide();
      } else if (BookingModel.activeStatuses.contains(status)) {
        // The ride survived the restart and is still live. Nothing else re-arms
        // the watcher on this path (an accepted ride no longer comes back from
        // /available), so without this a cancellation AFTER the restart would
        // go unnoticed for the rest of the ride.
        startCancellationWatcher(rideId);
        startChatNotifications(rideId);
        startCallListener();
        // ARSB supervision died with the old process; only the accept /
        // start-ride handlers start it, and neither runs again for a ride
        // that is already underway. This also re-opens the voice check-in
        // channel (_startArsbTelemetry calls _startArsbVoice).
        _startArsbTelemetry(rideId);
      }
    } catch (_) {}
  }

  /// A request that was on screen has disappeared from /available. That can
  /// mean cancelled, taken by another driver, or expired — only a cancellation
  /// is worth telling the driver about, so confirm the status before saying
  /// anything.
  void _handleRequestVanished() {
    final rideId = _pendingRequestRideId;
    _pendingRequestRideId = null;
    if (rideId == null || rideId.isEmpty) return;
    if (!_vanishChecked.add(rideId)) return;
    if (_vanishChecked.length > 200) _vanishChecked.clear();

    _fetchRide(rideId).then((data) {
      if (data == null) return;
      final ending = RideEnding.detect(data);
      if (ending == null) return; // Taken by another driver, or expired.
      RidenSnackbar.playRideCancelledSound();
      final byPassenger = identical(ending, RideEnding.passengerCancelled);
      RidenSnackbar.error(
        title: ending.title,
        message: byPassenger
            ? 'The passenger cancelled this ride request.'
            : ending.message,
        playFeedback: false,
      );
      AppNotify.rideCancelled(
        rideId,
        byPassenger
            ? 'The passenger cancelled this ride request before it was accepted.'
            : ending.message,
        title: ending.title,
      );
    });
  }

  @override
  void onClose() {
    _pollingTimer?.cancel();
    _swapOfferTimer?.cancel();
    _swapNoticeTimer?.cancel();
    stopChatNotifications();
    stopCallListener();
    stopCancellationWatcher();
    stopSupportChatNotifications();
    stopDocumentRequestNotifications();
    super.onClose();
  }

  /// Sign-out: stop every poller and drop the per-driver state (the booking,
  /// assignments, unread badges), so nothing keeps posting with the next
  /// user's token and no badge carries over. Safe to call more than once.
  void endSession() {
    stopAutoAssignPolling();
    stopChatNotifications();
    stopCallListener();
    stopCancellationWatcher();
    stopSupportChatNotifications();
    stopDocumentRequestNotifications();
    _currentBooking.value = null;
    offerWindows.clear();
    lastCompletion.value = null;
    RideOfferInbox.I.clear();
    noShowGate.reset();
    waitCountdown.reset();
    waitingFeeNotice.value = null;
    _clearBookingMarkers();
    _bookingHistory.clear();
    _acceptedRideId = null;
    _pendingRequestRideId = null;
    _currentAssignments = [];
    _currentAssignmentIndex = 0;
    _inFlightRideActions.clear();
    if (FeatureFlags.offlineActionQueue) OfflineActionQueue.I.clear();
    if (FeatureFlags.arsbCardQueue) {
      ArsbCardQueue.I.clear();
      DriverCardsFeed.I.reset();
    }
    _vanishChecked.clear();
    _seenDocumentRequestIds.clear();
    unreadMessageCount.value = 0;
    lastMessagePreview.value = '';
    _chatNotifyInit = false;
    _seenRideChatMessageKeys.clear();
    unreadSupportCount.value = 0;
    _supportNotifyInit = false;
    _seenSupportMessageKeys.clear();
    cancelledRideMessage = null;
    cancelledRideAlert.value = null;
    _resetSwapState();
    _isAccepting.value = false;
    _isLoading.value = false;
  }

  void startAutoAssignPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      fetchAvailableRides();
    });
    fetchAvailableRides(); // Also fetch immediately
  }

  void stopAutoAssignPolling() {
    _pollingTimer?.cancel();
  }

  Future<void> fetchAvailableRides() async {
    final authController = Get.find<AuthController>();
    final token = authController.token.value;

    if (token.isEmpty) return;
    // The driver already has an accepted ride in progress — never let a
    // stray call here (the WebSocket handler calls this unconditionally on
    // every ride_offer/ride_assigned/new_booking event, regardless of
    // driver state) overwrite _currentBooking/effectiveBooking with a
    // DIFFERENT "available" ride while one is already active. That would
    // silently point Arrive/Start Ride/Complete at the wrong ride. Normal
    // polling already stops during arriving/activeRide (see
    // _presentRideRequest/startAutoAssignPolling), so this only guards the
    // socket-triggered path; it clears itself the moment the ride
    // completes/cancels (_acceptedRideId reset in _forgetActiveRide()).
    if (_acceptedRideId != null) return;
    // ...and re-checked after every await below: a poll already in flight
    // when the accept lands must not replace the accepted ride with another
    // open request.
    final epoch = _acceptEpoch;
    bool stale() => _acceptedRideId != null || epoch != _acceptEpoch;

    // NOTE: fare currency is derived from the RIDE's pickup coordinates in the
    // booking model (same as the passenger app), NOT the driver's own GPS —
    // otherwise a driver in Pakistan would see Rs for a CAD ride. No GPS
    // currency override here.

    _isLoading.value = true;
    try {
      var response = await http
          .get(
            Uri.parse(
              '${ApiConstants.availableRidesEndpoint}?t=${DateTime.now().millisecondsSinceEpoch}',
            ),
            headers: {
              'Authorization': 'Bearer $token',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 401) {
        debugLog('⚠️ 401 Unauthorized, attempting to refresh token...');
        final refreshed = await authController.refreshToken();
        if (refreshed) {
          final newToken = authController.token.value;
          response = await http
              .get(
                Uri.parse(
                  '${ApiConstants.availableRidesEndpoint}?t=${DateTime.now().millisecondsSinceEpoch}',
                ),
                headers: {
                  'Authorization': 'Bearer $newToken',
                  'Accept': 'application/json',
                },
              )
              .timeout(const Duration(seconds: 10));
        } else if (authController.lastRefreshRejected) {
          // The server refused the refresh token (401/403): the session is
          // dead. AuthController.endRejectedSession (started by the refused
          // refresh) signs out and opens sign-in; just stop polling here.
          debugLog('❌ Token refresh rejected. Stopping polling.');
          stopAutoAssignPolling();
          return;
        } else {
          // Refresh failed for a transient reason (no signal, timeout, 5xx).
          // The session is most likely still valid: keep it and let the next
          // poll tick retry instead of wiping it on a blip.
          debugLog(
            '⚠️ Token refresh failed (transient) — will retry next poll.',
          );
          return;
        }
      }

      if (stale()) return;

      debugLog('🔄 Polling /available - Status: ${response.statusCode}');
      debugLog('📄 Response Body: ${redactPreferencesForLog(response.body)}');

      if (response.statusCode == 200) {
        final dynamic decodedData = json.decode(response.body);
        List<dynamic> dataList = [];

        debugLog('🔍 Decoded type: ${decodedData.runtimeType}');
        if (decodedData is Map) {
          debugLog('🔍 Map keys: ${decodedData.keys.toList()}');
        }

        if (decodedData is List) {
          dataList = decodedData;
        } else if (decodedData is Map && decodedData['data'] is List) {
          dataList = decodedData['data'];
        } else if (decodedData is Map && decodedData['rides'] is List) {
          dataList = decodedData['rides'];
        } else if (decodedData is Map && decodedData['results'] is List) {
          dataList = decodedData['results'];
        }

        debugLog('🔍 dataList length: ${dataList.length}');

        // The request we were showing is gone from the list. That covers both
        // an empty list and one where other requests remain, so it must be
        // checked before dataList is inspected below.
        final pending = _pendingRequestRideId;
        if (pending != null &&
            !dataList.any((item) => _rawRideId(item) == pending)) {
          _handleRequestVanished();
        }

        if (dataList.isNotEmpty) {
          _handleCycling(dataList);
          final bookingData = _currentAssignments[_currentAssignmentIndex];
          if (bookingData != null) {
            final booking = _withFrameStops(BookingModel.fromJson(bookingData));
            // Compare by the string id: the int `id` is 0 for every Mongo
            // ride, so a different request used to look like the same one
            // (no "New Ride Request" alert, the old ride's address kept).
            final isNewOrChanged =
                _currentBooking.value == null ||
                _rideKey(_currentBooking.value!) != _rideKey(booking) ||
                _currentBooking.value!.status != booking.status ||
                // The rider edited the offer's route: redraw its preview.
                _routeKey(_currentBooking.value!) != _routeKey(booking);

            if (_currentBooking.value == null ||
                _rideKey(_currentBooking.value!) != _rideKey(booking)) {
              if (booking.isOpenRequest) {
                RidenSnackbar.success(
                  title: 'New Ride Request!',
                  message: 'A passenger is looking for a ride nearby.',
                );
                AppNotify.rideRequest(
                  booking.stringId ?? booking.id.toString(),
                  'A passenger is looking for a ride nearby.',
                );
              }
            }

            // Remember it while it is still only a request, so that if it
            // disappears we can find out whether it was cancelled.
            _pendingRequestRideId = booking.isOpenRequest
                ? (booking.stringId ?? booking.id.toString())
                : null;

            _currentBooking.value = booking;
            _currentBooking.refresh();
            // Only touch the map markers when the booking actually changed —
            // rebuilding the marker set every 2s poll tick regardless of
            // content caused constant GoogleMap churn that kept the driver's
            // own car sprite from ever rendering (native marker layer never
            // settled between rapid destroy/recreate cycles).
            if (isNewOrChanged) {
              _updateMapMarkers(booking, isRequesting: true);
              // Re-arm chat/call listening whenever we (re)discover an
              // already-accepted ride — covers both the normal accept flow
              // (which also arms these directly) and the app resuming into
              // a ride it accepted in a PREVIOUS process (killed/restarted
              // mid-ride): startCallListener()/startChatNotifications()
              // were previously only ever called from acceptAvailableRide's
              // success handler, so a restart silently dropped incoming
              // call/chat notifications for the rest of that ride. Both
              // are safe to call repeatedly — they cancel any existing
              // timer before starting a new one.
              if (booking.isActiveRide) {
                final rideId = booking.stringId ?? booking.id.toString();
                _rememberActiveRide(rideId);
                startChatNotifications(rideId);
                startCallListener();
                startCancellationWatcher(rideId);
                _startArsbVoice(rideId);
              }
            }
          }
        } else {
          _clearAvailableBookingIfSafe();
        }
      } else {
        _clearAvailableBookingIfSafe();
      }
    } catch (e) {
      debugLog('Error fetching available rides: $e');
      if (!stale()) _clearAvailableBookingIfSafe();
    } finally {
      _isLoading.value = false;
    }
  }

  void _clearAvailableBookingIfSafe() {
    final booking = _currentBooking.value;
    final acceptedId = _acceptedRideId;
    final bookingId = booking?.stringId ?? booking?.id.toString();
    final isAcceptedRide =
        booking != null &&
        (booking.isActiveRide ||
            (acceptedId != null && bookingId == acceptedId));
    if (isAcceptedRide) return;
    _currentBooking.value = null;
    _clearBookingMarkers();
  }

  /// Clears the completed ride from the UI immediately. Available-ride
  /// polling deliberately preserves accepted rides, so completion must reset
  /// that identity explicitly before the driver searches again.
  void clearCompletedRideState() {
    waitingFeeNotice.value = null;
    _currentBooking.value = null;
    _currentBooking.refresh();
    _pickupLocationOverrideRideId = null;
    _destinationLocationOverrideRideId = null;
    _acceptedRideId = null;
    _pendingRequestRideId = null;
    stopCancellationWatcher();
    stopChatNotifications();
    stopCallListener();
    missedIncomingCallCount.value = 0;
    _countedMissedIncomingCallIds.clear();
    _clearBookingMarkers();
  }

  void _handleCycling(List<dynamic> newList) {
    if (newList.isEmpty) {
      _currentAssignments = [];
      _currentAssignmentIndex = 0;
      return;
    }

    DateTime now = DateTime.now();
    bool shouldCycle = false;

    if (_lastCycleTime == null ||
        now.difference(_lastCycleTime!).inSeconds >= 10) {
      shouldCycle = true;
    }

    bool currentStillExists = false;
    dynamic currentId;
    if (_currentAssignments.isNotEmpty &&
        _currentAssignmentIndex < _currentAssignments.length) {
      currentId =
          _currentAssignments[_currentAssignmentIndex]['id'] ??
          _currentAssignments[_currentAssignmentIndex]['booking_id'];
      for (var item in newList) {
        var itemId = item['id'] ?? item['booking_id'];
        if (itemId == currentId) {
          currentStillExists = true;
          break;
        }
      }
    }

    if (!currentStillExists) {
      shouldCycle = true;
    }

    if (shouldCycle) {
      if (currentStillExists && newList.isNotEmpty) {
        int newIdx = 0;
        for (int i = 0; i < newList.length; i++) {
          var itemId = newList[i]['id'] ?? newList[i]['booking_id'];
          if (itemId == currentId) {
            newIdx = i;
            break;
          }
        }
        _currentAssignmentIndex = (newIdx + 1) % newList.length;
      } else {
        _currentAssignmentIndex = 0;
      }
      _lastCycleTime = now;
    } else {
      if (currentStillExists) {
        for (int i = 0; i < newList.length; i++) {
          var itemId = newList[i]['id'] ?? newList[i]['booking_id'];
          if (itemId == currentId) {
            _currentAssignmentIndex = i;
            break;
          }
        }
      } else {
        _currentAssignmentIndex = 0;
      }
    }
    _currentAssignments = newList;
  }

  Future<void> fetchActiveBooking() async {
    final authController = Get.find<AuthController>();
    final token = authController.token.value;

    if (token.isEmpty) return;

    _isLoading.value = true;
    try {
      // Ride id saved at accept time — used below as a fallback when the
      // activities list is briefly empty after a process restart.
      final prefs = await SharedPreferences.getInstance();
      final savedRideId = prefs.getString(_activeRideKey);
      // GET /driver-rides/activities?filter=active — the driver's live ride,
      // if any. (Replaces /auth/bookings/ongoing, a Laravel-era route that
      // 404'd on every launch, so a killed app never resumed its trip.)
      final response = await http
          .get(
            Uri.parse(
              '${ApiConstants.driverActivitiesEndpoint}?filter=active&page=1&limit=1',
            ),
            headers: {
              'Authorization': 'Bearer $token',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 10));

      debugLog(
        'Active Booking Response: ${redactPreferencesForLog(response.body)}',
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final items = data is Map ? data['items'] : data;
        if (items is List && items.isNotEmpty && items.first is Map) {
          Map<String, dynamic>? bookingData = Map<String, dynamic>.from(
            items.first as Map,
          );

          final booking = BookingModel.fromJson(bookingData);

          // Retain existing title and address if backend returns empty/placeholder or if coordinates haven't changed
          if (_currentBooking.value != null &&
              _rideKey(_currentBooking.value!) == _rideKey(booking)) {
            if (booking.pickupAddress.isEmpty ||
                booking.pickupAddress.toLowerCase().contains('pickup') ||
                (_currentBooking.value!.pickupLat == booking.pickupLat &&
                    _currentBooking.value!.pickupLng == booking.pickupLng)) {
              booking.pickupTitle = _currentBooking.value!.pickupTitle;
              booking.pickupAddress = _currentBooking.value!.pickupAddress;
            }
            if (booking.destinationAddress.isEmpty ||
                booking.destinationAddress.toLowerCase().contains(
                  'destination',
                ) ||
                (_currentBooking.value!.dropoffLat == booking.dropoffLat &&
                    _currentBooking.value!.dropoffLng == booking.dropoffLng)) {
              booking.destinationTitle =
                  _currentBooking.value!.destinationTitle;
              booking.destinationAddress =
                  _currentBooking.value!.destinationAddress;
            }
          } else {
            if (booking.pickupAddress.isEmpty ||
                booking.pickupAddress.toLowerCase() == 'pickup') {
              final result = await _reverseGeocode(
                booking.pickupLat,
                booking.pickupLng,
              );
              booking.pickupTitle = result['title']!;
              booking.pickupAddress = result['address']!;
            }
            if (booking.destinationAddress.isEmpty ||
                booking.destinationAddress.toLowerCase() == 'destination') {
              final result = await _reverseGeocode(
                booking.dropoffLat,
                booking.dropoffLng,
              );
              booking.destinationTitle = result['title']!;
              booking.destinationAddress = result['address']!;
            }
          }

          final current = _currentBooking.value;
          if (current != null && _rideKey(current) == _rideKey(booking)) {
            // The activity row may not carry `scheduled_at`: keep the one
            // the offer / accept response had.
            booking.scheduledAt ??= current.scheduledAt;
            booking.keepPickupSpotFrom(current);
            booking.keepDropoffSpotFrom(current);
            if (_pickupLocationOverrideRideId == _rideKey(current)) {
              booking.updatePickupLocation(
                latitude: current.pickupLat,
                longitude: current.pickupLng,
                title: current.pickupTitle,
                address: current.pickupAddress,
              );
            }
            if (_destinationLocationOverrideRideId == _rideKey(current)) {
              booking.updateDestinationLocation(
                latitude: current.dropoffLat,
                longitude: current.dropoffLng,
                title: current.destinationTitle,
                address: current.destinationAddress,
              );
            }
          }

          _currentBooking.value = booking;
          _currentBooking.refresh();
          // This endpoint only ever returns an already-accepted ride
          // (filter=active) — mark it the same as a fresh accept would,
          // so fetchAvailableRides()'s accepted-ride guard also protects
          // a ride resumed after an app restart, not just one accepted
          // in this same session.
          _acceptedRideId = booking.stringId ?? booking.id.toString();
          // Resuming a live ride after a restart: supervision has to be
          // re-armed (and only for a ride that is still live). Ahead of the
          // map work so a drawing problem can't cost the ride its supervision.
          if (booking.isActiveRide) _startArsbTelemetry(_acceptedRideId!);
          _updateMapMarkers(booking, drawRoute: true);
        }

        // The ongoing endpoint can briefly return an empty result after an
        // Android process restart. Use the accepted ride saved locally so a
        // live ride is still restored instead of dropping the driver on idle.
        if (_currentBooking.value == null &&
            savedRideId != null &&
            savedRideId.isNotEmpty) {
          final savedRide = await _fetchRide(savedRideId);
          if (savedRide != null) {
            final savedBooking = BookingModel.fromJson(
              Map<String, dynamic>.from(savedRide),
            );
            if (savedBooking.isActiveRide) {
              _currentBooking.value = savedBooking;
              _currentBooking.refresh();
              _acceptedRideId = savedRideId;
              _startArsbTelemetry(
                savedRideId,
              ); // see above: ahead of the map work
              _updateMapMarkers(savedBooking, drawRoute: true);
              startCancellationWatcher(savedRideId);
              startChatNotifications(savedRideId);
              startCallListener();
            } else if (savedBooking.isFinished) {
              await _forgetActiveRide();
            }
          }
        }
      }
    } catch (e) {
      debugLog('Error fetching active booking: $e');
    } finally {
      _isLoading.value = false;
    }
  }

  Future<bool> acceptAvailableRide(String rideId, {String? vehicleId}) async {
    // A duplicate tap (or a second surface — e.g. CarPlay — racing the phone
    // UI) while the first accept is still in flight must not fire a second
    // POST: the backend would reject it with "Ride already accepted" even
    // though the driver's original tap is about to succeed.
    if (_isAccepting.value) return false;
    // Set before the first `await` below — otherwise a second call arriving
    // in the same event-loop turn (e.g. a fast double-tap) would also read
    // false and slip past the guard above.
    _isAccepting.value = true;

    try {
      final authController = Get.find<AuthController>();
      final token = authController.token.value;
      final driverId = authController.userId.value;

      if (token.isEmpty) return false;

      String? finalVehicleId = vehicleId;
      final prefs = await SharedPreferences.getInstance();

      if (finalVehicleId == null || finalVehicleId.isEmpty) {
        if (authController.vehicleId.value.isNotEmpty) {
          finalVehicleId = authController.vehicleId.value;
        } else {
          final storedVehicleId = prefs.getString('vehicle_id');
          if (storedVehicleId != null && storedVehicleId.isNotEmpty) {
            finalVehicleId = storedVehicleId;
            authController.vehicleId.value = storedVehicleId;
          }
        }
      }

      if (finalVehicleId == null || finalVehicleId.isEmpty) {
        RidenSnackbar.error(
          title: 'Vehicle Missing',
          message: 'No vehicle assigned.',
        );
        return false;
      }

      final body = {
        'driver_id': driverId, // pass exactly as string
        'vehicle_id': finalVehicleId,
        'message': 'the ride is accepted with this driver',
      };

      // authedPost: a 401 (access token expired mid-shift, polling paused
      // while on the request screen) refreshes and retries once.
      final response = await authedPost(
        Uri.parse(ApiConstants.acceptRideEndpoint(rideId)),
        body: json.encode(body),
        timeout: const Duration(seconds: 10),
      );

      if (response.statusCode == 200) {
        RidenSnackbar.success(
          title: 'Success!',
          message: 'Ride accepted successfully.',
        );
        AppNotify.rideAccepted(rideId, 'You accepted this ride.');
        _pendingRequestRideId = null;
        _acceptedRideId = rideId;
        _rememberActiveRide(rideId);
        offerWindows.forget(rideId);
        try {
          final data = json.decode(response.body);
          final booking = BookingModel.fromJson(data);
          // The accept response has no driver_offer: keep the offer's
          // driver→pickup leg for the pickup sheet until the live route lands.
          final offered = _currentBooking.value;
          if (offered != null && offered.stringId == booking.stringId) {
            booking.driverOffer ??= offered.driverOffer;
            // Same for a scheduled pickup time the response leaves out.
            booking.scheduledAt ??= offered.scheduledAt;
            // And the rider's precise pickup / note, for the same point.
            booking.keepPickupSpotFrom(offered);
            booking.keepDropoffSpotFrom(offered);
          }
          _currentBooking.value = booking;
          _currentBooking.refresh();
          // TrackingService draws the live driver-to-pickup route after the
          // acceptance response is processed.
          _updateMapMarkers(booking);
        } catch (e) {
          debugLog('Error parsing accepted ride data: $e');
        }
        // Start listening for passenger messages + incoming calls app-wide.
        // freshRide: this driver just accepted, so the thread is empty.
        startChatNotifications(rideId, freshRide: true);
        startCallListener();
        startCancellationWatcher(rideId);
        // ARSB supervision from the moment of accept — M-01 needs the
        // driver→pickup leg to detect arrival; it used to start only at
        // Start Ride.
        _startArsbTelemetry(rideId);
        // Real rider name/phone/photo for chat, call and waybill.
        hydratePassenger(rideId);
        return true;
      } else {
        final err = ApiError.rideAction(
          response.body,
          'Failed to accept ride.',
        );
        final msg = err.message;
        if (err.isRideStateChanged) {
          // Claimed, then lost the ride before the accept finished (the
          // passenger cancelled in between): drop the card and reload the
          // offers rather than leaving the dead request on screen.
          _announceStateChanged();
          await declineRide(rideId);
          await _refreshAfterStateChange(rideId);
          return false;
        }
        if (err.code == GoOnlineRefusal.phoneNotVerified) {
          // The phone check opened (authed_http reports the 403). Not a
          // refusal of this ride: never decline it for good.
          return false;
        }
        if (err.code == GoOnlineRefusal.driverNotActivated ||
            err.code == GoOnlineRefusal.driverApplicationRejected) {
          // K0-1: the cached "approved" flag was wrong; re-read the status.
          unawaited(DriverActivationService.I.markNotActivated());
          unawaited(DriverActivationService.I.refresh());
        }
        if (response.statusCode == 409 && isTransientAcceptRefusal(msg)) {
          // A refusal that can clear on its own (another driver's targeted
          // offer is live, the rider's payment hold isn't in place yet, or
          // this driver still has a ride open). /decline would put the
          // driver on the ride's declined list for good, so it could never
          // come back to them — show the reason and leave the offer alone.
          RidenSnackbar.error(title: 'Error!', message: msg);
          return false;
        }
        if (response.statusCode == 403 || response.statusCode == 409) {
          // HOS refusals (14 h on duty, 13 h driving, 70 h in 7 days): the
          // server's words under a title that names the limit.
          RidenSnackbar.error(
            title: HosCodes.title(err.code) ?? 'Error!',
            message: msg,
          );
          // The backend explicitly refused this accept (the rider blocked
          // this driver, or the ride already went to someone else) — this
          // ride must never be re-offered/re-shown to this driver again.
          // Reuses the existing decline path (clears _currentBooking/
          // _pendingRequestRideId/_currentAssignments and tells the backend
          // to stop offering it to this driver), same as a manual Decline.
          await declineRide(rideId);
          return false;
        }
        // Anything else (a 5xx, a 401 that even the refresh couldn't fix,
        // a proxy page): the accept may well have landed server-side, and
        // declining would hand away a ride the passenger already sees as
        // assigned. Ask the server what it thinks instead.
        if (await _reconcileAccept(rideId)) return true;
        RidenSnackbar.error(title: 'Error!', message: msg);
        return false;
      }
    } catch (e) {
      // Timeout / socket error: the request may have reached the server
      // before the connection dropped — same reconciliation, no decline.
      debugLog('Error accepting available ride: $e');
      if (await _reconcileAccept(rideId)) return true;
      RidenSnackbar.error(
        title: 'Error!',
        message: 'Connection error. Please try again.',
      );
      return false;
    } finally {
      _isAccepting.value = false;
    }
  }

  /// After an accept whose outcome is unknown: re-reads the driver's active
  /// ride. If the server shows [rideId] assigned to this driver the accept
  /// did land — arm the ride exactly as the success path would and return
  /// true; otherwise false, leaving the offer untouched for a retry.
  Future<bool> _reconcileAccept(String rideId) async {
    try {
      await fetchActiveBooking();
    } catch (_) {
      return false;
    }
    final b = _currentBooking.value;
    if (b == null || !b.isActiveRide) return false;
    if ((b.stringId ?? b.id.toString()) != rideId) return false;
    _pendingRequestRideId = null;
    _acceptedRideId = rideId;
    _rememberActiveRide(rideId);
    startChatNotifications(rideId, freshRide: true);
    startCallListener();
    startCancellationWatcher(rideId);
    _startArsbTelemetry(rideId);
    hydratePassenger(rideId);
    AppNotify.rideAccepted(rideId, 'You accepted this ride.');
    return true;
  }

  void _updateMapMarkers(
    BookingModel booking, {
    bool drawRoute = false,
    bool isRequesting = false,
  }) {
    final pickup = LatLng(booking.pickupLat, booking.pickupLng);
    final dropoff = LatLng(booking.dropoffLat, booking.dropoffLng);

    final markers = <Marker>{
      // The driver's live car sprite is the only current-location marker.
      Marker(
        markerId: const MarkerId('dropoff'),
        position: dropoff,
        infoWindow: const InfoWindow(title: 'Destination'),
        icon:
            MapMarkers.cachedDestination ??
            MapIcon.defaultMarkerWithHue(MapIcon.hueOrange),
        anchor: MapMarkers.cachedDestination != null
            ? MapMarkers.destinationAnchor
            : const Offset(0.5, 1.0),
      ),
    };

    MapCacheService().updateMarkers(markers);

    // The pickup pin and numbered stop pins, apart from the passenger's own
    // position: before the passenger is picked up (a request, or heading to
    // the pickup), never once the ride is under way.
    final mapCache = MapCacheService();
    const underway = {'started', 'ongoing', 'active'};
    if (booking.isFinished || underway.contains(booking.status)) {
      mapCache.clearPickupMarker();
    } else {
      mapCache.setPickupMarker(pickup);
    }
    mapCache.setPassengerMarker(
      booking.passengerCurrentLat == null || booking.passengerCurrentLng == null
          ? null
          : LatLng(booking.passengerCurrentLat!, booking.passengerCurrentLng!),
    );
    final stopPins = <int, LatLng>{
      for (var i = 0; i < booking.stops.length; i++)
        if (!booking.stops[i].isDone)
          i + 1: LatLng(booking.stops[i].lat, booking.stops[i].lng),
    };
    if (stopPins.isEmpty) {
      mapCache.clearStopMarkers();
    } else {
      mapCache.setStopMarkers(stopPins);
    }

    if (isRequesting) {
      // Incoming request: show both legs at once — driver's current position
      // to pickup, then pickup to destination — so the driver can judge the
      // whole trip (not just the fare) before accepting. GPS may not have a
      // fix yet on a just-launched app (this runs on the FIRST poll tick
      // that sees the booking, with no retry later), so wait briefly for it
      // instead of silently drawing nothing.
      _drawRequestingRouteWhenLocationReady(pickup, dropoff);
    } else if (drawRoute) {
      // Draw the route between pickup and dropoff
      _drawRoute(pickup, dropoff);
    } else {
      // Clear any existing route and just center on pickup
      MapCacheService().updatePolylines({});
      MapCacheService().centerOnLocation(pickup);
    }
  }

  // Mapbox first, then OSRM (RoadRoutes). No road route: no line.
  Future<void> _drawRoute(LatLng origin, LatLng destination) async {
    try {
      final options = await RoadRoutes.fetch(
        origin: origin,
        destination: destination,
        smart: false,
      );
      // This is a "preview the whole trip before you accept" route — the
      // answer can take several seconds, and the driver may have already
      // accepted (or the ride may have moved on) by the time it resolves.
      // Without this check, a late response here would silently overwrite
      // the live tracking route tracking_service.dart already drew, with
      // this function's own different-colored (blue/cyan "neon glow")
      // polyline — a stale preview briefly flashing over the real
      // in-progress navigation route.
      if (options == null || _acceptedRideId != null) return;
      final points = options.fastest.points;

      // Casing + light-to-dark gradient core, as in the passenger app.
      final polylines = RouteGradient.build('route', points);

      MapCacheService().updatePolylines(polylines);

      // Calculate bounds to fit route
      double minLat = points[0].latitude;
      double maxLat = points[0].latitude;
      double minLng = points[0].longitude;
      double maxLng = points[0].longitude;
      for (final p in points) {
        if (p.latitude < minLat) minLat = p.latitude;
        if (p.latitude > maxLat) maxLat = p.latitude;
        if (p.longitude < minLng) minLng = p.longitude;
        if (p.longitude > maxLng) maxLng = p.longitude;
      }

      final bounds = LatLngBounds(
        southwest: LatLng(minLat, minLng),
        northeast: LatLng(maxLat, maxLng),
      );
      Get.find<LocationController>().update();
      MapCacheService().fitBounds(bounds);
    } catch (e) {
      debugLog('Error drawing route (${e.runtimeType})');
    }
  }

  /// GPS may still be resolving right after a fresh app launch — this only
  /// runs once per new booking (the poll loop skips repeats), so a missing
  /// fix on that first tick used to mean no driver->pickup leg ever drew for
  /// that request. Give it a few short retries; if it's still not ready,
  /// draw the pickup->destination leg alone rather than nothing at all.
  Future<void> _drawRequestingRouteWhenLocationReady(
    LatLng pickup,
    LatLng destination,
  ) async {
    var driverLoc = MapCacheService().cachedLocation;
    var attempts = 0;
    while (driverLoc == null && attempts < 6) {
      await Future.delayed(const Duration(milliseconds: 500));
      driverLoc = MapCacheService().cachedLocation;
      attempts++;
    }
    await _drawRequestingRoute(driverLoc, pickup, destination);
  }

  /// Incoming-request preview: two legs on the map at once — driver's
  /// current position to pickup (amber dashed, "how far to close first"),
  /// then pickup to destination (the same neon glow style as the real
  /// route once accepted). Both legs are fetched in parallel. [driverLoc]
  /// may be null if GPS still hasn't resolved — the pickup->destination leg
  /// still draws on its own in that case.
  Future<void> _drawRequestingRoute(
    LatLng? driverLoc,
    LatLng pickup,
    LatLng destination,
  ) async {
    Future<List<LatLng>?> fetchLeg(LatLng origin, LatLng dest) async =>
        (await RoadRoutes.fetch(
          origin: origin,
          destination: dest,
          smart: false,
        ))?.fastest.points;

    try {
      final legs = await Future.wait([
        driverLoc != null ? fetchLeg(driverLoc, pickup) : Future.value(null),
        fetchLeg(pickup, destination),
      ]);
      final toPickup = legs[0];
      final toDestination = legs[1];
      if (toPickup == null && toDestination == null) return;
      // Same staleness guard as _drawRoute() above — this two-leg preview
      // fetch can resolve after the driver has already accepted, and would
      // otherwise overwrite the live (blue) tracking route with its own
      // orange/cyan preview colors.
      if (_acceptedRideId != null) return;

      final polylines = <Polyline>{
        if (toPickup != null)
          Polyline(
            polylineId: const PolylineId('to_pickup'),
            points: toPickup,
            color: const Color(0xFFFFA726),
            width: 5,
            patterns: [PatternItem.dash(20), PatternItem.gap(10)],
            jointType: JointType.round,
            startCap: Cap.roundCap,
            endCap: Cap.roundCap,
            zIndex: 1,
          ),
        if (toDestination != null)
          ...RouteGradient.build('pickup_to_dest', toDestination, baseZ: 2),
      };
      MapCacheService().updatePolylines(polylines);

      final allPoints = [...?toPickup, ...?toDestination];
      if (allPoints.isEmpty) return;
      double minLat = allPoints[0].latitude, maxLat = allPoints[0].latitude;
      double minLng = allPoints[0].longitude, maxLng = allPoints[0].longitude;
      for (final p in allPoints) {
        if (p.latitude < minLat) minLat = p.latitude;
        if (p.latitude > maxLat) maxLat = p.latitude;
        if (p.longitude < minLng) minLng = p.longitude;
        if (p.longitude > maxLng) maxLng = p.longitude;
      }
      MapCacheService().fitBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLng),
          northeast: LatLng(maxLat, maxLng),
        ),
        bottomInsetFraction: 0.6,
      );
    } catch (e) {
      debugLog('Error drawing requesting route: $e');
    }
  }

  void _clearBookingMarkers() {
    final mapCache = MapCacheService();
    // The request preview is gone: give the map back to the car.
    mapCache.endPreview();
    mapCache.updatePolylines({});
    mapCache.clearDestinationMarker();
    mapCache.clearPickupMarker();
    mapCache.clearStopMarkers();
    mapCache.clearPassengerMarker();
  }

  /// GET /driver-rides/activities — the Activities sheet's real data source.
  /// Fetches the max page size with filter=all in one call since the
  /// sheet's tabs already filter client-side for instant tab switching.
  /// (Previously called a legacy /bookings/history endpoint expecting
  /// {status:'success', bookings:[...]} — that shape doesn't match this
  /// backend's real {items, total, page, limit} envelope.)
  Future<void> fetchBookingHistory() async {
    final authController = Get.find<AuthController>();
    final token = authController.token.value;

    if (token.isEmpty) return;

    try {
      final response = await authedGet(
        Uri.parse(
          '${ApiConstants.driverActivitiesEndpoint}?filter=all&limit=100',
        ),
        timeout: const Duration(seconds: 10),
      );

      debugLog('Activities Response: ${response.statusCode}');

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final items = data['items'];
        if (items is List) {
          final bookings = items.map((j) => BookingModel.fromJson(j)).toList();
          await Future.wait(bookings.map(ActivityDropoffOverrideStore.applyTo));
          _bookingHistory.value = bookings;
        }
      }
    } catch (e) {
      debugLog('Error fetching booking history: $e');
    }
  }

  /// A trip by id from the Activities feed, paging past the first 100
  /// (fetchBookingHistory's window). Lost & found runs for 30 days, which
  /// is more than 100 trips for a busy driver. Null when it can't be found.
  Future<BookingModel?> findPastRide(String rideId, {int maxPages = 6}) async {
    for (var page = 1; page <= maxPages; page++) {
      try {
        final response = await authedGet(
          Uri.parse(
            '${ApiConstants.driverActivitiesEndpoint}?filter=all&page=$page&limit=100',
          ),
          timeout: const Duration(seconds: 10),
        );
        if (response.statusCode != 200) return null;
        final items = json.decode(response.body)['items'];
        if (items is! List || items.isEmpty) return null;
        for (final j in items) {
          final b = BookingModel.fromJson(j);
          if (b.stringId == rideId) {
            await ActivityDropoffOverrideStore.applyTo(b);
            return b;
          }
        }
        if (items.length < 100) return null;
      } catch (e) {
        debugLog('findPastRide $rideId page $page failed: $e');
        return null;
      }
    }
    return null;
  }

  Future<Map<String, String>> _reverseGeocode(double lat, double lng) async {
    // Mapbox Geocoding v6 (MapboxWebService never logs the request URL).
    final geo = MapboxWebService();
    try {
      final place = await geo.reverse(lat, lng);
      if (place != null && place.address.isNotEmpty) {
        return {'title': place.title ?? 'Location', 'address': place.address};
      }
    } catch (e) {
      debugLog('Geocoding error: $e');
    } finally {
      geo.close();
    }
    return {'title': 'Location', 'address': 'Lat: $lat, Lng: $lng'};
  }

  Future<bool> acceptRide(String rideId) async {
    final ok = await _updateRideStatus(
      ApiConstants.acceptRideEndpoint(rideId),
      'accepted',
    );
    if (ok) _startArsbTelemetry(rideId);
    return ok;
  }

  /// Live supervision: 1 Hz telemetry to the ARSB for the whole trip, only
  /// while the server's `arsb_telemetry_enabled` client flag allows it (a
  /// server without the flag: as before, always). Never blocks or surfaces
  /// errors into the driving flow. Safe to call again for a ride that is
  /// already being streamed (the resume paths do).
  void _startArsbTelemetry(String rideId) {
    unawaited(_startArsbTelemetryIfEnabled(rideId));
    // Accept and start also (re)open the voice check-in channel.
    _startArsbVoice(rideId);
  }

  Future<void> _startArsbTelemetryIfEnabled(String rideId) async {
    try {
      final gen = ArsbTelemetryService.I.generation;
      if (!await ArsbTelemetryPolicy.I.enabled()) return;
      // The ride ended (or another one started, or the driver signed out)
      // while the flag was read: nothing to start.
      if (gen != ArsbTelemetryService.I.generation) return;
      final auth = Get.find<AuthController>();
      if (auth.userId.value.isNotEmpty) {
        await ArsbTelemetryService.I.start(rideId, auth.userId.value);
      }
    } catch (_) {}
  }

  /// Voice check-in channel (ARSB M-02) for [rideId]. Does nothing while
  /// FeatureFlags.arsbVoiceCheckin is off. Otherwise opens only once the driver
  /// has opted in to voice check-ins — ArsbWsService enforces that — and is
  /// safe to call repeatedly (accept, start, and every resume path). Never
  /// blocks or surfaces errors into the driving flow.
  void _startArsbVoice(String rideId) {
    if (!FeatureFlags.arsbVoiceCheckin) return;
    try {
      final token = Get.find<AuthController>().token.value;
      if (token.isNotEmpty) ArsbWsService.I.connectToRide(rideId, token);
    } catch (_) {}
  }

  /// The server switched voice check-ins on mid-ride (client flags): open the
  /// channel for the ride already under way. Same rules as accept / start —
  /// nothing without the flag, an accepted live ride, or the driver's consent.
  void resumeArsbVoice() {
    final id = _acceptedRideId;
    final booking = currentBooking;
    if (id == null || booking == null || !booking.isActiveRide) return;
    _startArsbVoice(id);
  }

  Future<bool> arrivedRide(String rideId) async {
    if (OfflineLayer.shouldSaveTaps) return _saveTap(QueuedKind.arrive, rideId);
    final ok = await _updateRideStatus(
      ApiConstants.arrivedRideEndpoint(rideId),
      'arrived',
    );
    if (!ok && _networkFailure) return _saveTap(QueuedKind.arrive, rideId);
    return ok;
  }

  /// POST /driver-rides/{id}/arrived {"source":"auto","accuracy_m","speed_kmh"}
  /// (API #269): the app decided the driver is at the pickup. Never queued
  /// offline (a stale auto-arrive means nothing); the manual tap still is.
  Future<AutoArriveResult> arrivedRideAuto(
    String rideId,
    double accuracyM,
    double speedKmh,
  ) async {
    final endpoint = ApiConstants.arrivedRideEndpoint(rideId);
    // The same guard as a manual tap: the two can never race.
    if (!_inFlightRideActions.add(endpoint)) {
      return const AutoArriveResult(AutoArriveOutcome.failed);
    }
    try {
      final res = await authedPost(
        Uri.parse(endpoint),
        body: json.encode({
          'source': 'auto',
          'accuracy_m': accuracyM,
          'speed_kmh': speedKmh,
        }),
        timeout: const Duration(seconds: 10),
      );
      final result = classifyAutoArriveResponse(res.statusCode, res.body);
      if (result.outcome == AutoArriveOutcome.arrived) {
        try {
          lastRideStatusBody = json.decode(res.body) as Map<String, dynamic>;
        } catch (_) {
          lastRideStatusBody = null;
        }
        AppNotify.rideStatus(rideId, 'arrived', _rideStatusMessage('arrived'));
      } else if (result.outcome == AutoArriveOutcome.stateChanged) {
        unawaited(_refreshAfterStateChange(rideId));
      }
      return result;
    } catch (_) {
      return const AutoArriveResult(AutoArriveOutcome.failed);
    } finally {
      _inFlightRideActions.remove(endpoint);
    }
  }

  // The last _updateRideStatus died on the network (no answer at all) rather
  // than being refused by the server.
  bool _lastStatusNetworkError = false;

  /// A ride-status call that never got an answer, with the offline layer on:
  /// the tap is saved and replayed instead of failing.
  bool get _networkFailure =>
      FeatureFlags.offlineActionQueue && _lastStatusNetworkError;

  /// Saves a driver tap for replay (the phone is offline) and does what a
  /// successful tap would locally, so the screen carries on: the driver's
  /// next tap is not blocked on a connection. Replay is idempotent (see
  /// [OfflineActionQueue]).
  bool _saveTap(QueuedKind kind, String rideId) {
    OfflineActionQueue.I.enqueueAction(kind, rideId);
    if (kind == QueuedKind.complete) {
      lastCompletion.value = null;
      _forgetActiveRide();
      stopCancellationWatcher();
      stopCallListener();
      stopChatNotifications();
    }
    return true;
  }

  /// A saved tap the server took on replay. A completion shows its earnings
  /// now and refreshes the day's total, like a live one.
  void _onReplayedAction(QueuedKind kind, String rideId, String body) {
    if (kind != QueuedKind.complete) return;
    Map<String, dynamic>? map;
    try {
      final decoded = json.decode(body);
      if (decoded is Map) map = Map<String, dynamic>.from(decoded);
    } catch (_) {}
    lastCompletion.value = RideCompletion.fromBody(rideId, map);
    _showEarningsSnack(map, fallbackTitle: 'Ride Completed');
    _watchDriveReport(rideId);
    _refreshEarnings();
  }

  // Last non-2xx from _updateRideStatus — lets startRide branch on the
  // backend's pickup-PIN enforcement without re-plumbing every call site.
  int _lastStatusCode = 0;
  String _lastStatusError = '';
  String _lastStatusErrorCode = '';
  String _lastStatusBody = '';
  bool _lastStatusStateChanged = false;

  // Set once the server has asked this driver for a pickup PIN: a Start
  // tapped offline is then NOT saved for replay (the PIN check can only run
  // online, so a queued Start would "succeed" on screen and fail later).
  static bool pickupPinSeen = false;
  static bool _pickupPinLoaded = false;
  static const _pickupPinKey = 'pickup_pin_seen';

  static Future<void> _loadPickupPinSeen() async {
    if (_pickupPinLoaded) return;
    _pickupPinLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      pickupPinSeen = pickupPinSeen || (prefs.getBool(_pickupPinKey) ?? false);
    } catch (_) {}
  }

  static Future<void> _markPickupPinSeen() async {
    pickupPinSeen = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_pickupPinKey, true);
    } catch (_) {}
  }

  Future<bool> _startNeedsConnection() async {
    RidenSnackbar.warning(
      title: 'Start needs a connection',
      message:
          'This ride needs the rider\'s PIN. Tap Start Ride again when you\'re back online.',
    );
    return false;
  }

  /// Whether this ride needs the rider's pickup PIN: the stored per-ride
  /// decision (`pickup_pin_required`) when the server sent it, else null
  /// (an older API) so the caller can fall back to [pickupPinSeen].
  bool? _pinRequiredFor(String rideId) {
    final b = _currentBooking.value;
    if (b == null) return null;
    if (b.stringId != rideId && b.id.toString() != rideId) return null;
    return b.pickupPinRequired;
  }

  Future<bool> startRide(
    String rideId, {
    bool silent = false,
    bool canAsk = true,
  }) async {
    _lastStatusCode = 0;
    _lastStatusError = '';
    _lastStatusErrorCode = '';
    _lastStatusBody = '';
    _lastStatusStateChanged = false;
    await _loadPickupPinSeen();
    OfflineLayer.onPickupPinRequired ??= () => unawaited(_markPickupPinSeen());
    final pinRequired = _pinRequiredFor(rideId);
    if (pinRequired == true) return _startWithPin(rideId, silent);
    // The per-ride field wins; the "server once asked" heuristic only stands
    // in when the field is absent.
    final needsPin = pinRequired ?? pickupPinSeen;
    if (OfflineLayer.shouldSaveTaps) {
      if (needsPin) return _startNeedsConnection();
      return _saveTap(QueuedKind.start, rideId);
    }
    final ok = await _statusWithTripCheck(
      ApiConstants.startRideEndpoint(rideId),
      'started',
      silent: true,
      canAsk: canAsk,
    );
    if (ok) {
      _startArsbTelemetry(rideId);
      return true;
    }
    if (_networkFailure) {
      if (needsPin) return _startNeedsConnection();
      return _saveTap(QueuedKind.start, rideId);
    }
    // The driver answered "Not yet": nothing failed.
    if (_lastStatusErrorCode == tripCheckConfirmCode) return false;

    // Old API / market flag on a ride the app wasn't told about: the server
    // asks for the rider's 4-digit code, so ask and retry with it.
    if (_lastStatusCode == 403 &&
        (_lastStatusErrorCode == pinRequiredFarCode ||
            _lastStatusError.toUpperCase().contains('PIN'))) {
      unawaited(_markPickupPinSeen());
      return _startWithPin(rideId, silent, notice: _pinNotice());
    }
    return _reportStartFailure(silent);
  }

  /// Start on a ride the server marked `pickup_pin_required`: ask for the
  /// code first and send it with the request (no 403 round trip). Never
  /// saved for later: the PIN check only runs online. When the server says
  /// the ride has no PIN (PIN_MISSING_REGENERATE) the dialog reopens with a
  /// message until the rider's new code is typed or the driver cancels.
  Future<bool> _startWithPin(
    String rideId,
    bool silent, {
    String? notice,
  }) async {
    if (OfflineLayer.shouldSaveTaps) return _startNeedsConnection();
    var shown = notice;
    while (true) {
      final pin = await _promptPin(notice: shown);
      if (pin == null || pin.isEmpty) return false;
      // The PIN goes in the JSON body, never the URL (URLs end up in
      // access logs and proxies).
      final ok = await _updateRideStatus(
        ApiConstants.startRideEndpoint(rideId),
        'started',
        silent: true,
        body: {'pin': pin},
      );
      if (ok) {
        // The call ran silent so a wrong PIN reports once (below); a
        // successful start still gets the usual confirmation + activity log.
        if (!silent) {
          RidenSnackbar.success(
            title: 'Success!',
            message: 'Ride status updated to started.',
          );
          AppNotify.rideStatus(
            rideId,
            'started',
            _rideStatusMessage('started'),
          );
        }
        _startArsbTelemetry(rideId);
        return true;
      }
      if (_networkFailure) return _startNeedsConnection();
      // No answer at all: say so. The PIN refusal codes below are left over
      // from an earlier attempt and would reopen the dialog with the old
      // server message.
      if (_lastStatusNetworkError) return _reportStartFailure(silent);
      if (_lastStatusCode == 429 &&
          (_lastStatusErrorCode == pinLockedCode ||
              _lastStatusErrorCode == pinAttemptsCode)) {
        // Too many wrong PINs: the ride is locked until the rider makes a
        // New PIN in their app. Shown even on a silent start (the car).
        RidenSnackbar.warning(
          title: 'Start Ride',
          message:
              _lastStatusError.trim().isNotEmpty &&
                  !_lastStatusError.startsWith('Server error')
              ? _lastStatusError.trim()
              : pinLockedMessage,
        );
        return false;
      }
      if (_lastStatusErrorCode == pinAttemptsCode) {
        _warnPinAttempts();
        return false;
      }
      if (_lastStatusErrorCode == swapLimitCode) {
        if (!silent) {
          RidenSnackbar.warning(title: 'Start Ride', message: swapLimitMessage);
        }
        return false;
      }
      if (_lastStatusErrorCode == swapAvailableCode) {
        final step = await _swapFromRefusal(rideId, pin, silent);
        if (step == _SwapStep.taken) return true;
        if (step == _SwapStep.failed) return false;
        shown = null; // Back: ask for the PIN again
        continue;
      }
      shown = _pinNotice();
      if (shown == null) return _reportStartFailure(silent);
    }
  }

  /// The dialog message for the last Start's refusal: the server's own words
  /// on PIN_REQUIRED_FAR_FROM_PICKUP, the fixed text on PIN_MISSING_REGENERATE,
  /// else null.
  String? _pinNotice() {
    if (_lastStatusErrorCode == pinRequiredFarCode &&
        _lastStatusError.trim().isNotEmpty) {
      return _lastStatusError.trim();
    }
    return _missingPinNotice();
  }

  /// The dialog message when the last Start answered PIN_MISSING_REGENERATE.
  String? _missingPinNotice() => _lastStatusErrorCode == pinMissingCode
      ? PickupPinDialog.missingNotice
      : null;

  /// Start's requests always run silent (so one failure reports once, here):
  /// every way a Start can fail must end in a message, or the button just
  /// does nothing.
  bool _reportStartFailure(bool silent) {
    if (!silent && _lastStatusStateChanged) {
      _announceStateChanged(); // the ride was already re-read
    } else if (!silent && _lastStatusNetworkError) {
      RidenSnackbar.error(
        title: 'Start Ride',
        message: 'Connection error. Check your connection and try again.',
      );
    } else if (!silent && _lastStatusError.isNotEmpty) {
      RidenSnackbar.error(title: 'Error!', message: _lastStatusError);
    }
    return false;
  }

  /// Replaces the PIN dialog in tests (no navigator to show it on).
  @visibleForTesting
  Future<String?> Function({String? notice})? pickupPinPrompt;

  /// Fires when the rider made a new PIN: an open PIN dialog clears its digits.
  final ValueNotifier<int> pinDialogReset = ValueNotifier<int>(0);

  Future<String?> _promptPin({String? notice}) =>
      (pickupPinPrompt ?? _askPickupPin)(notice: notice);

  /// Modal asking the driver for the rider's pickup PIN. The rider sees the
  /// code in their app the moment the ride is accepted. [notice] shows the
  /// "PIN is missing" message instead of the hint.
  Future<String?> _askPickupPin({String? notice}) {
    return Get.dialog<String>(
      PickupPinDialog(notice: notice, reset: pinDialogReset),
      barrierDismissible: false,
    );
  }

  // ---- Wrong-car swap (API RIDE_SWAP_ENABLED) -----------------------------
  //
  // 1. Start with a PIN that is another rider's: the server answers 409
  //    SWAP_AVAILABLE and the driver may take that trip instead (confirm).
  // 2. The driver whose rider left gets a swap_offer for the other car's
  //    rider (accept / decline / timeout) and a ride_swapped_away.
  // None of these calls is ever queued for later.

  /// The swap offer on offer right now, or null.
  final Rxn<SwapOffer> swapOffer = Rxn<SwapOffer>();

  /// Accept is awaiting the server.
  final RxBool swapAccepting = false.obs;

  /// The "Your rider got into another Riden car" banner, or null.
  final Rxn<SwapAwayNotice> swapAwayNotice = Rxn<SwapAwayNotice>();

  /// Fires (holding the ride id) when the ride on screen was swapped to
  /// another driver. HomeScreen resets to online/idle, with no cancel UI.
  final Rxn<String> swappedAwayAlert = Rxn<String>();

  Timer? _swapOfferTimer;
  Timer? _swapNoticeTimer;
  bool _swapStarted = false;

  /// How long the swapped-away banner stays up.
  static const Duration swapNoticeDuration = Duration(seconds: 8);

  /// Replaces the "This rider booked another car" dialog in tests: true =
  /// take the trip, false = Back.
  @visibleForTesting
  Future<bool> Function(SwapCandidate swap, String currentRiderFirstName)?
  swapPrompt;

  /// True once, right after a Start turned into taking another rider's trip:
  /// the drop-off route has to be drawn for that ride, not the one the
  /// driver was heading to.
  bool consumeSwapStart() {
    final v = _swapStarted;
    _swapStarted = false;
    return v;
  }

  String _currentRiderFirstName() {
    final name = _currentBooking.value?.passenger.name.trim() ?? '';
    if (name.isEmpty || name == 'Passenger') return '';
    return name.split(RegExp(r'\s+')).first;
  }

  void _warnPinAttempts() =>
      RidenSnackbar.warning(title: 'Start Ride', message: pinAttemptsMessage);

  void _needsConnection(String title, String message) =>
      RidenSnackbar.warning(title: title, message: message);

  Future<_SwapStep> _swapFromRefusal(
    String rideId,
    String pin,
    bool silent,
  ) async {
    final swap = SwapCandidate.fromBody(_lastStatusBody);
    if (swap == null) {
      _reportStartFailure(silent);
      return _SwapStep.failed;
    }
    final ask = swapPrompt ?? _askSwap;
    if (!await ask(swap, _currentRiderFirstName())) return _SwapStep.back;
    return _confirmSwap(rideId, swap, pin, silent);
  }

  Future<bool> _askSwap(
    SwapCandidate swap,
    String currentRiderFirstName,
  ) async {
    final take = await Get.dialog<bool>(
      SwapAvailableDialog(
        swap: swap,
        currentRiderFirstName: currentRiderFirstName,
      ),
      barrierDismissible: false,
    );
    return take ?? false;
  }

  Future<_SwapStep> _confirmSwap(
    String rideId,
    SwapCandidate swap,
    String pin,
    bool silent,
  ) async {
    if (OfflineLayer.shouldSaveTaps) {
      _needsConnection(
        'Start needs a connection',
        'Taking this trip needs the rider\'s PIN checked online. Tap Start '
            'Ride again when you\'re back online.',
      );
      return _SwapStep.failed;
    }
    final guard = ApiConstants.swapConfirmEndpoint(rideId);
    if (!_inFlightRideActions.add(guard)) return _SwapStep.failed;
    SwapCallResult res;
    try {
      res = await RideSwapApi.confirm(rideId, swap.rideId, pin);
    } finally {
      _inFlightRideActions.remove(guard);
    }
    if (res.isOk && await _adoptSwappedStart(swap.rideId, res.body, silent)) {
      return _SwapStep.taken;
    }
    if (res.kind == SwapCallKind.network && await _swapLanded(swap.rideId)) {
      return _SwapStep.taken;
    }
    await _failSwapConfirm(rideId, res, silent);
    return _SwapStep.failed;
  }

  Future<void> _failSwapConfirm(
    String rideId,
    SwapCallResult res,
    bool silent,
  ) async {
    if (res.kind == SwapCallKind.attempts) {
      if (!silent) _warnPinAttempts();
      return;
    }
    if (!silent) {
      final msg = res.message.isEmpty
          ? 'Could not start this trip.'
          : res.message;
      RidenSnackbar.error(title: 'Error!', message: msg);
    }
    if (res.kind != SwapCallKind.network) {
      await _refreshAfterStateChange(rideId);
    }
  }

  /// The confirm answer was lost: ask the server whether the swap landed.
  Future<bool> _swapLanded(String swapRideId) async {
    try {
      await fetchActiveBooking();
    } catch (_) {
      return false;
    }
    final b = _currentBooking.value;
    if (b == null || _rideKey(b) != swapRideId || !b.isActiveRide) return false;
    _armSwappedRide(swapRideId);
    _swapStarted = true;
    return true;
  }

  BookingModel? _bookingFromBody(String body) {
    try {
      final data = json.decode(body);
      if (data is! Map) return null;
      return BookingModel.fromJson(Map<String, dynamic>.from(data));
    } catch (_) {
      return null;
    }
  }

  /// Confirm succeeded: the started ride becomes the active ride, exactly as
  /// after a normal Start (telemetry, chat, cancel watcher).
  Future<bool> _adoptSwappedStart(
    String newId,
    String body,
    bool silent,
  ) async {
    final booking = _bookingFromBody(body);
    if (booking != null) {
      _currentBooking.value = booking;
      _currentBooking.refresh();
      _updateMapMarkers(booking);
    } else {
      await fetchActiveBooking();
      final b = _currentBooking.value;
      if (b == null || _rideKey(b) != newId) return false;
    }
    _armSwappedRide(newId);
    _swapStarted = true;
    if (!silent) {
      RidenSnackbar.success(
        title: 'Success!',
        message: 'Ride status updated to started.',
      );
      AppNotify.rideStatus(newId, 'started', _rideStatusMessage('started'));
    }
    return true;
  }

  /// Re-points every ride watcher at [id] (the ride the driver now has).
  void _armSwappedRide(String id) {
    stopCancellationWatcher();
    stopChatNotifications();
    stopCallListener();
    _pendingRequestRideId = null;
    _acceptedRideId = id;
    _rememberActiveRide(id);
    offerWindows.forget(id);
    startChatNotifications(id);
    startCallListener();
    startCancellationWatcher(id);
    _startArsbTelemetry(id);
    hydratePassenger(id);
  }

  /// The `swap_offer` frame: the other car's rider is offered to this driver
  /// for a short window. Frames with no ride, or already out of time, are
  /// ignored; a newer offer replaces the one on screen.
  void onSwapOfferFrame(Map<String, dynamic> frame) {
    final offer = SwapOffer.tryParse(frame);
    if (offer == null) return;
    _showSwapOffer(offer);
  }

  void _showSwapOffer(SwapOffer offer) {
    final left = offer.remainingAt(DateTime.now());
    if (left <= Duration.zero) return;
    swapOffer.value = offer;
    swapAccepting.value = false;
    _swapOfferTimer?.cancel();
    _swapOfferTimer = Timer(left, () => dismissSwapOffer(offer.rideId));
  }

  /// Reads GET /driver-rides/swap-offer and shows what is waiting (a push that
  /// arrived without its details, a cold start, coming back to the app). Nothing
  /// pending, an old API, or an offer already on screen for that ride: no
  /// change.
  Future<void> checkSwapOffer() async {
    final offer = await RideSwapApi.pendingOffer();
    if (offer == null || swapOffer.value?.rideId == offer.rideId) return;
    _showSwapOffer(offer);
  }

  /// A `swap_offer` push with full details: shown like the socket frame, but
  /// an offer for the same ride already on screen is left alone.
  void onSwapOfferPush(Map<String, dynamic> data) {
    final offer = SwapOffer.tryParse(data);
    if (offer == null || swapOffer.value?.rideId == offer.rideId) return;
    _showSwapOffer(offer);
  }

  /// Drops the swap offer for [rideId] (timeout, decline, expired). No call.
  void dismissSwapOffer(String rideId) {
    if (swapOffer.value?.rideId != rideId) return;
    _swapOfferTimer?.cancel();
    _swapOfferTimer = null;
    swapOffer.value = null;
    swapAccepting.value = false;
  }

  /// Accept on the swap offer: POST /driver-rides/{id}/swap/accept. On
  /// success the ride is the active ride (the normal ride_assigned state);
  /// the caller moves the screen to the pickup. Needs a connection.
  Future<bool> acceptSwapOffer(String rideId) async {
    final offer = swapOffer.value;
    if (offer == null || offer.rideId != rideId || swapAccepting.value) {
      return false;
    }
    if (OfflineLayer.shouldSaveTaps) {
      _needsConnection(
        'Accept needs a connection',
        'Tap Accept again when you\'re back online.',
      );
      return false;
    }
    swapAccepting.value = true;
    final res = await RideSwapApi.accept(rideId);
    swapAccepting.value = false;
    if (res.isOk) return _adoptSwapAccepted(rideId, res.body);
    if (res.kind == SwapCallKind.network) {
      RidenSnackbar.error(title: 'Error!', message: res.message);
      return false; // the card stays until its window closes
    }
    dismissSwapOffer(rideId);
    if (res.kind == SwapCallKind.expired) {
      RidenSnackbar.warning(
        title: 'Offer expired',
        message: swapOfferExpiredMessage,
      );
    } else {
      RidenSnackbar.error(title: 'Error!', message: res.message);
    }
    return false;
  }

  Future<bool> _adoptSwapAccepted(String rideId, String body) async {
    final booking = _bookingFromBody(body);
    dismissSwapOffer(rideId);
    if (booking != null) {
      _currentBooking.value = booking;
      _currentBooking.refresh();
      _updateMapMarkers(booking);
    } else {
      await fetchActiveBooking();
      final b = _currentBooking.value;
      if (b == null || _rideKey(b) != rideId) return false;
    }
    _armSwappedRide(rideId);
    return true;
  }

  /// Decline on the swap offer: POST /driver-rides/{id}/swap/decline (no
  /// penalty); the card is dismissed either way.
  Future<void> declineSwapOffer(String rideId) async {
    if (swapOffer.value?.rideId != rideId) return;
    dismissSwapOffer(rideId);
    await RideSwapApi.decline(rideId);
  }

  /// The `ride_swapped_away` frame `{ride_id, message}`: this driver's rider
  /// got into another Riden car. Only the ride on screen matters. It is
  /// cleared like a rider cancel, but with no cancel sound, no cancel alert
  /// and no earnings or fee UI; a banner says what happened.
  void onRideSwappedAwayFrame(Map<String, dynamic> frame) {
    final rideId = frame['ride_id']?.toString() ?? '';
    if (!_isOnScreenRide(rideId)) return;
    final notice = SwapAwayNotice(
      rideId: rideId,
      riderFirstName: _currentRiderFirstName(),
    );
    stopCancellationWatcher();
    stopChatNotifications();
    stopCallListener();
    _currentBooking.value = null;
    _clearBookingMarkers();
    waitingFeeNotice.value = null;
    _forgetActiveRide(); // telemetry + voice end with the ride
    swapAwayNotice.value = notice;
    _swapNoticeTimer?.cancel();
    _swapNoticeTimer = Timer(swapNoticeDuration, () {
      if (swapAwayNotice.value == notice) swapAwayNotice.value = null;
    });
    swappedAwayAlert.value = rideId;
  }

  void _resetSwapState() {
    _swapOfferTimer?.cancel();
    _swapNoticeTimer?.cancel();
    swapOffer.value = null;
    swapAccepting.value = false;
    swapAwayNotice.value = null;
    swappedAwayAlert.value = null;
    _swapStarted = false;
  }

  Future<bool> completeRideFastApi(String rideId, {bool canAsk = true}) async {
    // The UI always runs Start Ride (with the pickup PIN when the market
    // enforces it) before Drop Off, so no silent /start here: that call
    // bypassed the PIN, finalised the waiting fee and marked a not-yet-
    // started ride STARTED behind the driver's back.
    if (OfflineLayer.shouldSaveTaps) {
      return _saveTap(QueuedKind.complete, rideId);
    }
    final completed = await _statusWithTripCheck(
      ApiConstants.completeRideEndpoint(rideId),
      'completed',
      canAsk: canAsk,
    );
    if (!completed && _networkFailure) {
      return _saveTap(QueuedKind.complete, rideId);
    }
    if (completed) {
      lastCompletion.value = RideCompletion.fromBody(
        rideId,
        lastRideStatusBody,
      );
      // The Phase 1 "Trip complete" screen shows these same earnings itself;
      // a toast on top would say it twice.
      if (!(FeatureFlags.tripCompleteCountUp && lastCompletion.value != null)) {
        _showEarningsSnack(lastRideStatusBody, fallbackTitle: 'Ride Completed');
      }
      _forgetActiveRide();
      stopCancellationWatcher();
      stopCallListener();
      stopChatNotifications();
      _watchDriveReport(rideId);
      _refreshEarnings();
    }
    return completed;
  }

  /// A ride just finished: pull the new totals so the Home header shows the
  /// updated figure without waiting for the next go-online.
  void _refreshEarnings() {
    try {
      if (Get.isRegistered<EarningController>()) {
        unawaited(Get.find<EarningController>().fetchEarnings());
      }
    } catch (_) {}
  }

  /// The post-drive safety report is made a couple of minutes after a ride. Wait
  /// for it quietly in the background; when it lands the driver gets a small
  /// "report ready" banner (never a screen that takes over), and the trip's
  /// detail sheet keeps a way in. Stops by itself when ready, after ~5 minutes,
  /// or at logout. Does nothing while FeatureFlags.driveReport is off.
  void _watchDriveReport(String rideId) {
    if (rideId.isEmpty || rideId == '0') return;
    try {
      DriveReportService.I.watchIfEnabled(rideId);
    } catch (_) {}
  }

  /// "You earned C$15.25." (+ "Tip: C$2.00." when the rider already
  /// tipped): the driver's own money only, server-computed. Never the
  /// passenger's fare, a commission or a percentage (Amendment 3).
  void _showEarningsSnack(
    Map<String, dynamic>? body, {
    required String fallbackTitle,
  }) {
    final msg = earningsMessage(body);
    RidenSnackbar.success(
      title: fallbackTitle,
      message: msg ?? 'Ride status updated to completed.',
    );
  }

  /// The completion / end-early sentence for a ride-action [body]
  /// (`driver_earning`, `tip`, `currency`); null without `driver_earning`.
  @visibleForTesting
  static String? earningsMessage(Map<String, dynamic>? body) {
    final earned = _numOf(body?['driver_earning']);
    if (earned == null) return null;
    final cur = body?['currency']?.toString();
    final tip = _numOf(body?['tip']) ?? _numOf(body?['tip_amount']);
    var msg = 'You earned ${_fmtMoney(earned, cur)}.';
    if (tip != null && tip > 0) msg += ' Tip: ${_fmtMoney(tip, cur)}.';
    return msg;
  }

  static double? _numOf(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v.trim());
    return null;
  }

  /// Ends an in-progress ride early with a required reason (driver side).
  /// POST /driver-rides/{id}/end-early {reason}
  /// Driver taps X on an offer: POST /driver-rides/{id}/decline so the
  /// backend offers it to the next driver now rather than after the offer
  /// timeout. Best-effort — the card is dismissed either way.
  Future<void> declineRide(String rideId) async {
    final token = Get.find<AuthController>().token.value;
    if (token.isEmpty || rideId.isEmpty || rideId == '0') return;
    offerWindows.forget(rideId);
    try {
      await authedPost(
        Uri.parse(ApiConstants.declineRideEndpoint(rideId)),
        timeout: const Duration(seconds: 6),
      );
    } catch (_) {}
    _pendingRequestRideId = null;
    _currentBooking.value = null;
    _currentAssignments = [];
    _currentAssignmentIndex = 0;
    MapCacheService().endPreview(); // declined: follow the car again
  }

  static String _rideKey(BookingModel b) => b.stringId ?? b.id.toString();

  /// The pre-SOS-program report (DriverSos uses it against an older server):
  /// on a ride POST /driver-rides/{id}/sos, otherwise (or when that route is
  /// missing) POST /sos/report. Never throws; returns whether Riden was told.
  Future<bool> reportDriverSos({String reason = 'Emergency button'}) {
    final pos = Get.isRegistered<LocationController>()
        ? Get.find<LocationController>().currentPosition
        : null;
    final ride = _currentBooking.value;
    final rideId = ride == null || ride.isOpenRequest ? null : _rideKey(ride);
    return DriverSosApi().legacyReport(
      rideId: rideId,
      fix: pos == null
          ? null
          : SosFix(latitude: pos.latitude, longitude: pos.longitude),
      reason: reason,
      timeout: const Duration(seconds: 15),
    );
  }

  /// Drops an open-list request card locally, without telling the server.
  /// Used when its countdown runs out on a ride that was never offered to
  /// this driver specifically: declining would hide that ride from them for
  /// good (declined_driver_ids), which is only right for a targeted offer.
  void dismissOpenRequest(String rideId) {
    final cur = _currentBooking.value;
    if (cur == null || (cur.stringId ?? cur.id.toString()) != rideId) return;
    _pendingRequestRideId = null;
    _currentBooking.value = null;
    MapCacheService().endPreview();
  }

  /// Socket `ride_offer_expired`: our offer window closed — drop the card
  /// and pull the list again.
  void onOfferExpired(String rideId, [String reason = '']) {
    offerWindows.forget(rideId);
    final cur = _currentBooking.value;
    if (cur != null &&
        cur.isOpenRequest &&
        (cur.stringId ?? cur.id.toString()) == rideId) {
      _pendingRequestRideId = null;
      _currentBooking.value = null;
      MapCacheService().endPreview();
      // `reason` from the frame: timeout | declined (the matcher moved on),
      // cancelled (the rider cancelled), expired (the request ran out).
      RidenSnackbar.warning(
        title: reason == 'cancelled' ? 'Request cancelled' : 'Offer expired',
        message: switch (reason) {
          'cancelled' => 'The passenger cancelled this request.',
          'expired' => 'This request expired.',
          _ => 'That request went to another driver.',
        },
      );
    }
    fetchAvailableRides();
  }

  /// The route-change banner on screen, or null. Set by [onRouteUpdated];
  /// clears itself after [routeBannerFor] or when the driver closes it.
  final Rxn<RouteChangeAnnouncement> routeBanner =
      Rxn<RouteChangeAnnouncement>();
  Timer? _routeBannerTimer;
  static const Duration routeBannerFor = Duration(seconds: 10);

  void showRouteBanner(RouteChangeAnnouncement a) {
    _routeBannerTimer?.cancel();
    routeBanner.value = a;
    _routeBannerTimer = Timer(routeBannerFor, dismissRouteBanner);
  }

  void dismissRouteBanner() {
    _routeBannerTimer?.cancel();
    _routeBannerTimer = null;
    routeBanner.value = null;
  }

  /// The rider added a stop, removed one or changed the destination (a
  /// socket frame, the push, or the poll's catch-up — de-duplicated by
  /// [RouteChangeInbox]). With [announce], the banner says what changed and
  /// the alert sound plays; either way the ride is re-read so the sheet, the
  /// stop list, the route and the estimate all match. Logs ids only.
  Future<void> onRouteUpdated(
    Map<String, dynamic> p, {
    bool announce = true,
  }) async {
    final current = _currentBooking.value;
    final id = current?.stringId ?? '';
    if (current == null || id.isEmpty || p['ride_id']?.toString() != id) {
      return;
    }
    if (current.isOpenRequest) {
      // Still an offer: refresh the card in place instead.
      onOfferUpdated(p);
      return;
    }
    // The frame's re-quoted net estimate, until the re-read below lands.
    final estimate = _numOf(p['driver_earning_estimate']);
    if (estimate != null) {
      current.driverEarningEstimate = estimate;
      current.driverEarningEstimateDelta = _numOf(
        p['driver_earning_estimate_delta'],
      );
      _currentBooking.refresh();
    }
    // The new destination's curb (or none), until the re-read below lands.
    if (DropoffSpot.rideJsonHasKeys(p)) {
      current.dropoffSpot = DropoffSpot.fromRideJson(p);
      _currentBooking.refresh();
    }
    final kind = RouteChangeKind.of(p);
    debugPrint('[route] $id ${kind.name} announce=$announce');
    if (announce) {
      showRouteBanner(
        RouteChangeAnnouncement(
          rideId: id,
          kind: kind,
          detail: routeChangeDetail(p, kind),
          at: DateTime.now(),
        ),
      );
      _notice(RidenSnackbar.playSound);
    }
    final detail = await _fetchRideDetail(id);
    if (_currentBooking.value?.stringId != id) return;
    if (detail != null) {
      await _applyRide(Map<String, dynamic>.from(detail));
      return;
    }
    // Re-read failed: the frame's own stop list and drop-off (already the
    // curb at a venue) are better than none.
    final frameLat = _numOf(p['dropoff_lat']);
    final frameLng = _numOf(p['dropoff_lng']);
    final movedDropoff =
        frameLat != null &&
        frameLng != null &&
        (frameLat != 0 || frameLng != 0) &&
        (frameLat != current.dropoffLat || frameLng != current.dropoffLng);
    if (movedDropoff) {
      final curb = current.dropoffSpot;
      final address = p['dropoff_address']?.toString().trim() ?? '';
      current.updateDestinationLocation(
        latitude: frameLat,
        longitude: frameLng,
        title: address.isEmpty ? current.destinationTitle : address,
        address: address.isEmpty ? current.destinationAddress : address,
      );
      // updateDestinationLocation dropped the old point's curb; the frame's
      // (set above) belongs to this new point.
      if (DropoffSpot.rideJsonHasKeys(p)) current.dropoffSpot = curb;
    }
    if (p['stops'] is List || movedDropoff) {
      if (p['stops'] is List) {
        current.stops = RideStopModel.listFrom(p['stops']);
      }
      _currentBooking.refresh();
      try {
        await Get.find<TrackingService>().applyRouteChange(current);
      } catch (_) {}
    }
  }

  /// The banner's second line for a change [p] of [kind]. Calm and short:
  /// what changed, then the driver's new net estimate and its change when
  /// the frame carries one ("… · Est. earnings now C$24.50 (+C$2.10)").
  /// Never the rider's new total (Amendment 3).
  static String routeChangeDetail(
    Map<String, dynamic> p,
    RouteChangeKind kind,
  ) {
    final base = _routeChangeWhat(p, kind);
    final notice = RouteChangeNotice.tryParse(p);
    return notice == null ? base : '$base · ${notice.message}';
  }

  static String _routeChangeWhat(Map<String, dynamic> p, RouteChangeKind kind) {
    String short(Object? v) => (v?.toString() ?? '').split(',').first.trim();
    switch (kind) {
      case RouteChangeKind.destinationChanged:
        final dest = p['new_destination'];
        final address = short(dest is Map ? dest['address'] : dest);
        final drop = address.isNotEmpty ? address : short(p['dropoff_address']);
        // "… · Departures · Level 2" when the new destination is a venue curb.
        final curb = DropoffSpot.fromRideJson(p).spotLine;
        if (drop.isEmpty) {
          return curb == null ? 'Navigation updated.' : 'Now going to $curb';
        }
        return curb == null ? 'Now going to $drop' : 'Now going to $drop · $curb';
      case RouteChangeKind.stopAdded:
        final n = p['stops'] is List ? (p['stops'] as List).length : 0;
        return n > 1 ? '$n stops on this trip now.' : 'Navigation updated.';
      case RouteChangeKind.stopRemoved:
      case RouteChangeKind.other:
        return 'Navigation updated.';
    }
  }

  // ── offer (not yet accepted) ─────────────────────────────────────────

  /// Stops from `ride_offer` frames by ride id, for an offer whose
  /// `/available` entry doesn't carry them (yet).
  final Map<String, List<RideStopModel>> _offerFrameStops = {};

  /// The ride id whose offer card shows "Route updated", or null.
  final Rxn<String> offerRouteUpdated = Rxn<String>();
  Timer? _offerUpdatedTimer;

  /// Scheduled pickup times (`scheduled_at`) from `ride_offer` frames /
  /// pushes by ride id, for an offer whose `/available` row lacks it.
  final Map<String, DateTime> _offerFrameScheduledAt = {};

  /// The precise pickup (`pickup.place_name` / `road` / `kind` / `note`
  /// and the venue spot's `venue_name` / `spot_*`) from `ride_offer` frames / pushes by ride id, for an offer whose
  /// `/available` row lacks it.
  final Map<String, PickupSpot> _offerFramePickup = {};

  /// The drop-off curb (`dropoff.venue_name` / `spot_*`) from `ride_offer`
  /// frames / pushes by ride id, for an offer whose `/available` row lacks it.
  final Map<String, DropoffSpot> _offerFrameDropoff = {};

  /// A `ride_offer` frame (or push): remember its stops (when it has any)
  /// and its scheduled pickup time (when it is a scheduled ride).
  void recordOfferStops(Map<String, dynamic> p) {
    final id = p['ride_id']?.toString() ?? '';
    if (id.isEmpty) return;
    final scheduledAt = ScheduledPickup.parse(p['scheduled_at']);
    if (scheduledAt != null) _offerFrameScheduledAt[id] = scheduledAt;
    final spot = PickupSpot.fromOfferPickup(
      p['pickup'],
      driverNote: p['driver_note'],
    );
    if (spot.hasAny) _offerFramePickup[id] = spot;
    final curb = DropoffSpot.fromOfferDropoff(p['dropoff']);
    if (curb.hasAny) {
      _offerFrameDropoff[id] = curb;
    } else if (p['dropoff'] != null) {
      // A frame with a drop-off and no curb: the destination is not (or no
      // longer) at a venue.
      _offerFrameDropoff.remove(id);
    }
    if (p['stops'] is! List) return;
    _offerFrameStops[id] = RideStopModel.listFrom(p['stops']);
  }

  /// [booking] with the frame's stops when `/available` sent none, and the
  /// frame's scheduled pickup time when the row has none.
  BookingModel _withFrameStops(BookingModel booking) {
    final id = booking.stringId ?? '';
    final frame = _offerFrameStops[id];
    if (booking.stops.isEmpty && frame != null && frame.isNotEmpty) {
      booking.stops = frame;
    }
    booking.scheduledAt ??= _offerFrameScheduledAt[id];
    final spot = _offerFramePickup[id];
    if (spot != null) booking.pickupSpot = booking.pickupSpot.withFallback(spot);
    final curb = _offerFrameDropoff[id];
    if (curb != null) booking.dropoffSpot = booking.dropoffSpot.withFallback(curb);
    return booking;
  }

  @visibleForTesting
  BookingModel withOfferFrame(BookingModel booking) => _withFrameStops(booking);

  /// Socket `ride_offer_updated`: the rider changed the route of the offer
  /// on screen. The card refreshes in place (stops, destination, estimate) with a
  /// "Route updated" highlight; `/available` is then re-read for the rest.
  void onOfferUpdated(Map<String, dynamic> p) {
    final id = p['ride_id']?.toString() ?? '';
    final cur = _currentBooking.value;
    if (id.isEmpty) return;
    recordOfferStops(p);
    if (cur == null || cur.stringId != id || !cur.isOpenRequest) return;
    debugPrint('[offer] $id route updated');
    if (p['stops'] is List) cur.stops = RideStopModel.listFrom(p['stops']);
    // The API sends `dropoff: {latitude, longitude, address}` on this frame;
    // `new_destination` / `dropoff_address` are the route-update spellings.
    final dropoff = p['dropoff'];
    final dest = p['new_destination'];
    final address =
        (dropoff is Map ? dropoff['address'] : null) ??
        (dest is Map ? dest['address'] : null) ??
        p['dropoff_address'] ??
        p['destination_address'];
    if (address != null && address.toString().trim().isNotEmpty) {
      cur.destinationAddress = address.toString();
    }
    // The (new) destination's curb, or none: the frame's drop-off is the
    // whole truth about it.
    if (dropoff != null) cur.dropoffSpot = DropoffSpot.fromOfferDropoff(dropoff);
    // The re-quoted net estimate (never a fare key, even from an older
    // server) and how much it moved.
    final offer = p['driver_offer'];
    final next =
        _numOf(p['driver_earning_estimate']) ??
        (offer is Map ? _numOf(offer['estimated_driver_earning']) : null);
    if (next != null) {
      final before =
          cur.driverEarningEstimate ?? cur.driverOffer?.estimatedDriverEarning;
      cur.driverEarningEstimateDelta =
          _numOf(p['driver_earning_estimate_delta']) ??
          (before == null ? null : next - before);
      cur.driverEarningEstimate = next;
    }
    offerRouteUpdated.value = id;
    _offerUpdatedTimer?.cancel();
    _offerUpdatedTimer = Timer(const Duration(seconds: 8), () {
      if (offerRouteUpdated.value == id) offerRouteUpdated.value = null;
    });
    _currentBooking.refresh();
    _notice(RidenSnackbar.playSound);
    fetchAvailableRides();
  }

  /// A cheap fingerprint of the route, to notice an offer whose route
  /// changed between two `/available` reads.
  static String _routeKey(BookingModel b) =>
      '${b.dropoffLat.toStringAsFixed(5)},${b.dropoffLng.toStringAsFixed(5)}|'
      '${b.stops.map((s) => '${s.lat.toStringAsFixed(5)},${s.lng.toStringAsFixed(5)}').join(';')}';

  /// Stop arrive / depart / skip calls (id routes, index fallback). Tests
  /// swap it.
  StopProgressApi stopProgress = StopProgressApi();

  /// Sends one stop action for the ride on screen and applies the result.
  /// Logs the ride id, stop index and outcome only.
  Future<bool> _stopAction(
    String rideId,
    int index,
    StopAction action, {
    String? reason,
  }) async {
    final current = _currentBooking.value;
    if (current == null) return false;
    final key = 'stop:$rideId:$index:${action.wire}';
    if (!_inFlightRideActions.add(key)) return false;
    try {
      final result = await stopProgress.send(
        rideId,
        current.stops,
        index,
        action,
        reason: reason,
      );
      debugPrint(
        '[stops] $rideId #$index ${action.wire} -> ${result.status.name}',
      );
      switch (result.status) {
        case StopProgressStatus.ok:
          final ride = result.ride;
          if (ride != null) {
            await _applyRide(ride);
          } else {
            await _rereadRide(rideId);
          }
          return true;
        case StopProgressStatus.outOfOrder:
          // The server is ahead of the screen (or the screen is ahead of
          // the server): re-read, then name the stop to do first.
          await _rereadRide(rideId);
          final next = StopProgressApi.describeStop(
            _currentBooking.value?.stops ?? current.stops,
            result.nextStopId,
          );
          _notice(
            () => RidenSnackbar.warning(
              title: 'Finish the earlier stop first',
              message: next == null ? 'Stops go in order.' : 'Next: $next',
            ),
          );
          return false;
        case StopProgressStatus.conflict:
          await _rereadRide(rideId);
          _notice(
            () => RidenSnackbar.warning(
              title: 'Stop already updated',
              message: result.message ?? 'Your stop list has been refreshed.',
            ),
          );
          return false;
        case StopProgressStatus.unsupported:
          stopSkipSupported = false;
          _notice(
            () => RidenSnackbar.warning(
              title: "Can't skip stops yet",
              message: 'Drive to the stop, or end the trip early.',
            ),
          );
          return false;
        case StopProgressStatus.failed:
          _notice(
            () => RidenSnackbar.error(
              title: 'Stop not updated',
              message: result.httpStatus == null
                  ? 'Connection error.'
                  : (result.message ?? 'Please try again.'),
            ),
          );
          return false;
      }
    } finally {
      _inFlightRideActions.remove(key);
    }
  }

  /// A snackbar that can't take the ride flow down with it (no overlay yet,
  /// a test without ScreenUtil).
  static void _notice(void Function() show) {
    try {
      show();
    } catch (_) {}
  }

  /// False once the server said it has no skip route (older API): the Skip
  /// button hides for the rest of the session.
  bool stopSkipSupported = true;

  /// Puts a ride payload (a write response or a re-read) on screen and
  /// redraws the route through whatever stops are still ahead.
  Future<void> _applyRide(Map<String, dynamic> ride) async {
    final updated = BookingModel.fromJson(ride);
    final current = _currentBooking.value;
    if (current != null && _rideKey(current) == _rideKey(updated)) {
      updated.keepPickupSpotFrom(current);
      updated.keepDropoffSpotFrom(current);
      if (_pickupLocationOverrideRideId == _rideKey(current)) {
        updated.updatePickupLocation(
          latitude: current.pickupLat,
          longitude: current.pickupLng,
          title: current.pickupTitle,
          address: current.pickupAddress,
        );
      } else if (updated.pickupLat == current.pickupLat &&
          updated.pickupLng == current.pickupLng &&
          (updated.pickupAddress.trim().isEmpty ||
              updated.pickupAddress.toLowerCase().contains('pickup'))) {
        updated.pickupTitle = current.pickupTitle;
        updated.pickupAddress = current.pickupAddress;
      }
      if (_destinationLocationOverrideRideId == _rideKey(current)) {
        updated.updateDestinationLocation(
          latitude: current.dropoffLat,
          longitude: current.dropoffLng,
          title: current.destinationTitle,
          address: current.destinationAddress,
        );
      } else if (updated.dropoffLat == current.dropoffLat &&
          updated.dropoffLng == current.dropoffLng &&
          (updated.destinationAddress.trim().isEmpty ||
              updated.destinationAddress.toLowerCase().contains(
                'destination',
              ))) {
        updated.destinationTitle = current.destinationTitle;
        updated.destinationAddress = current.destinationAddress;
      }
    }
    if (current != null && updated.passenger.name.isEmpty) {
      updated.passenger = current.passenger;
    }
    if (current != null && updated.driverOffer == null) {
      updated.driverOffer = current.driverOffer;
    }
    if (current != null && _rideKey(current) == _rideKey(updated)) {
      updated.scheduledAt ??= current.scheduledAt;
    }
    _currentBooking.value = updated;
    _currentBooking.refresh();
    try {
      await Get.find<TrackingService>().applyRouteChange(updated);
    } catch (_) {}
  }

  /// Re-reads the on-screen ride from the server (no-op for another ride).
  Future<void> rereadRide(String rideId) => _rereadRide(rideId);

  Future<void> _rereadRide(String rideId) async {
    final detail = await _fetchRideDetail(rideId);
    if (detail == null) return;
    final cur = _currentBooking.value;
    if (cur == null || (cur.stringId ?? '') != rideId) return;
    await _applyRide(Map<String, dynamic>.from(detail));
  }

  /// A ride action lost a race (409 RIDE_STATE_CHANGED): the ride moved
  /// server-side between the server's read and its write, usually because
  /// the passenger cancelled. Re-read instead of leaving the stale screen
  /// up: the on-screen ride is put back on screen as the server has it and,
  /// if it is over, closed the way the cancellation watcher closes it; with
  /// no live ride on screen (a lost accept) the offer list is reloaded.
  Future<void> _refreshAfterStateChange(String rideId) async {
    try {
      if (_isOnScreenRide(rideId)) {
        await _rereadRide(rideId);
        await _checkRideEnding(rideId);
      } else {
        await fetchAvailableRides();
      }
    } catch (e) {
      // ignore: avoid_print
      debugLog('[ride-state] refresh $rideId failed: $e');
    }
  }

  void _announceStateChanged() => RidenSnackbar.warning(
    title: 'Ride updated',
    message: rideStateChangedMessage,
  );

  /// Driver reached stop [index].
  Future<bool> arriveAtStop(String rideId, int index) =>
      _stopAction(rideId, index, StopAction.arrive);

  /// Driver left stop [index].
  Future<bool> departStop(String rideId, int index) =>
      _stopAction(rideId, index, StopAction.depart);

  /// Driver skips stop [index] (not reached yet) for [reason]; the rider is
  /// told by the server.
  Future<bool> skipStop(String rideId, int index, String reason) =>
      _stopAction(rideId, index, StopAction.skip, reason: reason);

  static String _fmtMoney(double v, String? currency) =>
      formatMoney(v, currency);

  /// "Ride ended early (3.2 km). You earned C$8.10." — the driver's
  /// `driver_earning` when the response sends it; never the fare.
  @visibleForTesting
  static String endEarlyMessage(Map<String, dynamic> body) {
    final km = _numOf(body['actual_distance_km']);
    final head =
        'Ride ended early${km != null ? ' (${km.toStringAsFixed(1)} km)' : ''}.';
    final earned = earningsMessage(body);
    return earned == null ? head : '$head $earned';
  }

  Future<bool> endRideEarly(String rideId, String reason) async {
    final authController = Get.find<AuthController>();
    final token = authController.token.value;
    if (token.isEmpty) {
      RidenSnackbar.error(title: 'Auth Error', message: 'Not authenticated.');
      return false;
    }
    final endpoint = ApiConstants.endRideEarlyEndpoint(rideId);
    if (!_inFlightRideActions.add(endpoint)) return false;
    // End-early only applies once the trip is STARTED; before that the
    // driver cancels instead (cancelRide). No silent /start here either.
    var stateChanged = false;
    try {
      http.Response response;
      try {
        response = await authedPost(
          Uri.parse(endpoint),
          body: json.encode({'reason': reason}),
          timeout: const Duration(seconds: 10),
        );
      } catch (e) {
        debugLog('Error ending ride early: $e');
        // The POST may have reached the server and succeeded even though the
        // response was lost. Re-check (bounded, skipped offline) before
        // declaring failure — the in-flight mark is still held, so the 5s
        // watcher can't race in meanwhile.
        if (await _reconcileEndEarlyAfterNetworkError(rideId)) return true;
        RidenSnackbar.error(title: 'Error!', message: 'Connection error.');
        return false;
      }
      if (response.statusCode == 200 || response.statusCode == 201) {
        Map<String, dynamic>? body;
        try {
          final decoded = json.decode(response.body);
          if (decoded is Map) body = Map<String, dynamic>.from(decoded);
        } catch (_) {}
        _safely(
          'end-early success',
          () => _onRideEndedEarlySuccess(rideId, body),
        );
        return true;
      }
      final err = ApiError.rideAction(
        response.body,
        'Server error: ${response.statusCode}',
      );
      if (err.isRideStateChanged) {
        stateChanged = true;
        _announceStateChanged();
      } else {
        RidenSnackbar.error(title: 'Error!', message: err.message);
      }
      return false;
    } finally {
      _inFlightRideActions.remove(endpoint);
      // After the in-flight mark is gone: the re-read's ending check skips
      // while any ride action is in flight.
      if (stateChanged) await _refreshAfterStateChange(rideId);
    }
  }

  /// Runs a post-success UI/cleanup helper. The action already succeeded on
  /// the server, so a failure in the helper is logged, never treated as a
  /// network error (which would reconcile / toast / queue a second time).
  void _safely(String what, void Function() fn) {
    try {
      fn();
    } catch (e) {
      debugLog('[ride-status] $what helper failed: $e');
    }
  }

  /// Shared by the normal 200/201 response and
  /// [_reconcileEndEarlyAfterNetworkError] so both paths produce the same
  /// cleanup. [reconciled] means the response was lost and the ride was
  /// re-read instead: that payload has no early-end fare fields, so the
  /// message is neutral, no completion is built from it, and earnings come
  /// from the normal fetch.
  void _onRideEndedEarlySuccess(
    String rideId,
    Map<String, dynamic>? body, {
    bool reconciled = false,
  }) {
    var note = 'Ride ended early.';
    RideCompletion? done;
    if (reconciled) {
      note = 'Trip ended';
    } else if (body != null) {
      try {
        note = endEarlyMessage(body);
        done = RideCompletion.fromBody(rideId, body);
      } catch (_) {}
    }
    lastCompletion.value = done;
    _forgetActiveRide();
    stopCancellationWatcher();
    stopCallListener();
    stopChatNotifications();
    _watchDriveReport(rideId);
    _refreshEarnings();
    RidenSnackbar.success(title: 'Ride Ended', message: note);
  }

  /// Re-reads [rideId] (bounded, parallel, skipped offline) and, if its
  /// status is already 'ended_early', treats the just-caught network error as
  /// the success it actually was. See _reconcileAfterNetworkError for the
  /// matching Arrive/Start/Complete logic.
  Future<bool> _reconcileEndEarlyAfterNetworkError(String rideId) async {
    if (rideId.isEmpty) return false;
    try {
      final data = await _reconcileRead(rideId);
      if (data == null) return false;
      if ((data['status']?.toString() ?? '') != 'ended_early') return false;
      debugLog(
        '[ride-status] $rideId reconciled end-early after network error',
      );
    } catch (e) {
      debugLog('[ride-status] $rideId end-early reconcile check failed: $e');
      return false;
    }
    _safely(
      'end-early reconcile',
      () => _onRideEndedEarlySuccess(rideId, null, reconciled: true),
    );
    return true;
  }

  /// Parsed body of the last successful ride-status POST — the updated
  /// ride object, carrying the driver's server-computed money fields
  /// (driver_earning / driver_earning_estimate, tip, currency).
  Map<String, dynamic>? lastRideStatusBody;

  Future<bool> _updateRideStatus(
    String endpoint,
    String statusName, {
    bool silent = false,
    Map<String, dynamic>? body,
    Map<String, String>? headers,
  }) async {
    final authController = Get.find<AuthController>();
    final token = authController.token.value;
    _lastStatusNetworkError = false;

    if (token.isEmpty) {
      if (!silent) {
        RidenSnackbar.error(title: 'Auth Error', message: 'Not authenticated.');
      }
      return false;
    }

    if (!_inFlightRideActions.add(endpoint)) {
      // Same ride+action already in flight — a duplicate tap or a second tap
      // target racing the first. Drop it quietly rather than sending it to
      // the backend, which would just reject it as a no-op status change.
      return false;
    }

    var stateChanged = false;
    try {
      http.Response response;
      try {
        // authedPost: polling is paused during a ride, so this is often the
        // first call after the access token expired — refresh and retry once
        // instead of failing Arrive/Start/Complete on a 401.
        response = await authedPost(
          Uri.parse(endpoint),
          body: body == null ? null : json.encode(body),
          timeout: const Duration(seconds: 10),
          headers: headers,
        );
      } catch (e) {
        debugLog('Error updating ride status: $e');
        return await _onRideStatusNetworkError(
          endpoint,
          statusName,
          silent,
          withPin: body?.containsKey('pin') ?? false,
        );
      }

      // Diagnostic (debug builds only): status code, never the body.
      debugLog(
        '[ride-status] POST $endpoint ($statusName) -> ${response.statusCode}',
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        // FastAPI returns the updated ride object directly on success.
        Map<String, dynamic>? ride;
        try {
          ride = json.decode(response.body) as Map<String, dynamic>;
        } catch (_) {
          ride = null;
        }
        _safely(
          'status success',
          () => _onRideStatusUpdateSuccess(endpoint, statusName, silent, ride),
        );
        return true;
      } else {
        final err = ApiError.rideAction(
          response.body,
          'Server error: ${response.statusCode}',
        );
        _lastStatusCode = response.statusCode;
        _lastStatusError = err.message;
        _lastStatusErrorCode = err.code;
        _lastStatusBody = response.body;
        _lastStatusStateChanged = err.isRideStateChanged;
        // "Cannot change STARTED to STARTED": an earlier tap whose reply was
        // lost already did this. Re-read the ride; if it is already where
        // this action leads, it is the success it was, not an error toast.
        if ((response.statusCode == 400 || response.statusCode == 409) &&
            !err.isRideStateChanged &&
            err.code != tripCheckConfirmCode &&
            await _reconcileAfterNetworkError(endpoint, statusName, silent)) {
          return true;
        }
        if (err.isRideStateChanged) {
          stateChanged = true;
          if (!silent) _announceStateChanged();
        } else if (!silent && err.code != tripCheckConfirmCode) {
          RidenSnackbar.error(
            title: HosCodes.title(err.code) ?? 'Error!',
            message: err.message,
          );
        }
        return false;
      }
    } finally {
      _inFlightRideActions.remove(endpoint);
      // After the in-flight mark is gone: the re-read's ending check skips
      // while any ride action is in flight.
      if (stateChanged) {
        await _refreshAfterStateChange(_rideIdFromEndpoint(endpoint));
      }
    }
  }

  /// A ride action the server may want double checked: when the locations
  /// don't line up it answers with a question, and the driver's "yes" repeats
  /// the request. "No" returns false with [_lastStatusErrorCode] still
  /// [tripCheckConfirmCode]. [canAsk] false (the car) is never questioned.
  Future<bool> _statusWithTripCheck(
    String endpoint,
    String statusName, {
    bool silent = false,
    bool canAsk = true,
  }) async {
    _lastStatusErrorCode = '';
    final done = await _updateRideStatus(
      endpoint,
      statusName,
      silent: silent,
      headers: canAsk ? const {tripCheckHeader: tripCheckCanAsk} : null,
    );
    if (done || _lastStatusErrorCode != tripCheckConfirmCode) return done;
    final question = TripCheckQuestion.fromBody(_lastStatusBody);
    if (question == null || !await _promptTripCheck(question)) return false;
    _lastStatusErrorCode = '';
    return _updateRideStatus(
      endpoint,
      statusName,
      silent: silent,
      headers: const {tripCheckHeader: tripCheckConfirmed},
    );
  }

  /// Replaces the trip check dialog in tests.
  @visibleForTesting
  Future<bool> Function(TripCheckQuestion question)? tripCheckPrompt;

  Future<bool> _promptTripCheck(TripCheckQuestion question) async {
    final prompt = tripCheckPrompt;
    if (prompt != null) return prompt(question);
    final answer = await Get.dialog<bool>(
      TripCheckDialog(question: question),
      barrierDismissible: false,
    );
    return answer == true;
  }

  /// The POST never got an answer. It may still have reached the server, so
  /// the ride is re-read first (bounded, skipped offline — see
  /// [_reconcileRead]); a match is a success. Otherwise the existing
  /// handling: the offline layer saves the tap, or a toast says so. Runs
  /// inside the caller's in-flight mark, so the 5s watcher can't race in and
  /// misreport a lost response as "closed by support".
  Future<bool> _onRideStatusNetworkError(
    String endpoint,
    String statusName,
    bool silent, {
    bool withPin = false,
  }) async {
    _lastStatusNetworkError = true;
    if (await _reconcileAfterNetworkError(endpoint, statusName, silent)) {
      _lastStatusNetworkError = false;
      return true;
    }
    if (FeatureFlags.offlineActionQueue &&
        const {'arrived', 'started', 'completed'}.contains(statusName) &&
        !withPin) {
      // The offline layer saves the tap and its banner says so; a
      // "Connection error." toast on top would contradict it.
      OfflineLayer.reportNetworkFailure();
    } else if (!silent) {
      RidenSnackbar.error(title: 'Error!', message: 'Connection error.');
    }
    return false;
  }

  /// Shared by the normal 200/201 response and [_reconcileAfterNetworkError]
  /// (a POST that actually succeeded but whose response was lost) — so both
  /// paths show the identical success snackbar/activity-log entry.
  void _onRideStatusUpdateSuccess(
    String endpoint,
    String statusName,
    bool silent,
    Map<String, dynamic>? body,
  ) {
    // Kept for callers that read money fields off it (completeRideFastApi
    // shows the driver's REAL earnings, straight from the server).
    lastRideStatusBody = body;
    final reached = _expectedStatusAfterAction[statusName];
    if (reached != null) {
      _confirmedStatus[_rideIdFromEndpoint(endpoint)] = reached;
    }
    // Completion shows its own earnings snackbar instead of this generic one.
    if (!silent && statusName != 'completed') {
      RidenSnackbar.success(
        title: 'Success!',
        message: 'Ride status updated to $statusName.',
      );
    }
    if (!silent) {
      // Silent calls are the backend's arrived -> started -> completed
      // backfill (see completeRideFastApi), not driver actions, so they
      // are deliberately left out of the activity log.
      AppNotify.rideStatus(
        _rideIdFromEndpoint(endpoint),
        statusName,
        _rideStatusMessage(statusName),
      );
    }
  }

  /// The ride status a successful [statusName] action should produce, per
  /// the backend's RideStatus enum (see booking_model.dart's activeStatuses
  /// doc comment). Unlisted actions aren't safely reconcilable this way.
  static const Map<String, String> _expectedStatusAfterAction = {
    'accepted': 'driver_assigned',
    'arrived': 'driver_arrived',
    'started': 'started',
    'completed': 'completed',
  };

  /// Called from a network-error catch (and on a 400/409 rejection, which
  /// may just mean an earlier lost tap already did it), before declaring
  /// the action failed:
  /// re-reads the ride and, if its status now matches what [statusName]
  /// should have produced, treats the action as the success it actually was
  /// instead of showing "Connection error." (and leaving a status the 5s
  /// watcher would otherwise misreport as "closed by Riden support").
  /// Returns false — the existing failure handling runs unchanged — when the
  /// action isn't reconcilable, the re-read itself fails (genuinely
  /// unreachable), or the status doesn't match (a real failure, or a
  /// genuine external cancellation/closure).
  Future<bool> _reconcileAfterNetworkError(
    String endpoint,
    String statusName,
    bool silent,
  ) async {
    final expected = _expectedStatusAfterAction[statusName];
    if (expected == null) return false;
    final rideId = _rideIdFromEndpoint(endpoint);
    if (rideId.isEmpty) return false;
    Map<String, dynamic> data;
    try {
      final read = await _reconcileRead(rideId);
      if (read == null) {
        debugLog('[ride-status] $rideId reconcile: no verdict');
        return false;
      }
      final status = read['status']?.toString() ?? '';
      if (status != expected) {
        debugLog(
          '[ride-status] $rideId reconcile: status=$status expected=$expected, not a match',
        );
        return false;
      }
      debugLog('[ride-status] $rideId reconciled after network error: $status');
      data = Map<String, dynamic>.from(read);
    } catch (e) {
      debugLog('[ride-status] $rideId reconcile check failed: $e');
      return false;
    }
    _safely(
      'reconcile success',
      () => _onRideStatusUpdateSuccess(endpoint, statusName, silent, data),
    );
    return true;
  }

  /// How long a failed ride action may spend re-checking the server in total.
  @visibleForTesting
  Duration reconcileBudget = const Duration(seconds: 4);

  /// The reconcile read: GET /live and the activities list in parallel, the
  /// first answer that has the ride wins, and the whole thing is capped at
  /// [reconcileBudget] (null on a miss). Skipped (null) while the phone is
  /// offline: the existing offline path then runs at once.
  Future<Map<dynamic, dynamic>?> _reconcileRead(String rideId) {
    if (ConnectionMonitor.I.isOffline) return Future.value(null);
    final budget = reconcileBudget;
    final done = Completer<Map<dynamic, dynamic>?>();
    var pending = 2;
    void settle(Map<dynamic, dynamic>? v) {
      if (done.isCompleted) return;
      if (v != null || --pending == 0) done.complete(v);
    }

    for (final read in [
      _fetchRideDetail(rideId, timeout: budget),
      _fetchRideFromActivities(rideId, timeout: budget),
    ]) {
      read.then(settle, onError: (Object _) => settle(null));
    }
    return done.future.timeout(budget, onTimeout: () => null);
  }

  /// Ride-status endpoints are `.../rides/{rideId}/{action}`, so the id is the
  /// second-to-last segment. Used only to key the activity log.
  String _rideIdFromEndpoint(String endpoint) {
    final segments = Uri.parse(endpoint).pathSegments;
    return segments.length >= 2 ? segments[segments.length - 2] : endpoint;
  }

  String _rideStatusMessage(String statusName) {
    switch (statusName) {
      case 'arrived':
        return 'You arrived at the pickup location.';
      case 'started':
        return 'The ride has started.';
      case 'completed':
        return 'The ride was completed.';
      case 'accepted':
        return 'You accepted this ride.';
      default:
        return 'Ride status updated to $statusName.';
    }
  }

  void clearBooking() {
    _currentBooking.value = null;
    _clearBookingMarkers();
    stopChatNotifications();
    stopCallListener();
    stopCancellationWatcher();
  }

  /// App-wide in-app chat notifications: polls the active ride's chat and shows
  /// a snackbar + sound when a new message arrives from the passenger — even
  /// when the chat sheet isn't open. Also bumps the unread badge shown on the
  /// persistent chat icon and, while the ride is active, reads the message
  /// aloud (TTS) so the driver doesn't have to look at the phone. Started on
  /// ride accept.
  ///
  /// [freshRide]: true right after THIS driver just accepted the ride, where
  /// the thread is guaranteed empty - the baseline is known synchronously, so a
  /// first message cannot race the baseline fetch and be absorbed into it.
  void startChatNotifications(String rideId, {bool freshRide = false}) {
    stopChatNotifications();
    if (rideId.isEmpty) return;
    _chatNotifyInit = freshRide;
    unreadMessageCount.value = 0;
    missedIncomingCallCount.value = 0;
    _countedMissedIncomingCallIds.clear();
    _chatRideId = rideId;
    final svc = ChatService();
    _chatService = svc;
    // Establish the "already there" baseline right away rather than waiting
    // for the timer's first tick 4s from now (or for whatever nudge happens
    // to arrive first, e.g. a ride_message socket frame via
    // refreshChatNotifications()) — otherwise that first poll does double
    // duty as both "capture the existing thread" and "the driver's first
    // chance to see a new message", and a message that arrives before it
    // gets silently folded into the baseline instead of flagged as new.
    unawaited(_pollChatOnce(rideId, svc));
    _chatNotifyTimer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => _pollChatOnce(rideId, svc),
    );
  }

  /// One chat check, shared by the 4 s timer and the `ride_message` nudge.
  /// Overlapping checks are skipped: two reads landing together would each
  /// count the same new messages.
  Future<void> _pollChatOnce(String rideId, ChatService svc) async {
    if (_chatPollInFlight) return;
    _chatPollInFlight = true;
    try {
      final msgs = await svc.fetchMessages(rideId);
      // Chat stopped or moved to another ride while the read was out.
      if (_chatNotifyTimer == null || _chatRideId != rideId) return;
      if (msgs == null) return;
      final incomingMessages = msgs.where((m) => !m.isMe).toList();
      final newMessages = _chatNotifyInit
          ? incomingMessages
                .where(
                  (m) => !_seenRideChatMessageKeys.contains(m.notificationKey),
                )
                .toList()
          : const <ChatMessage>[];
      _seenRideChatMessageKeys
        ..clear()
        ..addAll(incomingMessages.map((m) => m.notificationKey));
      if (newMessages.isNotEmpty) {
        final last = newMessages.last;
        lastMessagePreview.value = last.text;
        unreadMessageCount.value += newMessages.length;
        for (final message in newMessages) {
          RidenSnackbar.playMessageSound(
            dedupeKey: 'ride:$rideId:${message.notificationKey}',
          );
        }
        RidenSnackbar.success(
          title: 'New Message',
          message: last.text.isEmpty ? 'New message from passenger' : last.text,
          playFeedback: false,
        );
        final booking = currentBooking;
        if (booking == null) return;
        AppNotify.message(booking.passenger.name, last.text);
        // Hands-free: speak it so the driver can keep eyes on the road.
        TtsService().speakMessage(booking.passenger.name, last.text);
      }
      _chatNotifyInit = true;
    } catch (_) {
    } finally {
      _chatPollInFlight = false;
    }
  }

  /// A `ride_message` frame arrived: check the chat now instead of waiting
  /// for the next tick. Keeps the unread count and the incoming baseline —
  /// the driver hasn't read those messages.
  void refreshChatNotifications() {
    final id = _chatRideId;
    final svc = _chatService;
    if (id == null || svc == null || _chatNotifyTimer == null) return;
    unawaited(_pollChatOnce(id, svc));
  }

  void stopChatNotifications() {
    _chatNotifyTimer?.cancel();
    _chatNotifyTimer = null;
    _chatRideId = null;
    _chatService = null;
    _chatNotifyInit = false;
    _seenRideChatMessageKeys.clear();
    missedIncomingCallCount.value = 0;
    _countedMissedIncomingCallIds.clear();
  }

  // ── Hooks for the driver-wide websocket (DriverSocketService) ──────────

  /// A `ride_message` frame arrived: re-arm the chat poll so the next check
  /// runs now rather than up to 4 s later.

  /// A `ride_ended_early` / `ride_cancelled` frame arrived: check right now
  /// instead of waiting for the next periodic tick (which, since
  /// Timer.periodic doesn't fire immediately on (re)creation, previously
  /// just reset the 5s countdown and could delay detection rather than
  /// speed it up). The periodic watcher keeps running as the fallback in
  /// case this immediate check's request fails.
  void pokeCancellationWatcher() {
    final id = _currentBooking.value?.stringId ?? '';
    if (id.isEmpty || _cancellationWatcherTimer == null) return;
    _checkRideEnding(id);
  }

  /// A `document_request` push tapped / received: refresh the request
  /// inbox right away instead of on the 30 s poll.
  void fetchDocumentRequestsNow() {
    if (_documentRequestTimer != null) startDocumentRequestNotifications();
  }

  /// App-wide notification for Instant Support (admin/dispatch) replies —
  /// same sound + snackbar as a passenger ride-chat message, but running for
  /// the whole app session instead of only while a ride is active, since
  /// Instant Support has no ride to tie it to.
  void startSupportChatNotifications() {
    stopSupportChatNotifications();
    final svc = ChatService();
    _supportNotifyTimer = Timer.periodic(const Duration(seconds: 4), (_) async {
      try {
        final token = Get.find<AuthController>().token.value;
        if (token.isEmpty) return;
        final msgs = await svc.fetchMessages(ChatService.supportSentinel);
        if (msgs == null) return;
        final incomingMessages = msgs.where((m) => !m.isMe).toList();
        final newMessages = _supportNotifyInit
            ? incomingMessages
                  .where(
                    (m) => !_seenSupportMessageKeys.contains(m.notificationKey),
                  )
                  .toList()
            : const <ChatMessage>[];
        _seenSupportMessageKeys
          ..clear()
          ..addAll(incomingMessages.map((m) => m.notificationKey));
        if (newMessages.isNotEmpty) {
          final last = newMessages.last;
          unreadSupportCount.value += newMessages.length;
          for (final message in newMessages) {
            RidenSnackbar.playMessageSound(
              dedupeKey: 'support:${message.notificationKey}',
            );
          }
          RidenSnackbar.success(
            title: 'Riden Support',
            message: last.text.isEmpty ? 'New message from support' : last.text,
            playFeedback: false,
          );
        }
        _supportNotifyInit = true;
      } catch (_) {}
    });
  }

  void stopSupportChatNotifications() {
    _supportNotifyTimer?.cancel();
    _supportNotifyTimer = null;
    _supportNotifyInit = false;
    _seenSupportMessageKeys.clear();
  }

  /// App-wide poll for admin-issued document (re-)upload requests — created
  /// when a document is rejected or expires — so the driver is alerted even
  /// if they never happen to open the Documents screen. Low urgency, so a
  /// longer interval than the chat/ride pollers is fine.
  void startDocumentRequestNotifications() {
    stopDocumentRequestNotifications();
    _documentRequestTimer = Timer.periodic(const Duration(seconds: 30), (
      _,
    ) async {
      try {
        final token = Get.find<AuthController>().token.value;
        if (token.isEmpty) return;
        final res = await http
            .get(
              Uri.parse(ApiConstants.driverDocumentRequestsEndpoint),
              headers: {
                'Authorization': 'Bearer $token',
                'Accept': 'application/json',
              },
            )
            .timeout(const Duration(seconds: 10));
        if (res.statusCode != 200) return;

        final list = json.decode(res.body) as List;
        for (final raw in list) {
          if (raw is! Map) continue;
          final req = Map<String, dynamic>.from(raw);
          if (req['fulfilled'] == true) continue;
          final id = req['id']?.toString() ?? '';
          if (id.isEmpty || _seenDocumentRequestIds.contains(id)) continue;
          _seenDocumentRequestIds.add(id);

          final label = req['label']?.toString() ?? 'a document';
          final note = req['note']?.toString();
          final message = (note != null && note.isNotEmpty)
              ? note
              : 'Please upload your $label — it was rejected or has expired.';

          RidenSnackbar.warning(title: 'Document Required', message: message);
          AppNotify.log(
            'Document Required',
            message,
            type: 'document_request',
            dedupeKey: 'document_request_$id',
          );
        }
      } catch (_) {}
    });
  }

  void stopDocumentRequestNotifications() {
    _documentRequestTimer?.cancel();
    _documentRequestTimer = null;
  }

  /// Clears the unread badge — call when the driver opens the chat sheet.
  void markMessagesRead() {
    unreadMessageCount.value = 0;
  }

  /// Records an incoming call the driver declined or dismissed without
  /// answering, but only for the currently assigned ride.
  void recordMissedIncomingCall(String rideId, String callId) {
    final booking = currentBooking;
    if (booking == null ||
        rideId.isEmpty ||
        callId.isEmpty ||
        (rideId != booking.stringId && rideId != booking.id.toString())) {
      return;
    }
    if (!_countedMissedIncomingCallIds.add(callId)) return;
    missedIncomingCallCount.value++;
  }

  /// Clears the missed-call badge when the driver opens the call action.
  void markMissedCallsRead() {
    missedIncomingCallCount.value = 0;
  }

  /// Clears the Instant Support badge — call when the driver opens that chat.
  void markSupportMessagesRead() {
    unreadSupportCount.value = 0;
  }

  /// Polls for a ringing call from the passenger and shows the full-screen
  /// incoming-call UI. Started on ride accept.
  void startCallListener() {
    _callListenerTimer?.cancel();
    _shownCallId = null;
    final svc = CallService();
    _callListenerTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      final call = await svc.incomingCall();
      if (call == null) {
        _shownCallId = null;
        return;
      }
      final id = call['id']?.toString() ?? '';
      final by = call['initiated_by']?.toString() ?? '';
      final status = (call['status']?.toString() ?? '').toLowerCase();
      final ringing =
          status.isEmpty ||
          status.contains('ring') ||
          status.contains('initiat') ||
          status.contains('pending') ||
          status.contains('call');
      final iCalled = by == svc.myId || by == svc.myRole;
      if (ringing &&
          !iCalled &&
          id.isNotEmpty &&
          id != _shownCallId &&
          // Socket/FCM may already be showing this call's ringing screen.
          !IncomingCallScreen.isShowing(id)) {
        _shownCallId = id;
        AppNotify.log(
          'Incoming Call',
          'The passenger called you.',
          type: 'call',
          dedupeKey: 'call_$id',
        );
        Get.to(
          () => IncomingCallScreen(
            callId: id,
            callerName: 'Passenger',
            rideId: call['ride_id']?.toString() ?? '',
          ),
        );
      }
    });
  }

  void stopCallListener() {
    _callListenerTimer?.cancel();
    _callListenerTimer = null;
    _shownCallId = null;
  }

  /// Polls GET /rides/{ride_id} while a ride is accepted/in progress so the
  /// driver gets an audible alert if the passenger cancels — otherwise the
  /// driver would only find out by noticing the map/UI silently reset.
  void startCancellationWatcher(String rideId) {
    stopCancellationWatcher();
    if (rideId.isEmpty) return;
    _lastWatchedStatus = null;
    _watchedRideId = rideId;
    _cancellationWatcherTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _checkRideEnding(rideId),
    );
  }

  /// One status check, shared by the periodic timer tick and the
  /// WebSocket-triggered immediate check below. Detects and surfaces a
  /// cancellation/early-end the moment it finds one.
  Future<void> _checkRideEnding(String rideId) async {
    try {
      final authController = Get.find<AuthController>();
      if (authController.token.value.isEmpty) return;
      // The driver's own arrive/start/complete/end-early is in flight: a
      // tick that reads the result before the action's success handler
      // stops this watcher must not report the driver's own completion
      // back to them as "closed by support".
      if (_inFlightRideActions.isNotEmpty) return;
      final data = await _fetchRide(rideId);
      if (data == null) {
        debugLog('[cancel-watch] $rideId unreadable this tick');
        return;
      }
      _syncPassengerLocationFromRideData(rideId, data);

      final status = data['status']?.toString() ?? '';
      if (status != _lastWatchedStatus) {
        _lastWatchedStatus = status;
        debugLog(
          '[cancel-watch] $rideId status=$status '
          'ended_early=${data['ended_early']} role=${data['early_end_role']}',
        );
      }

      var ending = RideEnding.detect(data);
      // Not a passenger cancellation/early end, but the ride is over all the
      // same — expired, no-show, rejected, or closed/completed by ops while
      // the driver's screen still showed it live. Re-check the in-flight set
      // after the fetch: the driver's own action may have started meanwhile.
      if (ending == null &&
          _inFlightRideActions.isEmpty &&
          BookingModel.finishedStatuses.contains(status)) {
        ending = RideEnding(
          title: 'Ride Closed',
          message: status == 'expired'
              ? 'This ride request expired.'
              : 'This ride was closed by Riden support.',
        );
      }
      if (ending != null) {
        _endRideExternally(
          rideId,
          ending,
          // Still this ride's watcher (not stopped meanwhile by the socket
          // frame or the driver's own action): act even if the booking
          // identity was already dropped from the screen.
          // Must be the watcher for THIS ride: a slow read for a ride that
          // already ended must not tear down the next ride's watcher.
          watcherLive:
              _cancellationWatcherTimer != null && _watchedRideId == rideId,
        );
      } else {
        _catchUpRouteChange(rideId, data);
        _catchUpForwardStatus(rideId, status);
      }
    } catch (e) {
      debugLog('[cancel-watch] $rideId error: $e');
    }
  }

  /// The server has the ride on screen at Arrived/Started but this phone's
  /// own action never succeeded (see [rideStatusAhead]). Nothing while an
  /// action is in flight: its own reply is about to say so.
  void _catchUpForwardStatus(String rideId, String status) {
    if (status != 'driver_arrived' && status != 'started') return;
    if (_inFlightRideActions.isNotEmpty || !_isOnScreenRide(rideId)) return;
    final mine = _confirmedStatus[rideId];
    if (mine == status || (mine == 'started' && status == 'driver_arrived')) {
      return;
    }
    debugLog('[cancel-watch] $rideId server ahead: $status (phone: $mine)');
    rideStatusAhead.value = (rideId: rideId, status: status);
  }

  /// The poll saw more route edits than the ride on screen knows about: a
  /// change whose frame and push were missed (the app was in the background,
  /// or the socket was down). Hand it to the inbox, which announces it unless
  /// a frame or push already did.
  void _catchUpRouteChange(String rideId, Map<dynamic, dynamic> data) {
    final cur = _currentBooking.value;
    if (cur == null || cur.stringId != rideId) return;
    final known = cur.routeChangeCount;
    final now = data['route_change_count'];
    if (known == null || now is! num || now.toInt() <= known) return;
    final destNow = data['destination_change_count'];
    final stopsNow = data['stops'] is List
        ? (data['stops'] as List).length
        : null;
    final String? kind =
        (destNow is num &&
            cur.destinationChangeCount != null &&
            destNow.toInt() > cur.destinationChangeCount!)
        ? 'destination_changed'
        : stopsNow == null
        ? null
        : stopsNow > cur.stops.length
        ? 'stop_added'
        : stopsNow < cur.stops.length
        ? 'stop_removed'
        : null;
    RouteChangeInbox.I.receive({
      'ride_id': rideId,
      'route_change_count': now.toInt(),
      'change_type': ?kind,
      if (data['stops'] is List) 'stops': data['stops'],
      if (data['dropoff_address'] != null)
        'dropoff_address': data['dropoff_address'],
    }, RouteChangeSource.poll);
  }

  /// The ride on screen ended without the driver doing it (passenger cancel,
  /// no-show, Riden/stale cancel, passenger early end). One place for the
  /// poll and the `ride_cancelled` frame, so both stop the same things and
  /// the second to notice is a no-op.
  void _endRideExternally(
    String rideId,
    RideEnding ending, {
    bool watcherLive = false,
  }) {
    if (!watcherLive && !_isOnScreenRide(rideId)) return;
    // A different ride is on screen (or accepted): this result is stale.
    final cur = _currentBooking.value;
    final curId = cur == null ? null : (cur.stringId ?? cur.id.toString());
    if (curId != null && curId != rideId) return;
    final accepted = _acceptedRideId;
    if (accepted != null && accepted != rideId) return;
    stopCancellationWatcher();
    RidenSnackbar.playRideCancelledSound();
    _currentBooking.value = null;
    _clearBookingMarkers();
    waitingFeeNotice.value = null;
    cancelledRideTitle = ending.title;
    cancelledRideMessage = ending.message;
    AppNotify.rideCancelled(rideId, ending.message, title: ending.title);
    // Stops ARSB telemetry and the voice check-in channel, clears the
    // accepted-ride guard (synchronously) and the saved breadcrumb.
    _forgetActiveRide();
    cancelledRideAlert.value = rideId;
  }

  /// True while [rideId] is the accepted/live ride this controller shows.
  bool _isOnScreenRide(String rideId) {
    if (rideId.isEmpty) return false;
    final current = _currentBooking.value;
    final currentId = current?.stringId ?? current?.id.toString();
    return currentId == rideId || _acceptedRideId == rideId;
  }

  /// The `ride_cancelled` socket frame
  /// `{event, ride_id, status, cancelled_by, no_show, reason}`: close the
  /// ride straight away instead of waiting for the next 5 s poll. A frame
  /// for another ride, or one the driver caused (cancelled_by "driver" —
  /// the HTTP response already handled it), only nudges the poll.
  void onRideCancelledFrame(Map<String, dynamic> frame) {
    final rideId = frame['ride_id']?.toString() ?? '';
    final by = frame['cancelled_by']?.toString().toLowerCase() ?? '';
    if (by == 'driver' ||
        _inFlightRideActions.isNotEmpty ||
        !_isOnScreenRide(rideId)) {
      pokeCancellationWatcher();
      return;
    }
    // ignore: avoid_print
    debugLog(
      '[cancel-watch] $rideId ride_cancelled frame by=$by '
      'no_show=${frame['no_show']} reason=${frame['reason']}',
    );
    _endRideExternally(rideId, RideEnding.fromCancelledFrame(frame));
  }

  /// The `waiting_fee_started` frame: show the rate the server reported for
  /// the ride at the pickup. Frames for other rides, or with no positive
  /// rate, are ignored.
  /// `ride_updated` socket frame. Only the ride on screen matters: it is
  /// re-read, and when the rider made a new PIN (`pickup_pin_changed`) the
  /// driver is told the old code is dead and a PIN dialog already open
  /// drops the digits typed so far. The frame never carries the PIN.
  @visibleForTesting
  void Function(String title, String message)? newPinBanner;

  static void _warn(String title, String message) =>
      RidenSnackbar.warning(title: title, message: message);

  void onRideUpdatedFrame(Map<String, dynamic> frame) {
    final rideId = frame['ride_id']?.toString() ?? '';
    if (!_isOnScreenRide(rideId)) return;
    if (frame['pickup_pin_changed'] == true) {
      pinDialogReset.value++;
      const title = 'Rider made a new PIN';
      const message =
          'Their old code no longer works. Ask them for the new one.';
      (newPinBanner ?? _warn)(title, message);
    }
    unawaited(_rereadRide(rideId).catchError((Object _) {}));
  }

  void onWaitingFeeStarted(Map<String, dynamic> frame) {
    final notice = WaitingFeeNotice.tryParse(frame);
    if (notice == null || !_isOnScreenRide(notice.rideId)) return;
    waitingFeeNotice.value = notice;
  }

  /// POST /driver-rides/{id}/no-show. On success the ride is over: the same
  /// local teardown as the driver's own cancel. 404 hides the button for the
  /// session; 409 too-early starts the countdown ([noShowGate]).
  ///
  /// [countdownShown]: the wait countdown was on screen when the driver
  /// tapped (see [waitCountdown]). Only then does the body carry
  /// `{"countdown_shown": true}` — the server's evidence for charging the
  /// fee (decision 2). Otherwise no body, as before; that ride is log-only.
  Future<NoShowOutcome> reportNoShow(
    String rideId, {
    bool countdownShown = false,
  }) async {
    final token = Get.find<AuthController>().token.value;
    if (token.isEmpty || rideId.isEmpty) {
      return const NoShowOutcome(NoShowResult.failed, message: 'Not signed in');
    }
    final action = ApiConstants.driverNoShowEndpoint(rideId);
    if (!_inFlightRideActions.add(action)) {
      return const NoShowOutcome(
        NoShowResult.conflict,
        message: 'Already sending, one moment.',
      );
    }
    NoShowOutcome outcome;
    var stateChanged = false;
    try {
      Future<http.Response> send(String tripCheck) => http
          .post(
            Uri.parse(action),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
              tripCheckHeader: tripCheck,
            },
            body: countdownShown ? jsonEncode({'countdown_shown': true}) : null,
          )
          .timeout(const Duration(seconds: 10));
      var res = await send(tripCheckCanAsk);
      final question = res.statusCode == 409
          ? TripCheckQuestion.fromBody(res.body)
          : null;
      if (question != null) {
        if (!await _promptTripCheck(question)) {
          return const NoShowOutcome(NoShowResult.kept);
        }
        res = await send(tripCheckConfirmed);
      }
      outcome = NoShowOutcome.fromResponse(res.statusCode, res.body);
      stateChanged =
          res.statusCode == 409 &&
          ApiError.fromBody(res.body, '').isRideStateChanged;
    } catch (_) {
      outcome = const NoShowOutcome(
        NoShowResult.failed,
        message: 'Connection error. Please try again.',
      );
    } finally {
      _inFlightRideActions.remove(action);
    }
    noShowGate.apply(rideId, outcome, DateTime.now());
    if (stateChanged) await _refreshAfterStateChange(rideId);
    if (outcome.result == NoShowResult.recorded) {
      _forgetActiveRide();
      stopCancellationWatcher();
      stopCallListener();
      stopChatNotifications();
      waitingFeeNotice.value = null;
      _currentBooking.value = null;
      _clearBookingMarkers();
      // Same as every other ride-ending path (completeRideFastApi,
      // endRideEarly): refresh immediately rather than waiting for the
      // driver's next natural visit to the earnings screen, in case this
      // no-show carried any driver compensation.
      _refreshEarnings();
    }
    return outcome;
  }

  void stopCancellationWatcher() {
    _cancellationWatcherTimer?.cancel();
    _cancellationWatcherTimer = null;
    _watchedRideId = null;
  }
}
