import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/models/arsb_message.dart';
import 'package:riden_driver_app/services/arsb_voice_consent_service.dart';
import 'package:riden_driver_app/utils/timer_factory.dart';

/// Where the check-in connection stands.
enum ArsbWsState {
  /// No ride is being supervised.
  idle,

  /// A ride is active but the driver has not opted in to voice check-ins, so
  /// the socket is deliberately not open (PIPEDA).
  awaitingConsent,

  /// Opening the socket.
  connecting,

  /// Open: check-ins can arrive and replies can be sent.
  connected,

  /// The connection dropped; waiting out the backoff before trying again.
  retrying,

  /// The server refused this ride for now (bad session, or the ride isn't live
  /// yet). Retried slowly while the ride is active, and at once when the app
  /// resumes or the ride's status changes.
  rejected,
}

/// The slice of a websocket the service uses, so tests can drive the whole
/// reconnect policy with a fake instead of a network.
abstract class ArsbSocket {
  /// Incoming text frames. Ends when the socket closes.
  Stream<dynamic> get frames;

  /// The close code once [frames] has ended (null if none was sent).
  int? get closeCode;

  /// The socket still reports itself open (`readyState == OPEN`). A socket that
  /// iOS/Android killed while the app was backgrounded may say otherwise long
  /// before any ping notices.
  bool get isOpen;

  /// Sends one text frame; false if the socket could not take it.
  bool send(String data);

  Future<void> close([int? code, String? reason]);
}

/// The server refused the websocket upgrade itself. Starlette/FastAPI answer a
/// `close(4001|4003)` issued *before* `accept()` with a plain HTTP 403, so a
/// rejected driver never sees the close code — only this status.
class ArsbConnectRejected implements Exception {
  const ArsbConnectRejected(this.httpStatus);
  final int httpStatus;
  @override
  String toString() => 'ArsbConnectRejected($httpStatus)';
}

/// Opens the socket at [uri] with [headers] (the session goes in an
/// `Authorization: Bearer` header, never the URL).
typedef ArsbSocketConnector = Future<ArsbSocket> Function(Uri uri, Map<String, String> headers);
typedef ArsbConsentCheck = Future<bool> Function();
typedef ArsbTokenProvider = String? Function();
typedef ArsbTokenRefresher = Future<bool> Function();

/// Exponential reconnect delays: 1 s, 2 s, 4 s … capped at 30 s. Jitter only
/// ever shortens a delay (never past the cap), so a fleet that dropped together
/// does not reconnect in lock-step.
class ArsbBackoff {
  ArsbBackoff({
    this.base = const Duration(seconds: 1),
    this.cap = const Duration(seconds: 30),
    this.jitter = 0.2,
    math.Random? random,
  }) : _random = random ?? math.Random();

  final Duration base;
  final Duration cap;

  /// Fraction (0..1) a delay may be shortened by.
  final double jitter;
  final math.Random _random;
  int _attempt = 0;

  /// Delays handed out since the last [reset].
  int get attempts => _attempt;

  Duration next() {
    // 2^attempt, with the exponent bounded so it can never overflow.
    final exponent = math.min(_attempt, 20);
    _attempt++;
    final exp = base.inMilliseconds * (1 << exponent);
    final capped = math.min(exp, cap.inMilliseconds);
    final shortened = jitter <= 0 ? 0 : (capped * jitter * _random.nextDouble()).round();
    return Duration(milliseconds: capped - shortened);
  }

  void reset() => _attempt = 0;
}

/// Close code the server uses for "bad / expired session".
const int kArsbCloseUnauthorized = 4001;

/// Close code the server uses for "this ride isn't active (or isn't yours)".
const int kArsbCloseRideNotActive = 4003;

