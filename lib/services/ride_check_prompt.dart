import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/driver_sos.dart';
import 'package:riden_driver_app/services/driver_sos.dart';
import 'package:riden_driver_app/utils/arsb_audio_session.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/arsb_top_layer.dart';
import 'package:riden_driver_app/widgets/ride_check_banner.dart';

/// Why the server asked.
enum RideCheckKind {
  /// Stationary for 4+ minutes mid-trip.
  longStop,

  /// Off the expected route corridor.
  routeDeviation,

  /// A kind this build does not know yet: still asked, with generic copy.
  other,
}

RideCheckKind rideCheckKindFrom(String? wire) => switch (wire?.trim().toLowerCase()) {
      'long_stop' => RideCheckKind.longStop,
      'route_deviation' => RideCheckKind.routeDeviation,
      _ => RideCheckKind.other,
    };

/// One `ride_check` frame:
/// `{"event": "ride_check", "kind": "long_stop" | "route_deviation",
///   "ride_id": "…", "message": "…"}`.
class RideCheck {
  const RideCheck({required this.kind, required this.rideId, this.message = ''});

  final RideCheckKind kind;

  /// '' when the frame carried none.
  final String rideId;

  /// The server's own copy ('' when absent).
  final String message;

  factory RideCheck.fromFrame(Map<String, dynamic> frame) => RideCheck(
        kind: rideCheckKindFrom(frame['kind']?.toString()),
        rideId: (frame['ride_id'] ?? '').toString().trim(),
        message: (frame['message'] ?? '').toString().trim(),
      );
}

// ── wording (pure, unit-tested) ─────────────────────────────────────────────

const String rideCheckTitle = 'Everything OK?';
const String rideCheckOkLabel = 'Yes, all good';
const String rideCheckHelpLabel = 'I need help';

/// The server's message, else a line for the kind.
String rideCheckMessage(RideCheck check) {
  if (check.message.isNotEmpty) return check.message;
  return switch (check.kind) {
    RideCheckKind.longStop =>
      'Your trip has been stopped for a few minutes. Tap "I need help" if anything is wrong.',
    RideCheckKind.routeDeviation =>
      'Your trip has left the expected route. Tap "I need help" if anything is wrong.',
    RideCheckKind.other => 'Just checking in on this trip. Tap "I need help" if anything is wrong.',
  };
}

/// Whether a check for [frameRideId] belongs to the driver's ride. The active
/// ride may be unknown (null — e.g. still loading after a restart): the
/// server only sends this to the ride's own driver, so it is shown then. A
/// frame without a ride id is shown too.
bool rideCheckMatches(String frameRideId, String? activeRideId) {
  if (activeRideId == null || activeRideId.isEmpty) return true;
  if (frameRideId.isEmpty) return true;
  return frameRideId == activeRideId;
}

/// "Everything OK?" — the in-trip safety check-in (backend
/// `ride_check_service.py`: a long stop or a route deviation during a STARTED
/// ride, at most once per ride).
///
/// A large banner on the [ArsbTopLayer], never a dialog: the map, the turn
/// prompts at the bottom and the ride sheet keep working, and only the
/// banner's two buttons take touches. "Yes, all good" dismisses it; "I need
/// help" opens the driver SOS flow.
///
/// There is nothing to POST (the only respond endpoint is the passenger's
/// safety ping) and the server never expires a check, so neither does the
/// banner: it stays until the driver answers, a newer check replaces it, or
/// the ride stops being the active ride (completed, cancelled, signed out).
class RideCheckPrompt {
  RideCheckPrompt._();

  static const String _key = 'ride_check';

  /// [ArsbTopLayer] needs a duration; this one outlasts any trip.
  static const Duration stayUp = Duration(hours: 24);

  /// Tests switch the chime off so no audio plugin is touched.
  @visibleForTesting
  static bool silent = false;

  /// Opens the SOS flow ("I need help"). Tests swap it.
  @visibleForTesting
  static void Function() openSos = _defaultOpenSos;

  /// The driver's current booking, followed while the banner is up. Tests swap it.
  @visibleForTesting
  static Rxn<BookingModel>? Function() bookingSource = _defaultBookingSource;

  static RideCheck? _current;
  static Worker? _bookingWorker;

  /// The check on screen, if any.
  static RideCheck? get current => _current;

  static bool get isShowing => ArsbTopLayer.isShowing(_key);

  /// A `ride_check` socket frame. Returns whether it was shown.
  static bool handleFrame(Map<String, dynamic> frame) {
    final check = RideCheck.fromFrame(frame);
    if (!rideCheckMatches(check.rideId, activeRideIdOf(bookingSource()?.value))) {
      return false;
    }
    show(check);
    return true;
  }

  /// Shows [check], replacing any check already up.
  static void show(RideCheck check, {bool playTone = true}) {
    _current = check;
    ArsbTopLayer.show(
      key: _key,
      priority: -1, // above geofence alerts: this one asks for an answer
      duration: stayUp,
      builder: (_) => RideCheckBanner(
        check: check,
        onAllGood: allGood,
        onNeedHelp: needHelp,
      ),
    );
    _followBooking();
    if (playTone && !silent) _chime();
  }

  static void hide() {
    _bookingWorker?.dispose();
    _bookingWorker = null;
    _current = null;
    ArsbTopLayer.hide(_key);
  }

  /// "Yes, all good".
  static void allGood() => hide();

  /// "I need help": the banner goes and the SOS countdown takes over.
  static void needHelp() {
    hide();
    try {
      openSos();
    } catch (_) {}
  }

  /// The id of [b] when it is a ride the driver has (accepted, arrived,
  /// driving), else null (unknown / not on a ride).
  static String? activeRideIdOf(BookingModel? b) {
    if (b == null || !b.isActiveRide) return null;
    return b.stringId ?? b.id.toString();
  }

  /// The booking changed while the banner is up: it goes once the ride it is
  /// about is over or replaced.
  @visibleForTesting
  static void onBookingChanged(BookingModel? b) {
    final check = _current;
    if (check == null) return;
    if (b == null || b.isFinished) {
      hide();
      return;
    }
    final active = activeRideIdOf(b);
    if (active != null && check.rideId.isNotEmpty && active != check.rideId) hide();
  }

  static void _followBooking() {
    _bookingWorker?.dispose();
    _bookingWorker = null;
    final rx = bookingSource();
    if (rx == null) return;
    _bookingWorker = ever<BookingModel?>(rx, onBookingChanged);
  }

  static void _chime() {
    try {
      configureArsbAudio(); // duck / mix, so the chime never cuts the navigation voice
      RidenSnackbar.playSafetyCheckinSound();
      HapticFeedback.heavyImpact();
    } catch (_) {}
  }

  static void _defaultOpenSos() => DriverSos.I.begin(source: SosSource.appButton);

  static Rxn<BookingModel>? _defaultBookingSource() {
    if (!Get.isRegistered<BookingController>()) return null;
    return Get.find<BookingController>().rxCurrentBooking;
  }

  /// Tests: back to the defaults, nothing on screen.
  @visibleForTesting
  static void resetForTest() {
    hide();
    silent = false;
    openSos = _defaultOpenSos;
    bookingSource = _defaultBookingSource;
  }
}
