import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

/// Streams live ride telemetry to the ARSB (AI Ride Supervisor Bot).
///
/// While a ride is active this service keeps a WebSocket open to ARSB
/// M-01 (`/ws/telemetry`) and sends one JSON frame per second: GPS,
/// speed, heading, the fix's accuracy and the platform's mock-location flag (for
/// GPS-spoof detection, see [buildTelemetryFrame]), and a longitudinal g-force
/// estimated from consecutive speed samples (a real accelerometer feed can
/// replace `_accelG` later without touching the wire format). The supervisor
/// uses these frames for anomaly detection, geofencing, check-in scheduling
/// and coaching.
///
/// Design rules:
///  * Never disturb driving UX — every failure is swallowed and retried.
///  * Reconnect with a 5 s backoff while a ride is active.
///  * `stop()` on complete/cancel closes everything down.
///  * The socket is authenticated: the driver's access token travels in an
///    `Authorization: Bearer` header (never in the URL, which Cloud Run logs)
///    and the ride id in `?ride_id=`. M-01 refuses a socket whose token is
///    missing / expired / not this driver's (close 4001 / 4003, seen by the
///    client as a refused upgrade).
class ArsbTelemetryService {
  ArsbTelemetryService._();
  static final ArsbTelemetryService I = ArsbTelemetryService._();

  String? _rideId;
  String? _driverId;
  WebSocket? _socket;
  Timer? _sendTimer;
  Timer? _reconnectTimer;
  StreamSubscription<Position>? _positions;

  Position? _lastPos;
  double _lastSpeedMs = 0;
  DateTime? _lastSpeedTs;
  double? _accelG;
  // The frame timer outruns GPS: without a new fix it resends the last position, and repeating one
  // reading would look to the supervisor like a sustained hard brake.
  bool _accelIsFresh = false;
  int _reconnects = 0; // in a row, for the backoff

  bool get active => _rideId != null;

  /// Bumped by every [start] and [stop]. An async step that outlives its own
  /// session (a connect still in flight when the driver logs out, or when
  /// another ride takes over) sees a newer value and stands down instead of
  /// arming a timer or keeping a socket for a session that no longer exists.
  int _gen = 0;

  /// The current [_gen]: a caller that awaits something before [start]
  /// (the telemetry flag) compares it afterwards and stands down when a
  /// stop or another start happened in between.
  int get generation => _gen;

  /// Idempotent per ride. The process-restart resume paths (several, and two
  /// of them run concurrently on a cold start) all call this; a second call
  /// while the first is still connecting, or while a reconnect is pending,
  /// must not stack a second timer, GPS listener or socket.
  Future<void> start(String rideId, String driverId) async {
    // Built with telemetry off (empty RIDEN_ARSB_TELEMETRY_WS, staging builds).
    if (ApiConstants.arsbTelemetryWs.isEmpty) return;
    if (_rideId == rideId) return; // streaming, or still connecting
    final gen = ++_gen;
    final teardown = _teardown(); // the old session is cleared right here, synchronously
    _rideId = rideId;
    _driverId = driverId;
    try {
      await teardown;
      if (gen != _gen) return; // stopped, or another ride took over, meanwhile
      _positions = (positionStreamFactory?.call() ??
              Geolocator.getPositionStream(
                locationSettings: const LocationSettings(
                  accuracy: LocationAccuracy.high,
                  distanceFilter: 0,
                ),
              ))
          .listen(_onPosition, onError: (_) {});
      await _connect();
      if (gen != _gen) return;
      _sendTimer = (frameTimerFactory ?? Timer.periodic)(const Duration(seconds: 1), (_) => _sendFrame());
      debugLog('🛰️ ARSB telemetry started for ride $rideId');
    } catch (_) {
      // Never disturb driving UX; a failed start must not leave the ride
      // marked as streaming, or the next start() would be ignored.
      if (gen == _gen) unawaited(stop());
    }
  }

  /// Takes effect at once (timers cancelled, ride and driver forgotten); the
  /// returned Future only covers closing the GPS stream and the socket, which
  /// a caller that must not wait (logout) can ignore.
  Future<void> stop() async {
    _gen++;
    return _teardown();
  }

  Future<void> _teardown() async {
    _rideId = null;
    _driverId = null;
    _sendTimer?.cancel();
    _sendTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    final positions = _positions;
    final socket = _socket;
    _positions = null;
    _socket = null;
    _lastPos = null;
    _lastSpeedMs = 0;
    _lastSpeedTs = null;
    _accelG = null;
    _accelIsFresh = false;
    _reconnects = 0;
    try {
      await positions?.cancel();
    } catch (_) {}
    try {
      await socket?.close();
    } catch (_) {}
  }