/// When the access token expires, from its `exp` claim; null if unreadable.
DateTime? jwtExpiry(String jwt) {
  try {
    final parts = jwt.split('.');
    if (parts.length != 3) return null;
    var payload = parts[1].replaceAll('-', '+').replaceAll('_', '/');
    while (payload.length % 4 != 0) {
      payload += '=';
    }
    final map = json.decode(utf8.decode(base64.decode(payload)));
    final exp = map is Map ? map['exp'] : null;
    if (exp is num) {
      return DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000, isUtc: true);
    }
  } catch (_) {}
  return null;
}

/// The check-in websocket for the ride in progress (ARSB M-02).
///
/// Per ride: `wss://…/ws/checkin?ride_id=<id>` with the driver's JWT in an
/// `Authorization: Bearer` header. Down it come
/// CHECK_IN_REQUEST / NUDGE / COACHING / GEOFENCE_ALERT / LIVENESS ([ArsbMessage]); up it
/// goes the driver's spoken reply ([sendAudio]).
///
/// Rules this service enforces:
///  * **Opt-in first.** The socket is never opened — so no audio can ever be
///    recorded or sent — until the driver has consented to voice check-ins. If
///    consent arrives mid-ride the socket opens then; if it is withdrawn the
///    socket closes at once.
///  * **Reconnect with backoff** (1 s doubling to 30 s) after any drop while a
///    ride is active. A refusal (HTTP 403 on the upgrade, close 4001 / 4003) is
///    not final: Uvicorn reports a close-before-accept as a plain 403, so it
///    can be a just-expired token or a gateway hiccup. The session is
///    refreshed once and retried at once, then the ride is retried every ~45 s
///    for as long as it stays active (a ride that really is not ours keeps
///    failing harmlessly). Resuming the app, or the next ride status change,
///    retries immediately.
///  * **Fresh session.** A token that has (nearly) expired is refreshed before
///    connecting.
///  * Supervision ends with the ride: [disconnect] on complete / cancel /
///    logout.
///
/// Follows the app's service convention (`static final I`, like
/// [ArsbTelemetryService] and [DriverSocketService]); every external touchpoint
/// is injectable via [ArsbWsService.custom] so the policy is unit-testable.
class ArsbWsService {
  ArsbWsService.custom({
    required ArsbSocketConnector connector,
    required TimerFactory timer,
    required ArsbConsentCheck consentGiven,
    Stream<bool>? consentChanges,
    ArsbTokenProvider? latestToken,
    ArsbTokenRefresher? refreshToken,
    DateTime Function()? now,
    Uri? baseUri,
    ArsbBackoff? backoff,
    void Function(String message)? logger,
    this.stableAfter = const Duration(seconds: 15),
    this.tokenSkew = const Duration(seconds: 60),
    this.slowRetry = const Duration(seconds: 45),
  })  : _log = logger ?? _debugLog,
        _connect = connector,
        _timer = timer,
        _consentGiven = consentGiven,
        _latestToken = latestToken ?? (() => null),
        _refreshToken = refreshToken ?? (() async => false),
        _now = now ?? DateTime.now,
        _baseUri = baseUri ?? Uri.parse(ApiConstants.arsbM02CheckinWs),
        _backoff = backoff ?? ArsbBackoff() {
    _consentSub = consentChanges?.listen(onConsentChanged);
  }

  ArsbWsService._()
      : this.custom(
          connector: connectArsbSocket,
          timer: Timer.new,
          // Re-read the server's answer when a ride starts: a withdrawal made
          // elsewhere must be honoured, not trusted from this process's memory.
          consentGiven: () => ArsbVoiceConsentService.I.isOptedIn(fresh: true),
          consentChanges: ArsbVoiceConsentService.I.changes,
          latestToken: _sessionToken,
          refreshToken: _refreshSession,
        );

  static final ArsbWsService I = ArsbWsService._();

  static String? _sessionToken() =>
      Get.isRegistered<AuthController>() ? Get.find<AuthController>().token.value : null;

  static Future<bool> _refreshSession() async =>
      Get.isRegistered<AuthController>() ? Get.find<AuthController>().refreshToken() : false;

