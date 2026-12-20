import 'package:riden_driver_app/utils/backend_id.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/chat/chat_realtime.dart';
import 'package:riden_driver_app/chat/incoming_call_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/controllers/complaint_thread_controller.dart';
import 'package:riden_driver_app/models/route_change_event.dart';
import 'package:riden_driver_app/services/driver_cards_feed.dart';
import 'package:riden_driver_app/services/lost_found_service.dart';
import 'package:riden_driver_app/services/notification_router.dart';
import 'package:riden_driver_app/services/pickup_move_controller.dart';
import 'package:riden_driver_app/services/ride_check_prompt.dart';
import 'package:riden_driver_app/services/ride_offer_inbox.dart';
import 'package:riden_driver_app/services/route_change_inbox.dart';
import 'package:riden_driver_app/services/server_offline_service.dart';
import 'package:riden_driver_app/services/trip_issue_push.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

/// Driver-wide realtime channel: wss://…/ws/driver/{driver_id}?token=…
///
/// The backend pushes ride offers, assignment, chat nudges, call
/// signalling and early-end notices over this socket. The app never opened
/// it — every one of those signals was replaced by a 2–5 s REST poll, and
/// targeted `ride_offer`s were ignored in favour of the global /available
/// list. This service keeps ONE connection alive while the driver is
/// signed in and routes each event to the code that already handles it.
///
/// Connection rules:
///  * at most one live socket: a pending reconnect timer is cancelled when
///    [ensureConnected] connects, [_connect] no-ops while a socket for the
///    driver is live, and a socket that is replaced is closed;
///  * every socket gets a generation; a listener whose generation is no
///    longer current routes nothing (a replaced socket's late frames or
///    close are ignored);
///  * auth: the server rejects a stale token either with close code 4401
///    (accept-then-close) or — today — by closing before accept, which
///    uvicorn turns into an HTTP 403 handshake failure. Both start an "auth
///    episode": ONE token refresh, then reconnects backing off 2 s, 4 s, …
///    capped at 30 s. The episode (and the reconnect counter) ends only
///    when the server sends a real frame — an accept-then-close server
///    lets the connect "succeed" first, so a connect alone proves nothing;
///  * 4403 (wrong driver) and 4404 are terminal: no reconnect for that
///    driver + token until a new login (new token) or a new ride
///    ([clearTerminalBlock]);
///  * liveness: a ping goes out every [pingInterval]; when no frame (pong or
///    otherwise) arrives within two intervals the link is treated as
///    half-open, closed and reconnected.
class DriverSocketService {
  DriverSocketService._();
  static final DriverSocketService I = DriverSocketService._();

  WebSocket? _socket;
  StreamSubscription<dynamic>? _sub;
  // Bumped whenever the live socket changes (new socket, drop, disconnect):
  // a listener only routes frames while its generation is current.
  int _gen = 0;
  Timer? _ping;
  Timer? _liveness;
  Timer? _reconnect;
  int _attempts = 0;
  String _connectedFor = '';
  // True while WebSocket.connect is in flight — _socket is still null then,
  // so without this a second ensureConnected (login + refreshProfile both
  // call it) opened a duplicate socket whose onDone later nulled the live one.
  bool _connecting = false;
  // An auth rejection already triggered one token refresh; a further one
  // backs off instead of refreshing again. Cleared once the server sends a
  // frame (it accepted us) and on disconnect.
  bool _authRefreshTried = false;
  // Auth rejections in the current episode (drives the 2/4/8… s backoff).
  int _authFailures = 0;
  // The token the current/last socket was opened with.
  String _socketToken = '';
  // Set by a terminal close (4403/4404): driver id + token that may not
  // reconnect until a new login or a new ride.
  String _blockedFor = '';
  String _blockedToken = '';
  bool get isConnected => _socket != null;

  /// True after a 4403/4404 close, until a new login / ride.
  @visibleForTesting
  bool get isTerminallyBlocked => _blockedFor.isNotEmpty;

  static const _terminalCloseCodes = {4401, 4403, 4404};
  // Auth-rejected close: the token in the query string expired or was
  // revoked. Not permanently terminal — a refreshed session can reconnect.
  // 4403 (token valid, wrong driver) is: refreshing cannot fix it.
  static const _authCloseCodes = {4401};

  /// Keepalive cadence; the link is declared dead after two of these
  /// without any frame. Tests shorten it.
  @visibleForTesting
  static Duration pingInterval = const Duration(seconds: 25);