  void _onPosition(Position p) {
    final now = DateTime.now().toUtc();
    // Longitudinal g estimated from Δspeed/Δt (m/s² / 9.81). Good enough
    // for the supervisor's hard-brake (−0.4 g) / rapid-accel (+0.35 g)
    // thresholds until a raw accelerometer feed lands.
    if (_lastSpeedTs != null) {
      final dt = now.difference(_lastSpeedTs!).inMilliseconds / 1000.0;
      if (dt > 0.2) {
        _accelG = ((p.speed - _lastSpeedMs) / dt) / 9.81;
        _accelIsFresh = true;
      }
    }
    _lastSpeedMs = p.speed;
    _lastSpeedTs = now;
    _lastPos = p;
  }

  /// The URL (ride id only) and headers (access token) for one connect attempt.
  @visibleForTesting
  Future<({String url, Map<String, dynamic>? headers})> connectArgs(String rideId) async {
    final token = await _accessToken();
    return (
      url: telemetryUrl(ApiConstants.arsbTelemetryWs, rideId),
      headers: token.isEmpty ? null : <String, dynamic>{'Authorization': 'Bearer $token'},
    );
  }

  /// Opens the socket for [rideId] without the GPS stream (which needs the platform plugin).
  @visibleForTesting
  Future<void> debugConnect(String rideId, String driverId) async {
    _rideId = rideId;
    _driverId = driverId;
    await _connect();
  }

  /// Test seam for the access token (the real one comes from [AuthController]).
  @visibleForTesting
  static Future<String> Function()? tokenProvider;

  /// Test seam for the socket factory.
  @visibleForTesting
  static Future<WebSocket> Function(String url, {Map<String, dynamic>? headers})? connector;

  /// Test seam for the GPS stream (the real one needs the platform plugin).
  @visibleForTesting
  static Stream<Position> Function()? positionStreamFactory;

  /// Test seam for the 1 Hz frame timer.
  @visibleForTesting
  static Timer Function(Duration period, void Function(Timer timer) callback)? frameTimerFactory;

  /// Test seam for the pause before the first reconnect attempt. It doubles per failure up to
  /// [maxReconnectDelay]: a refused socket used to retry every 5 s for as long as the ride lasted.
  @visibleForTesting
  static Duration reconnectDelay = const Duration(seconds: 5);

  @visibleForTesting
  static Duration maxReconnectDelay = const Duration(minutes: 1);

  /// The wait before reconnect attempt [failures] + 1.
  @visibleForTesting
  static Duration backoff(int failures) {
    final delay = reconnectDelay * (1 << failures.clamp(0, 10));
    return delay > maxReconnectDelay ? maxReconnectDelay : delay;
  }

  /// The ride being supervised, or null when stopped.
  @visibleForTesting
  String? get debugRideId => _rideId;

  bool _refreshNext = false;
  DateTime? _lastForcedRefresh;

  /// A token that is valid for at least the next couple of minutes. A reconnect
  /// can happen long after login, so an expiring token is refreshed first; after
  /// a failed attempt the next one refreshes once regardless (revoked / skewed
  /// clock), at most once a minute so a server outage never hammers the refresh
  /// endpoint.
  Future<String> _accessToken() async {
    final provider = tokenProvider;
    if (provider != null) return provider();
    if (!Get.isRegistered<AuthController>()) return '';
    final auth = Get.find<AuthController>();
    var token = auth.token.value;
    final now = DateTime.now();
    final forced = _refreshNext &&
        (_lastForcedRefresh == null || now.difference(_lastForcedRefresh!) > const Duration(minutes: 1));
    if (token.isEmpty || forced || jwtExpiresWithin(token, const Duration(minutes: 2))) {
      if (forced) _lastForcedRefresh = now;
      try {
        if (await auth.refreshToken()) token = auth.token.value;
      } catch (_) {}
    }
    _refreshNext = false;
    return token;
  }