  final ArsbSocketConnector _connect;
  final TimerFactory _timer;
  final ArsbConsentCheck _consentGiven;
  final ArsbTokenProvider _latestToken;
  final ArsbTokenRefresher _refreshToken;
  final DateTime Function() _now;
  final Uri _baseUri;
  final ArsbBackoff _backoff;
  final void Function(String message) _log;

  /// A connection that has stayed up this long is considered healthy and the
  /// backoff starts over; one that drops sooner keeps climbing the ladder.
  final Duration stableAfter;

  /// A token this close to (or past) expiry is refreshed before use.
  final Duration tokenSkew;

  /// How often a refused ride is retried while it stays active.
  final Duration slowRetry;

  StreamSubscription<bool>? _consentSub;

  /// Connection state, for UI and diagnostics.
  final ValueNotifier<ArsbWsState> state = ValueNotifier<ArsbWsState>(ArsbWsState.idle);

  /// The ride being supervised; null when none. Overlays dismiss themselves
  /// when it goes null (the ride ended).
  final ValueNotifier<String?> activeRideId = ValueNotifier<String?>(null);

  final StreamController<ArsbMessage> _messages = StreamController<ArsbMessage>.broadcast();

  Stream<ArsbMessage> get messages => _messages.stream;
  Stream<ArsbCheckInRequest> get checkIns =>
      messages.where((m) => m is ArsbCheckInRequest).cast<ArsbCheckInRequest>();
  Stream<ArsbNudge> get nudges => messages.where((m) => m is ArsbNudge).cast<ArsbNudge>();
  Stream<ArsbCoaching> get coaching =>
      messages.where((m) => m is ArsbCoaching).cast<ArsbCoaching>();
  Stream<ArsbServerError> get serverErrors =>
      messages.where((m) => m is ArsbServerError).cast<ArsbServerError>();
  Stream<ArsbGeofenceAlert> get geofenceAlerts =>
      messages.where((m) => m is ArsbGeofenceAlert).cast<ArsbGeofenceAlert>();
  Stream<ArsbLiveness> get liveness =>
      messages.where((m) => m is ArsbLiveness).cast<ArsbLiveness>();

  String? _rideId;
  String? _jwt;
  ArsbSocket? _socket;
  StreamSubscription<dynamic>? _sub;
  Timer? _retryTimer;
  Timer? _stableTimer;
  bool _consent = false;
  bool _authRetried = false;

  /// Bumped whenever the ride changes or the service is torn down, so async
  /// work that was in flight for the old state can tell it is stale.
  int _generation = 0;

  bool get isConnected => state.value == ArsbWsState.connected;
  String? get rideId => _rideId;

  /// Starts (or re-arms) supervision of [rideId] with the driver's access
  /// [jwt]. Safe to call repeatedly for the same ride — on accept, on start, on
  /// resuming the app mid-ride: an open or reconnecting socket is left alone,
  /// while one that was refused or waiting for consent is tried again.
  ///
  /// Never throws; failures are retried (or, for a refusal, given up on).
  Future<void> connectToRide(String rideId, String jwt) async {
    if (rideId.isEmpty) return;
    // Built with voice check-ins off (empty RIDEN_ARSB_CHECKIN_WS, staging).
    if (_baseUri.toString().isEmpty) return;
    try {
      final sameRide = _rideId == rideId;
      if (sameRide &&
          (state.value == ArsbWsState.connected ||
              state.value == ArsbWsState.connecting ||
              state.value == ArsbWsState.retrying)) {
        if (jwt.isNotEmpty) _jwt = jwt;
        return;
      }
      if (!sameRide) await _teardown();
      _retryTimer?.cancel(); // e.g. a pending slow retry of a refused ride
      _retryTimer = null;
      _rideId = rideId;
      if (jwt.isNotEmpty) _jwt = jwt;
      _backoff.reset();
      _authRetried = false;
      activeRideId.value = rideId;
      final gen = ++_generation;

      bool consent;
      try {
        consent = await _consentGiven();
      } catch (_) {
        consent = false; // fail closed
      }
      if (gen != _generation) return; // ended or switched rides while asking
      _consent = consent;
      if (!consent) {
        _setState(ArsbWsState.awaitingConsent);
        return;
      }
      await _open(gen);
    } catch (e) {
      _log('connectToRide failed: $e');
    }
  }