  /// Refreshes the session token; true when a new token was stored. Tests
  /// swap it; the default goes through [AuthController.refreshToken].
  @visibleForTesting
  static Future<bool> Function() tokenRefresher = _refreshViaAuth;

  /// First auth-episode backoff; doubles per rejection, capped at
  /// [_authBackoffCap]. Tests shorten it.
  @visibleForTesting
  static Duration authBackoffBase = const Duration(seconds: 2);
  static const Duration _authBackoffCap = Duration(seconds: 30);

  static Future<bool> _refreshViaAuth() async {
    if (!Get.isRegistered<AuthController>()) return false;
    return Get.find<AuthController>().refreshToken();
  }

  /// Idempotent: (re)connects only when signed in and not already connected
  /// for this driver id.
  void ensureConnected() {
    // This service uses dart:io WebSocket.connect. The web app continues to
    // receive ride offers through BookingController's REST polling instead.
    if (kIsWeb) return;
    if (!Get.isRegistered<AuthController>()) return;
    final auth = Get.find<AuthController>();
    final token = auth.token.value;
    // The socket path must carry the backend id: right after sign-in the
    // stored user id can still be the email or Firebase uid, which the
    // server answers with 4403 (and this service then stops retrying).
    final id = backendDriverId(storedId: auth.userId.value, token: token);
    if (id.isEmpty || token.isEmpty) return;
    if ((_socket != null || _connecting) && _connectedFor == id) return;
    // 4403/4404 for this driver + token: only a new login (new token) or a
    // new ride may try again.
    if (_blockedFor == id && _blockedToken == token) return;
    _blockedFor = '';
    _blockedToken = '';
    // A reconnect armed by an earlier failure would otherwise fire after
    // this connect succeeded and open a second socket.
    _reconnect?.cancel();
    _reconnect = null;
    _connectedFor = id;
    _connect(id, token);
  }

  Future<void> _connect(String id, String token) async {
    if (_connecting) return;
    if (_socket != null && _connectedFor == id) return; // already live
    _connecting = true;
    _socketToken = token;
    WebSocket? ws;
    var authRejected = false;
    try {
      ws = await connector(
        ApiConstants.driverWsUrl(id, token),
        headers: ApiConstants.wsAuthHeaders(token),
      ).timeout(const Duration(seconds: 10));
      if (_connectedFor != id) {
        // disconnect()/a different driver signed in while connecting.
        ws.close();
        if (_connectedFor.isNotEmpty) _scheduleReconnect();
        return;
      }
      _reconnect?.cancel();
      _reconnect = null;
      _detach(close: true); // the socket this one replaces, if any
      final gen = ++_gen;
      _socket = ws;
      ChatRealtime.I.socketConnected.value = true;
      // _attempts / the auth episode are NOT reset here: an
      // accept-then-close server makes this connect succeed and closes with
      // 4401 a moment later. The first real frame resets them.
      _sub = ws.listen(
        (data) {
          if (gen != _gen) return; // a replaced socket's late frame
          _armLiveness(gen);
          // The server really talks to us: the auth episode is over.
          _attempts = 0;
          _authFailures = 0;
          _authRefreshTried = false;
          try {
            final map = json.decode(data as String);
            if (map is Map<String, dynamic>) _handle(map);
          } catch (e) {
            // ignore: avoid_print
            debugLog('[driver-ws] bad frame: $e');
          }
        },
        // Only this socket's own close may tear down state — a leaked or
        // replaced connection's late onDone must not null the live socket.
        onDone: () => _onDone(ws!, gen),
        onError: (_) => _onDone(ws!, gen),
        cancelOnError: false,
      );
      _startPing(gen);
      _armLiveness(gen);
      // ignore: avoid_print
      debugLog('[driver-ws] connected as $id');
    } catch (e) {
      // ignore: avoid_print
      debugLog('[driver-ws] connect failed: $e');
      if (ws != null && _socket == ws) _detach(close: true);
      if (isHandshakeAuthRejection(e)) {
        authRejected = true;
      } else {
        _scheduleReconnect();
      }
    } finally {
      _connecting = false;
    }
    if (authRejected) await _onAuthRejected();
  }

  /// The server refused the upgrade in a way that means "bad token": today
  /// the backend closes 4401/4403 BEFORE accept, which uvicorn answers with
  /// HTTP 403, so the client never sees the close code. A 401/403 status —
  /// or a non-upgraded handshake that carried no status — counts; other
  /// statuses (5xx during a deploy, 404) are plain network failures.
  @visibleForTesting
  static bool isHandshakeAuthRejection(Object e) {
    if (e is! WebSocketException) return false;
    final status = e.httpStatusCode;
    if (status == 401 || status == 403) return true;
    return status == null && e.message.contains('not upgraded');
  }