  Future<void> _connect() async {
    final rideId = _rideId;
    if (rideId == null) return;
    final gen = _gen;
    try {
      final args = await connectArgs(rideId);
      if (gen != _gen) return; // stopped while the token was being fetched
      final open = connector ?? (String u, {Map<String, dynamic>? headers}) => WebSocket.connect(u, headers: headers);
      final socket = await open(args.url, headers: args.headers);
      if (gen != _gen) {
        // Stopped (logout, ride over) while connecting: don't keep the socket.
        try {
          await socket.close();
        } catch (_) {}
        return;
      }
      _socket = socket;
      socket.listen(
        (msg) {
          _reconnects = 0; // the server is answering, so a later drop starts the backoff again
          // Error frames are diagnostic only — log, keep streaming.
          try {
            final m = jsonDecode(msg as String);
            if (m is Map && m['error'] != null) {
              debugLog('ARSB frame error: ${m['error']}');
            }
          } catch (_) {}
        },
        onDone: () => _socketEnded(socket),
        onError: (_) => _socketEnded(socket),
        cancelOnError: true,
      );
    } catch (_) {
      if (gen != _gen) return;
      _refreshNext = true; // refused upgrade or network error: re-check the token next time
      _scheduleReconnect();
    }
  }

  /// A socket we closed ourselves (replaced or stopped) reports done too; only
  /// the socket currently in use is a reason to reconnect.
  void _socketEnded(WebSocket socket) {
    if (!identical(_socket, socket)) return;
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    _socket = null;
    if (_rideId == null || _reconnectTimer != null) return;
    _reconnectTimer = Timer(backoff(_reconnects++), () {
      _reconnectTimer = null;
      _connect();
    });
  }

  void _sendFrame() {
    final p = _lastPos;
    final s = _socket;
    if (p == null || s == null || _rideId == null) return;
    try {
      s.add(jsonEncode(buildTelemetryFrame(
        rideId: _rideId,
        driverId: _driverId,
        now: DateTime.now(),
        position: p,
        accelG: _accelIsFresh ? _accelG : null,
      )));
      _accelIsFresh = false;
    } catch (_) {
      _scheduleReconnect();
    }
  }
}

/// One telemetry frame in the shape ARSB M-01 reads (`FrameIn`).
///
/// Besides the position, speed and heading it carries two GPS-spoof inputs
/// (Phase H). Both are optional on the wire, so a server that predates them
/// simply ignores them:
///  * `accuracy_m` — the fix's horizontal accuracy in metres. `null` when the
///    platform has none (geolocator reports 0 / a negative value for "unknown")
///    or the value is not finite (`jsonEncode` rejects NaN and infinity, and
///    one bad value would otherwise drop the frame and force a reconnect).
///  * `is_mocked` — geolocator's [Position.isMocked]: Android's
///    `Location.isMock`, and on iOS 15+ CoreLocation's `isSimulatedBySoftware`
///    (geolocator_apple maps it; the app's deployment target is iOS 15, so every
///    supported iPhone reports it, and `device_fingerprint_service.dart` already
///    relies on it). `null` on any other platform, where geolocator can only
///    answer a hard-wired `false` that would read as "verified genuine" rather
///    than "unknown".
///
/// Pure (no platform calls): [androidPlatform] and [iosPlatform] default to
/// [Platform.isAndroid] / [Platform.isIOS] and exist so tests can exercise
/// every branch.
Map<String, Object?> buildTelemetryFrame({
  required String? rideId,
  required String? driverId,
  required DateTime now,
  required Position position,
  double? accelG,
  bool? androidPlatform,
  bool? iosPlatform,
}) {
  final mockFlagKnown = (androidPlatform ?? Platform.isAndroid) || (iosPlatform ?? Platform.isIOS);
  final accuracy = position.accuracy;
  return {
    'ride_id': rideId,
    'driver_id': driverId,
    'ts': now.toUtc().toIso8601String(),
    'lat': position.latitude,
    'lng': position.longitude,
    'speed_kmh': (position.speed * 3.6).clamp(0, 300),
    'heading_deg': position.heading >= 0 ? position.heading : null,
    'accel_g': accelG,
    'accuracy_m': accuracy.isFinite && accuracy > 0 ? accuracy : null,
    'is_mocked': mockFlagKnown ? position.isMocked : null,
  };
}

/// `<base>?ride_id=<id>` — the ride is the only thing that travels in the URL.
String telemetryUrl(String base, String rideId) =>
    '$base?ride_id=${Uri.encodeQueryComponent(rideId)}';

/// True when [jwt] is unreadable or expires within [window] of [now]
/// (so the caller refreshes it before using it).
bool jwtExpiresWithin(String jwt, Duration window, {DateTime? now}) {
  try {
    final parts = jwt.split('.');
    if (parts.length != 3) return true;
    final payload = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
    final exp = payload is Map ? payload['exp'] : null;
    if (exp is! num) return true;
    final expiry = DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000, isUtc: true);
    return !expiry.isAfter((now ?? DateTime.now()).toUtc().add(window));
  } catch (_) {
    return true;
  }
}