  /// Ends supervision: closes the socket and forgets the ride. Idempotent.
  Future<void> disconnect() => _teardown();

  /// The driver turned voice check-ins on or off. On: open the socket for the
  /// ride in progress, if any. Off: close it immediately.
  void onConsentChanged(bool given) {
    _consent = given;
    if (_rideId == null) return;
    if (!given) {
      _generation++; // abandon any connect in flight
      _closeSocket();
      _retryTimer?.cancel();
      _retryTimer = null;
      _stableTimer?.cancel();
      _setState(ArsbWsState.awaitingConsent);
      return;
    }
    if (_socket == null && _retryTimer == null && state.value != ArsbWsState.connecting) {
      _backoff.reset();
      _authRetried = false;
      unawaited(_open(_generation));
    }
  }

  /// The app came back to the foreground. If the ride is still being
  /// supervised but the socket is down, reconnect now instead of waiting out a
  /// backoff that was meant for a flaky network; a refused ride is retried at
  /// once too.
  ///
  /// An "open" socket may be dead — the OS drops sockets of backgrounded apps
  /// and a ping needs ~40 s to notice. So the socket is checked (`readyState`),
  /// and with [verify] (the app was away long enough for that to be likely) it
  /// is simply replaced with a fresh connection; the server re-sends a check-in
  /// that is still open when the new socket connects.
  void onAppResumed({bool verify = false}) {
    if (_rideId == null || !_consent) return;
    if (state.value == ArsbWsState.connecting) return;
    final socket = _socket;
    if (socket != null) {
      if (socket.isOpen && !verify) return;
      _generation++; // the old socket's close callback must not count as a drop
      _closeSocket();
      _stableTimer?.cancel();
    }
    _retryTimer?.cancel();
    _retryTimer = null;
    _backoff.reset();
    _authRetried = false; // a fresh episode: one more session refresh is fair
    unawaited(_open(_generation));
  }

  /// Sends the driver's spoken reply ([wavBytes]: 16 kHz mono PCM WAV).
  /// False when there is no open socket to send it on.
  bool sendAudio(Uint8List wavBytes) {
    final socket = _socket;
    if (socket == null || state.value != ArsbWsState.connected || wavBytes.isEmpty) {
      return false;
    }
    return socket.send(encodeArsbAudioFrame(wavBytes));
  }

  /// The driver's explicit in-app "I'm OK" tap: sends exactly
  /// `{"type":"CONFIRM"}`. Only on an open, verified socket; false otherwise
  /// (the caller then falls back to a local acknowledgement). The server
  /// answers with a NUDGE.
  bool sendConfirm() {
    final socket = _socket;
    if (socket == null || state.value != ArsbWsState.connected) return false;
    return socket.send(encodeArsbConfirmFrame());
  }

  // ── connection lifecycle ──────────────────────────────────────────────────

  Future<void> _open(int gen) async {
    if (gen != _generation || _rideId == null) return;
    if (_socket != null || state.value == ArsbWsState.connecting) return;
    _retryTimer?.cancel();
    _retryTimer = null;
    _setState(ArsbWsState.connecting);

    final token = await _usableToken();
    if (gen != _generation) return;
    if (token.isEmpty) {
      _giveUp(); // no session to authenticate with
      return;
    }

    // Only the ride id is in the URL. The session token travels in a header, so
    // it never lands in request logs (Cloud Run logs every URL).
    final uri = _baseUri.replace(queryParameters: {'ride_id': _rideId!});
    final ArsbSocket socket;
    try {
      socket = await _connect(uri, {'Authorization': 'Bearer $token'});
    } on ArsbConnectRejected catch (e) {
      if (gen != _generation) return;
      await _onRefused(gen, httpStatus: e.httpStatus);
      return;
    } catch (_) {
      if (gen != _generation) return;
      _scheduleRetry(gen);
      return;
    }
    if (gen != _generation) {
      // The ride ended (or consent was withdrawn) while we were connecting.
      unawaited(socket.close(1000).catchError((_) {}));
      return;
    }
    _socket = socket;
    _setState(ArsbWsState.connected);
    _stableTimer?.cancel();
    _stableTimer = _timer(stableAfter, () {
      _backoff.reset();
      _authRetried = false;
    });
    _sub = socket.frames.listen(
      _onFrame,
      onDone: () => _onClosed(gen, socket),
      onError: (Object _) => _onClosed(gen, socket),
      cancelOnError: true,
    );
  }