  /// Auth rejection (close 4401 or handshake 401/403). One token refresh
  /// per episode, then a reconnect after 2 s, 4 s, 8 s … (capped at 30 s);
  /// further rejections in the same episode only back off.
  Future<void> _onAuthRejected() async {
    if (_connectedFor.isEmpty) return;
    final id = _connectedFor;
    _authFailures++;
    if (!_authRefreshTried) {
      _authRefreshTried = true;
      try {
        await tokenRefresher();
      } catch (_) {}
      if (_connectedFor != id) return; // signed out / switched meanwhile
    }
    _reconnect?.cancel();
    final exp = (_authFailures - 1).clamp(0, 10);
    var delay = authBackoffBase * (1 << exp);
    if (delay > _authBackoffCap) delay = _authBackoffCap;
    _reconnect = Timer(delay, () {
      _reconnect = null;
      if (_connectedFor != id || !Get.isRegistered<AuthController>()) return;
      final token = Get.find<AuthController>().token.value;
      if (token.isEmpty) return;
      _connect(id, token);
    });
  }

  void _onDone(WebSocket ws, int gen) {
    if (gen != _gen || _socket != ws) return; // a stale socket's close
    final code = ws.closeCode;
    _detach(close: false);
    if (code != null && _authCloseCodes.contains(code)) {
      // The token in the URL went stale: refresh the session (once per
      // episode) and re-arm with backoff — otherwise the realtime channel
      // stayed dead for the rest of the shift after the first mid-shift
      // token expiry, or hammered the server with refreshes.
      // ignore: avoid_print
      debugLog('[driver-ws] closed with $code — refreshing the token');
      _onAuthRejected();
      return;
    }
    if (code != null && _terminalCloseCodes.contains(code)) {
      // 4403 wrong driver / 4404 unknown driver: retrying cannot help.
      // ignore: avoid_print
      debugLog('[driver-ws] closed with $code — not reconnecting');
      _blockedFor = _connectedFor;
      _blockedToken = _socketToken;
      _connectedFor = '';
      _reconnect?.cancel();
      _reconnect = null;
      return;
    }
    _scheduleReconnect();
  }

  /// A new ride lifts a 4403/4404 block (the next [ensureConnected] tries
  /// again); a new login does so by bringing a new token.
  void clearTerminalBlock() {
    if (_blockedFor.isEmpty) return;
    _blockedFor = '';
    _blockedToken = '';
    ensureConnected();
  }

  /// Drops the live socket: listener, keepalive and liveness stop, and its
  /// generation is retired so nothing it still emits is routed.
  void _detach({required bool close}) {
    _gen++;
    _ping?.cancel();
    _ping = null;
    _liveness?.cancel();
    _liveness = null;
    final sub = _sub;
    final ws = _socket;
    _sub = null;
    _socket = null;
    ChatRealtime.I.socketConnected.value = false;
    try {
      sub?.cancel();
    } catch (_) {}
    if (close) {
      try {
        ws?.close();
      } catch (_) {}
    }
  }

  void _scheduleReconnect() {
    if (_connectedFor.isEmpty) return;
    _attempts++;
    _reconnect?.cancel();
    _reconnect = Timer(Duration(seconds: (_attempts * 3).clamp(3, 30)), () {
      _reconnect = null;
      if (!Get.isRegistered<AuthController>()) return;
      final auth = Get.find<AuthController>();
      if (auth.token.value.isEmpty || _connectedFor.isEmpty) return;
      _connect(_connectedFor, auth.token.value);
    });
  }

  void _startPing(int gen) {
    _ping?.cancel();
    _ping = Timer.periodic(pingInterval, (_) {
      if (gen != _gen) return;
      try {
        _socket?.add(
          json.encode({
            'event': 'ping',
            'ride_id': '',
            'payload': const <String, dynamic>{},
          }),
        );
      } catch (_) {}
    });
  }

  /// (Re)starts the dead-link deadline: two ping intervals with no frame
  /// at all (the server answers every ping with a pong) means the socket is
  /// half-open — close it and reconnect instead of waiting minutes for the
  /// OS to notice.
  void _armLiveness(int gen) {
    _liveness?.cancel();
    _liveness = Timer(pingInterval * 2, () {
      if (gen != _gen || _socket == null) return;
      // ignore: avoid_print
      debugLog(
        '[driver-ws] no frame in ${(pingInterval * 2).inSeconds}s — reconnecting',
      );
      _detach(close: true);
      _scheduleReconnect();
    });
  }

  void _handle(Map<String, dynamic> p) {
    // A few frames may be keyed by `type` rather than `event` (the
    // `destination_changed` alias, and the staff-update frames below);
    // every other frame is read by `event`.
    final type = p['type']?.toString();
    final event =
        p['event']?.toString() ??
        (_typeKeyedEvents.contains(type) ? type! : '');
    switch (event) {
      case 'pong':
        break;
      case 'ride_offer':
        // Same path as the `ride_offer` push (Phase K Item 9 F1): record the
        // window + stops, re-read /available; a repeat for the same ride
        // (push first, or a duplicate frame) is dropped. See RideOfferInbox.
        RideOfferInbox.I.receive(p, source: OfferSignal.socket);
        break;
      case 'ride_assigned':
      case 'new_booking':
        // A targeted offer — pull the list straight away instead of
        // waiting for the next poll. Deliberately no sound here: the fetch
        // this triggers already surfaces the request through home.dart's
        // _presentRideRequest(), which plays the dedicated ride-request
        // sound once — playing a second, different sound here as well
        // made every incoming offer audibly double-ring.
        try {
          final bookings = Get.find<BookingController>();
          // record() ignores frames without an offer window (these two
          // never carry one today).
          bookings.offerWindows.record(p);
          if (event == 'ride_assigned' && p['dispatched_by'] != null) {
            // Ops dispatched this ride to us (airport queue): it is already
            // ours, so it is not on /available — load it as the active ride.
            bookings.fetchActiveBooking();
          } else if (!RideOfferInbox.I.isOpen(p['ride_id']?.toString() ?? '')) {
            // The matcher sends ride_assigned right after each ride_offer:
            // that offer already triggered the fetch.
            bookings.fetchAvailableRides();
          }
        } catch (_) {}
        break;
      case 'incoming_call':
        NotificationRouter.openFromData({
          'type': 'incoming_call',
          'call_id': p['call_id'],
          'ride_id': p['ride_id'],
          'caller_name': p['caller_name'] ?? 'Passenger',
        });
        break;
      case 'lost_found_update':
        // Support connected / closed a lost & found case: an open trip
        // sheet re-reads it.
        LostFoundService.changes.value++;
        break;
      case 'complaint.message':
        // Support replied on a complaint: an open thread re-reads now
        // instead of on its next poll.
        ComplaintThreadController.openFor(
          p['complaint_id']?.toString() ?? '',
        )?.reload();
        break;
      case 'complaint_status':
        // Staff changed a complaint's status: an open thread and a loaded
        // complaints list re-read (shared with the complaint pushes).
        NotificationRouter.refreshForUpdate({...p, 'type': 'complaint_status'});
        break;
      case 'profile_change_reviewed':
        // An admin approved / rejected a profile edit: re-read the requests
        // (badges, "Not approved" note) and the profile. The push, if it
        // also arrives, shows the banner.
        NotificationRouter.refreshForUpdate({
          ...p,
          'type': 'profile_change_reviewed',
        });
        break;
      case 'support_typing':
      case 'support_messages_read':
      case 'support_ticket_closed':
      case 'typing':
      case 'messages_read':
        // An open chat sheet updates its typing line / read ticks / closed
        // state from this; nothing else needs it.
        ChatRealtime.I.receive(p);
        break;
      case 'ride_message':
      case 'support_message':
        // The open sheet reloads now (its support poll is slow while this
        // socket is up); the bell re-reads unread counts.
        ChatRealtime.I.receive(p);
        try {
          Get.find<BookingController>().refreshChatNotifications();
        } catch (_) {}
        break;
      case 'ride_offer_expired':
        try {
          Get.find<BookingController>().onOfferExpired(
            p['ride_id']?.toString() ?? '',
            p['reason']?.toString() ?? '',
          );
        } catch (_) {}
        break;
      case 'ride_route_updated':
      case 'destination_changed':
        // The same change can arrive twice (driver frame + ride broadcast)
        // and again as the alias: the inbox handles it once.
        _onRouteChange(p);
        break;
      case 'ride_offer_updated':
        // The rider edited the route of the offer on screen.
        try {
          Get.find<BookingController>().onOfferUpdated(p);
        } catch (_) {}
        break;
      case 'trip_issue_resolved':
      case 'trip_issue_updated':
        TripIssuePush.handle(p, opened: false);
        break;
      case 'ride_ended_early':
        try {
          Get.find<BookingController>().pokeCancellationWatcher();
        } catch (_) {}
        break;
      case 'ride_cancelled':
        // Carries cancelled_by / no_show / reason: the ride closes now, not
        // on the next status poll (which stays as the fallback).
        try {
          Get.find<BookingController>().onRideCancelledFrame(p);
        } catch (_) {}
        break;
      case 'ride_check':
        // "Everything OK?" (backend ride_check_service: long stop / route
        // deviation mid-trip). A banner, never a dialog over the controls.
        try {
          RideCheckPrompt.handleFrame(p);
        } catch (_) {}
        break;
      case 'ride_updated':
        // Rider-side change on a ride (e.g. a new pickup PIN): the controller
        // re-reads it when it is the one on screen and ignores the rest.
        try {
          Get.find<BookingController>().onRideUpdatedFrame(p);
        } catch (_) {}
        break;
      case 'driver_card':
        // A server-fed ARSB card (next ride / Thrust / brief / anomaly):
        // queued by kind, deduped by id. Ignored while the queue flag is off.
        DriverCardsFeed.I.onFrame(p);
        break;
      case 'swap_offer':
        // Wrong-car swap: this driver's rider got into another car, and the
        // other car's rider is offered instead (accept / decline / timeout).
        try {
          Get.find<BookingController>().onSwapOfferFrame(p);
        } catch (_) {}
        break;
      case 'ride_swapped_away':
        // ...and the ride on screen is gone: cleared without cancel UI.
        try {
          Get.find<BookingController>().onRideSwappedAwayFrame(p);
        } catch (_) {}
        break;
      case 'pickup_moved':
      case 'pickup_move_declined':
        // The rider's answer to "meet here instead" (Part D): the pickup
        // moves (marker, route, shared route) or the driver is told.
        try {
          PickupMoveController.I.onFrame(p);
        } catch (_) {}
        break;
      case 'waiting_fee_started':
        try {
          Get.find<BookingController>().onWaitingFeeStarted(p);
        } catch (_) {}
        break;
      case 'presence_offline':
        // The server took this driver offline (HOS limit, left the licensed
        // jurisdiction): flip the app offline like Go Offline, without
        // posting /presence/offline again. Never mid-ride.
        unawaited(ServerOfflineService.I.onSocketFrame(p));
        break;
      case 'call_ended':
      case 'call_timeout':
        // The rider hung up, or nobody answered in time: stop the ringing
        // screen for that call (it rang forever before).
        IncomingCallScreen.callEndedRemotely(p['call_id']?.toString() ?? '');
        break;
      case 'error':
        // ignore: avoid_print
        debugLog('[driver-ws] server error: ${p['message']}');
        break;
      default:
        // Call state, typing, read receipts, waiting fee etc. — handled by
        // the screens that poll for them; logged so a new event is visible.
        // ignore: avoid_print
        debugLog('[driver-ws] unhandled $event');
    }
  }