  /// The latest access token, refreshed first if it is expired or about to be.
  Future<String> _usableToken() async {
    var token = _latestToken() ?? _jwt ?? '';
    final expiry = token.isEmpty ? null : jwtExpiry(token);
    if (expiry != null && !expiry.isAfter(_now().toUtc().add(tokenSkew))) {
      try {
        if (await _refreshToken()) token = _latestToken() ?? token;
      } catch (_) {}
    }
    return token;
  }

  void _onClosed(int gen, ArsbSocket socket) {
    if (gen != _generation || !identical(socket, _socket)) return;
    final code = socket.closeCode;
    _socket = null;
    _sub = null;
    _stableTimer?.cancel();
    if (code == kArsbCloseRideNotActive) {
      // "Not active (yet)" is not necessarily final: the ride may be about to
      // start, or the server briefly out of step. Try again, slowly.
      _log('server closed: ride not active');
      _refusedForNow(gen);
    } else if (code == kArsbCloseUnauthorized) {
      unawaited(_onRefused(gen, closeCode: code));
    } else {
      _scheduleRetry(gen);
    }
  }

  /// The server said no.
  ///
  /// Uvicorn turns a close-before-accept (4001 expired token, 4003, 1013
  /// gateway unreachable…) into a plain HTTP 403 on the upgrade, so a 403 is NOT
  /// proof the ride is refused for good — often it is a token that just expired
  /// or a hiccup. So:
  ///  * 401 / 403 / close 4001: refresh the session once and retry at once;
  ///  * throttling (408 / 425 / 429): the normal exponential backoff;
  ///  * anything else (403 that persists, 4003, 404…): retry slowly
  ///    ([slowRetry]) for as long as the ride is active — a ride that really is
  ///    not ours or not active keeps failing harmlessly, and one that becomes
  ///    active is picked up without the driver doing anything.
  Future<void> _onRefused(int gen, {int? httpStatus, int? closeCode}) async {
    final authLike =
        closeCode == kArsbCloseUnauthorized || httpStatus == 401 || httpStatus == 403;
    if (authLike && !_authRetried) {
      _authRetried = true;
      // Not "connected" any more, and not yet refused for good: mid-retry.
      _setState(ArsbWsState.retrying);
      var refreshed = false;
      try {
        refreshed = await _refreshToken();
      } catch (_) {}
      if (gen != _generation) return;
      if (refreshed) {
        await _open(gen);
        return;
      }
    }
    final throttled = httpStatus == 408 || httpStatus == 425 || httpStatus == 429;
    if (throttled) {
      _scheduleRetry(gen);
    } else {
      _refusedForNow(gen);
    }
  }

  void _scheduleRetry(int gen) {
    if (gen != _generation || _rideId == null) return;
    if (!_consent) {
      _setState(ArsbWsState.awaitingConsent);
      return;
    }
    _setState(ArsbWsState.retrying);
    final delay = _backoff.next();
    _retryTimer?.cancel();
    _retryTimer = _timer(delay, () {
      _retryTimer = null;
      unawaited(_open(gen));
    });
  }