  /// Frames that may name themselves by `type` only.
  static const _typeKeyedEvents = {
    'destination_changed',
    'complaint_status',
    'profile_change_reviewed',
  };

  /// A stop was added/removed or the destination changed.
  void _onRouteChange(Map<String, dynamic> p) =>
      RouteChangeInbox.I.receive(p, RouteChangeSource.frame);

  /// Opens the socket. Tests swap it for a fake.
  @visibleForTesting
  static Future<WebSocket> Function(String url, {Map<String, dynamic>? headers})
  connector = (url, {headers}) => WebSocket.connect(url, headers: headers);

  /// Tests: where a delivered route update goes instead of the
  /// [BookingController] (a shorthand for [RouteChangeInbox.sink]).
  @visibleForTesting
  set routeUpdateSink(void Function(Map<String, dynamic> payload)? sink) =>
      RouteChangeInbox.I.sink = sink == null ? null : (p, _) => sink(p);

  /// Tests: feed one decoded socket frame through the event switch.
  @visibleForTesting
  void handleFrameForTest(Map<String, dynamic> frame) => _handle(frame);

  void disconnect() {
    _connectedFor = '';
    _authRefreshTried = false;
    _authFailures = 0;
    _blockedFor = '';
    _blockedToken = '';
    _attempts = 0;
    _reconnect?.cancel();
    _reconnect = null;
    _detach(close: true);
  }
}