  /// The server refused this ride for now: show it, and try again in
  /// [slowRetry], again and again until the ride ends. (No extra token
  /// refreshes on these — one per episode is enough.)
  void _refusedForNow(int gen) {
    _retryTimer?.cancel();
    _retryTimer = null;
    _stableTimer?.cancel();
    _setState(ArsbWsState.rejected);
    if (gen != _generation || _rideId == null || !_consent) return;
    _retryTimer = _timer(slowRetry, () {
      _retryTimer = null;
      unawaited(_open(gen));
    });
  }

  /// No session to authenticate with at all: nothing to retry until the app
  /// asks again (it does, on resume and on the next ride status change).
  void _giveUp() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _stableTimer?.cancel();
    _setState(ArsbWsState.rejected);
  }

  void _onFrame(dynamic raw) {
    final msg = ArsbMessage.tryParse(raw);
    if (msg == null) {
      _log('dropped an unreadable frame');
      return;
    }
    if (msg is ArsbUnknownMessage) {
      _log('ignoring unknown message type ${msg.type}');
      return;
    }
    // A late check-in for a ride that is already over must not wake the driver.
    if (msg is ArsbCheckInRequest && msg.rideId.isNotEmpty && msg.rideId != _rideId) return;
    if (!_messages.isClosed) _messages.add(msg);
  }

  void _closeSocket() {
    final socket = _socket;
    _socket = null;
    unawaited(_sub?.cancel());
    _sub = null;
    if (socket != null) unawaited(socket.close(1000).catchError((_) {}));
  }

  Future<void> _teardown() async {
    _generation++;
    _retryTimer?.cancel();
    _retryTimer = null;
    _stableTimer?.cancel();
    _stableTimer = null;
    _closeSocket();
    _rideId = null;
    _jwt = null;
    _authRetried = false;
    activeRideId.value = null;
    _setState(ArsbWsState.idle);
  }

  void _setState(ArsbWsState next) {
    if (state.value == next) return;
    state.value = next;
    _log('state -> ${next.name}');
  }

  /// Releases the consent subscription. The singleton lives for the whole app;
  /// this is for tests.
  @visibleForTesting
  Future<void> dispose() async {
    await _teardown();
    // Not awaited: nothing is listening any more, and awaiting a stream's
    // cancel/close can stall under a widget test's fake async zone.
    unawaited(_consentSub?.cancel());
    unawaited(_messages.close());
  }

  // Never logs a URL (it carries the token), a token, or any audio.
  static void _debugLog(String message) {
    if (kDebugMode) debugPrint('[arsb-ws] $message');
  }
}

/// Opens the real websocket. A refused upgrade (HTTP 4xx) is reported as
/// [ArsbConnectRejected] so the service can tell "the server said no" from
/// "the network is down".
Future<ArsbSocket> connectArsbSocket(Uri uri, Map<String, String> headers) async {
  final pending = WebSocket.connect(uri.toString(), headers: headers);
  try {
    final ws = await pending.timeout(const Duration(seconds: 10));
    // Protocol-level pings keep an otherwise quiet socket alive through
    // Cloud Run and carrier NATs, and surface a dead one within a minute.
    ws.pingInterval = const Duration(seconds: 20);
    return _IoArsbSocket(ws);
  } on TimeoutException {
    // The attempt may still complete later; do not leak that socket.
    unawaited(pending.then((ws) => ws.close()).catchError((Object _) {}));
    rethrow;
  } on WebSocketException catch (e) {
    final status = e.httpStatusCode;
    if (status != null && status >= 400 && status < 500) {
      throw ArsbConnectRejected(status);
    }
    rethrow;
  }
}

class _IoArsbSocket implements ArsbSocket {
  _IoArsbSocket(this._ws);

  final WebSocket _ws;

  @override
  Stream<dynamic> get frames => _ws;

  @override
  int? get closeCode => _ws.closeCode;

  @override
  bool get isOpen => _ws.readyState == WebSocket.open;

  @override
  bool send(String data) {
    try {
      _ws.add(data);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> close([int? code, String? reason]) => _ws.close(code, reason);
}
