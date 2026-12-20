import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/arsb_message.dart';
import 'package:riden_driver_app/services/arsb_ws_service.dart';

import 'support/fake_arsb_socket.dart';
import 'support/fake_timers.dart';

/// A JWT whose payload carries just `exp` (seconds since the epoch).
String jwtWithExp(DateTime exp) {
  String b64(Map<String, dynamic> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${b64({'alg': 'HS256'})}.${b64({'exp': exp.millisecondsSinceEpoch ~/ 1000})}.sig';
}

class Harness {
  Harness({
    this.consent = true,
    String? token = 'tok-1',
    this.refreshResult = true,
    List<Object>? script,
  })  : currentToken = token,
        connector = FakeConnector(script),
        clock = FakeClock() {
    timers = FakeTimers(clock: clock);
    consentChanges = StreamController<bool>.broadcast();
    service = ArsbWsService.custom(
      connector: connector.call,
      timer: timers.create,
      consentGiven: () async {
        consentChecks++;
        if (consentThrows) throw StateError('consent unreadable');
        return consent;
      },
      consentChanges: consentChanges.stream,
      latestToken: () => currentToken,
      refreshToken: () async {
        refreshCalls++;
        if (refreshResult) currentToken = 'tok-refreshed-$refreshCalls';
        return refreshResult;
      },
      now: clock.call,
      backoff: ArsbBackoff(jitter: 0),
      logger: (_) {},
    );
  }

  bool consent;
  bool consentThrows = false;
  String? currentToken;
  bool refreshResult;
  int refreshCalls = 0;
  int consentChecks = 0;
  final FakeConnector connector;
  final FakeClock clock;
  late final FakeTimers timers;
  late final StreamController<bool> consentChanges;
  late final ArsbWsService service;

  ArsbWsState get state => service.state.value;

  /// Gives scheduled microtasks / futures a chance to run.
  Future<void> settle() => pumpEventQueue();

  /// Fires the pending reconnect timer and lets the attempt run.
  Future<void> fireRetry() async {
    expect(timers.fireFirst(), isTrue, reason: 'expected a pending reconnect timer');
    await settle();
  }

  Future<void> dispose() async {
    await service.dispose();
    await consentChanges.close();
  }
}

void main() {
  group('ArsbBackoff', () {
    test('doubles from 1 s and caps at 30 s', () {
      final b = ArsbBackoff(jitter: 0);
      expect(
        List.generate(9, (_) => b.next().inSeconds),
        [1, 2, 4, 8, 16, 30, 30, 30, 30],
      );
    });

    test('reset starts the ladder over', () {
      final b = ArsbBackoff(jitter: 0);
      b.next();
      b.next();
      b.next();
      expect(b.attempts, 3);
      b.reset();
      expect(b.attempts, 0);
      expect(b.next(), const Duration(seconds: 1));
    });

    test('never overflows however long the outage', () {
      final b = ArsbBackoff(jitter: 0);
      for (var i = 0; i < 500; i++) {
        expect(b.next(), lessThanOrEqualTo(const Duration(seconds: 30)));
      }
    });

    test('jitter only shortens a delay and never exceeds the cap', () {
      final b = ArsbBackoff(random: math.Random(7));
      for (var i = 0; i < 200; i++) {
        final d = b.next();
        expect(d, lessThanOrEqualTo(const Duration(seconds: 30)));
        expect(d, greaterThanOrEqualTo(Duration.zero));
      }
      // The first delay is 1 s shortened by at most 20 %.
      final first = ArsbBackoff(random: math.Random(1)).next();
      expect(first, lessThanOrEqualTo(const Duration(seconds: 1)));
      expect(first, greaterThanOrEqualTo(const Duration(milliseconds: 800)));
    });
  });

  group('jwtExpiry', () {
    test('reads the exp claim', () {
      final exp = DateTime.utc(2027, 1, 2, 3, 4, 5);
      expect(jwtExpiry(jwtWithExp(exp)), exp);
    });

    test('returns null for anything unreadable', () {
      expect(jwtExpiry(''), isNull);
      expect(jwtExpiry('not-a-jwt'), isNull);
      expect(jwtExpiry('a.b.c'), isNull);
      expect(jwtExpiry('a.${base64Url.encode(utf8.encode('{"sub":"1"}'))}.c'), isNull);
    });
  });

  group('connecting', () {
    test('opens ws/checkin with the ride id and the driver token', () async {
      final h = Harness(script: [FakeArsbSocket()]);
      await h.service.connectToRide('ride-9', 'ignored-when-session-has-token');

      expect(h.connector.attempts, 1);
      final uri = h.connector.uris.single;
      expect(uri.scheme, 'wss');
      expect(uri.host, 'arsb-m02-jlctkquvna-nn.a.run.app');
      expect(uri.path, '/ws/checkin');
      // The ride id is the ONLY thing in the URL...
      expect(uri.queryParameters, {'ride_id': 'ride-9'});
      expect(uri.toString(), isNot(contains('tok-1')), reason: 'the token must never reach request logs');
      expect(uri.hasQuery && uri.query.contains('token'), isFalse);
      // ...the session travels in the Authorization header.
      expect(h.connector.headers.single, {'Authorization': 'Bearer tok-1'});
      expect(h.state, ArsbWsState.connected);
      expect(h.service.activeRideId.value, 'ride-9');
      expect(h.service.isConnected, isTrue);
      await h.dispose();
    });

    test('uses the token it was given when the session cannot say', () async {
      // e.g. the auth controller is not registered: the session answers null.
      final h = Harness(token: null, script: [FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'given-jwt');
      expect(h.connector.headers.single['Authorization'], 'Bearer given-jwt');
      await h.dispose();
    });

    test('a signed-out session (empty token) never connects on a stale one', () async {
      final h = Harness(token: '', script: [FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'stale-jwt');
      expect(h.connector.attempts, 0);
      expect(h.state, ArsbWsState.rejected);
      await h.dispose();
    });

    test('with no token anywhere it gives up instead of connecting', () async {
      final h = Harness(token: null, script: [FakeArsbSocket()]);
      await h.service.connectToRide('r1', '');
      expect(h.connector.attempts, 0);
      expect(h.state, ArsbWsState.rejected);
      await h.dispose();
    });

    test('an empty ride id is ignored', () async {
      final h = Harness(script: [FakeArsbSocket()]);
      await h.service.connectToRide('', 'jwt');
      expect(h.connector.attempts, 0);
      expect(h.state, ArsbWsState.idle);
      await h.dispose();
    });

    test('calling again for the same ride does not open a second socket', () async {
      final h = Harness(script: [FakeArsbSocket(), FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      await h.service.connectToRide('r1', 'jwt');
      await h.service.connectToRide('r1', 'jwt');
      expect(h.connector.attempts, 1);
      await h.dispose();
    });

    test('a different ride closes the old socket and opens a new one', () async {
      final first = FakeArsbSocket();
      final second = FakeArsbSocket();
      final h = Harness(script: [first, second]);
      await h.service.connectToRide('r1', 'jwt');
      await h.service.connectToRide('r2', 'jwt');
      await h.settle();
      expect(first.closed, isTrue);
      expect(h.connector.attempts, 2);
      expect(h.connector.uris.last.queryParameters['ride_id'], 'r2');
      expect(h.service.activeRideId.value, 'r2');
      await h.dispose();
    });

    test('disconnect closes the socket, forgets the ride and cancels timers', () async {
      final socket = FakeArsbSocket();
      final h = Harness(script: [socket]);
      await h.service.connectToRide('r1', 'jwt');
      expect(h.timers.active, isNotEmpty); // the stability timer

      await h.service.disconnect();
      expect(socket.closed, isTrue);
      expect(socket.closedWithCode, 1000);
      expect(h.state, ArsbWsState.idle);
      expect(h.service.activeRideId.value, isNull);
      expect(h.service.rideId, isNull);
      expect(h.timers.active, isEmpty);
      await h.dispose();
    });

    test('disconnect is safe when nothing is connected, and idempotent', () async {
      final h = Harness();
      await h.service.disconnect();
      await h.service.disconnect();
      expect(h.state, ArsbWsState.idle);
      await h.dispose();
    });

    test('an in-flight connect that completes after disconnect closes its socket', () async {
      final socket = FakeArsbSocket();
      final gate = Completer<void>();
      final h = Harness(script: [socket]);
      h.connector.gate = gate;
      final pending = h.service.connectToRide('r1', 'jwt');
      await h.settle();

      await h.service.disconnect();
      gate.complete();
      await pending;
      await h.settle();

      expect(socket.closed, isTrue);
      expect(h.state, ArsbWsState.idle);
      expect(h.timers.active, isEmpty);
      await h.dispose();
    });
  });

  group('reconnect policy', () {
    test('retries with 1, 2, 4, 8, 16, then 30 s delays', () async {
      final h = Harness(script: [
        for (var i = 0; i < 8; i++) const SocketFailure(),
      ]);
      await h.service.connectToRide('r1', 'jwt');
      expect(h.state, ArsbWsState.retrying);

      final seen = <int>[h.timers.active.single.delay.inSeconds];
      for (var i = 0; i < 6; i++) {
        await h.fireRetry();
        seen.add(h.timers.active.single.delay.inSeconds);
      }
      expect(seen, [1, 2, 4, 8, 16, 30, 30]);
      expect(h.connector.attempts, 7);
      await h.dispose();
    });

    test('a dropped connection is retried', () async {
      final first = FakeArsbSocket();
      final second = FakeArsbSocket();
      final h = Harness(script: [first, second]);
      await h.service.connectToRide('r1', 'jwt');
      expect(h.state, ArsbWsState.connected);

      await first.serverClose(1006);
      await h.settle();
      expect(h.state, ArsbWsState.retrying);
      expect(h.timers.active.single.delay, const Duration(seconds: 1));

      await h.fireRetry();
      expect(h.state, ArsbWsState.connected);
      expect(h.connector.attempts, 2);
      await h.dispose();
    });

    test('the backoff resets once a connection has proved stable', () async {
      final sockets = [FakeArsbSocket(), FakeArsbSocket(), FakeArsbSocket()];
      final h = Harness(script: [...sockets]);
      await h.service.connectToRide('r1', 'jwt');

      // Drop 1 (unstable): retry in 1 s.
      await sockets[0].serverClose();
      await h.settle();
      expect(h.timers.active.single.delay, const Duration(seconds: 1));
      await h.fireRetry();

      // Drop 2 (unstable): the ladder continues -> 2 s.
      await sockets[1].serverClose();
      await h.settle();
      expect(h.timers.active.single.delay, const Duration(seconds: 2));
      await h.fireRetry();
      expect(h.state, ArsbWsState.connected);

      // The third connection stays up past the stability window.
      final stable = h.timers.active.firstWhere((t) => t.delay == h.service.stableAfter);
      stable.fire();
      await sockets[2].serverClose();
      await h.settle();
      expect(h.timers.active.single.delay, const Duration(seconds: 1),
          reason: 'a stable connection resets the ladder');
      await h.dispose();
    });

    test('a connection that drops before it is stable keeps climbing', () async {
      final sockets = [for (var i = 0; i < 4; i++) FakeArsbSocket()];
      final h = Harness(script: [...sockets]);
      await h.service.connectToRide('r1', 'jwt');
      final delays = <int>[];
      for (var i = 0; i < 3; i++) {
        await sockets[i].serverClose();
        await h.settle();
        delays.add(h.timers.active.single.delay.inSeconds);
        await h.fireRetry();
      }
      expect(delays, [1, 2, 4]);
      await h.dispose();
    });

    test('a 429 or other 4xx-that-is-not-terminal handshake is retried', () async {
      final h = Harness(script: [const ArsbConnectRejected(429), FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      expect(h.state, ArsbWsState.retrying);
      await h.fireRetry();
      expect(h.state, ArsbWsState.connected);
      await h.dispose();
    });

    test('disconnect during a backoff stops the retry for good', () async {
      final h = Harness(script: [const SocketFailure(), FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      final timer = h.timers.active.single;
      await h.service.disconnect();
      expect(timer.cancelled, isTrue);
      expect(h.connector.attempts, 1);
      await h.dispose();
    });

    test('a stale timer firing after disconnect does nothing', () async {
      final h = Harness(script: [const SocketFailure(), FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      final timer = h.timers.active.single;
      await h.service.disconnect();
      // Even if the platform runs the callback anyway:
      timer.cancelled = false;
      timer.fire();
      await h.settle();
      expect(h.connector.attempts, 1);
      expect(h.state, ArsbWsState.idle);
      await h.dispose();
    });
  });

  group('refusals are never final while the ride is active', () {
    test('close 4003 (ride not active): rejected for now, retried slowly — not immediately, not never', () async {
      final socket = FakeArsbSocket();
      final h = Harness(script: [socket, FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');

      await socket.serverClose(kArsbCloseRideNotActive);
      await h.settle();

      expect(h.state, ArsbWsState.rejected);
      expect(h.connector.attempts, 1, reason: 'no hot loop');
      expect(h.refreshCalls, 0, reason: '4003 is not a token problem');
      expect(h.timers.active.single.delay, h.service.slowRetry);
      expect(h.service.slowRetry.inSeconds, inInclusiveRange(30, 60));

      await h.fireRetry(); // the ride has become active
      expect(h.state, ArsbWsState.connected);
      await h.dispose();
    });

    test('HTTP 403 (Uvicorn\'s close-before-accept): refreshes the token and retries AT ONCE', () async {
      final h = Harness(script: [const ArsbConnectRejected(403), FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');

      // The old behaviour gave up here for good. A 403 is often just an
      // expired token or a gateway hiccup.
      expect(h.refreshCalls, 1);
      expect(h.connector.attempts, 2);
      expect(h.connector.headers.last['Authorization'], 'Bearer tok-refreshed-1');
      expect(h.state, ArsbWsState.connected);
      await h.dispose();
    });

    test('a 403 that persists keeps being retried slowly, with no further refreshes', () async {
      final h = Harness(script: [
        const ArsbConnectRejected(403),
        const ArsbConnectRejected(403),
        const ArsbConnectRejected(403),
        const ArsbConnectRejected(403),
        FakeArsbSocket(),
      ]);
      await h.service.connectToRide('r1', 'jwt');
      expect(h.state, ArsbWsState.rejected);
      expect(h.connector.attempts, 2, reason: 'first try + the one refreshed retry');
      expect(h.timers.active.single.delay, h.service.slowRetry);

      await h.fireRetry(); // slow retry 1: refused again
      expect(h.state, ArsbWsState.rejected);
      expect(h.timers.active.single.delay, h.service.slowRetry);
      await h.fireRetry(); // slow retry 2: refused again
      expect(h.state, ArsbWsState.rejected);
      expect(h.refreshCalls, 1, reason: 'the refresh token is not hammered');

      await h.fireRetry(); // slow retry 3: the ride is now ours / active
      expect(h.state, ArsbWsState.connected);
      expect(h.connector.attempts, 5);
      await h.dispose();
    });

    test('close 4001 refreshes the session once and reconnects with the new token', () async {
      final first = FakeArsbSocket();
      final second = FakeArsbSocket();
      final h = Harness(script: [first, second]);
      await h.service.connectToRide('r1', 'jwt');

      await first.serverClose(kArsbCloseUnauthorized);
      await h.settle();

      expect(h.refreshCalls, 1);
      expect(h.connector.attempts, 2);
      expect(h.connector.uris.last.queryParameters['ride_id'], 'r1');
      expect(h.connector.headers.last['Authorization'], 'Bearer tok-refreshed-1');
      expect(h.state, ArsbWsState.connected);
      await h.dispose();
    });

    test('a second 4001 refreshes no more: slow retries instead of a refresh loop', () async {
      final first = FakeArsbSocket();
      final second = FakeArsbSocket();
      final h = Harness(script: [first, second, FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');

      await first.serverClose(kArsbCloseUnauthorized);
      await h.settle();
      await second.serverClose(kArsbCloseUnauthorized);
      await h.settle();

      expect(h.refreshCalls, 1);
      expect(h.connector.attempts, 2);
      expect(h.state, ArsbWsState.rejected);
      expect(h.timers.active.single.delay, h.service.slowRetry);
      await h.dispose();
    });

    test('a failed refresh still leads to slow retries, not the end', () async {
      final socket = FakeArsbSocket();
      final h = Harness(script: [socket, FakeArsbSocket()], refreshResult: false);
      await h.service.connectToRide('r1', 'jwt');
      await socket.serverClose(kArsbCloseUnauthorized);
      await h.settle();
      expect(h.refreshCalls, 1);
      expect(h.state, ArsbWsState.rejected);
      expect(h.timers.active.single.delay, h.service.slowRetry);
      await h.fireRetry();
      expect(h.state, ArsbWsState.connected);
      await h.dispose();
    });

    test('HTTP 404 (service not deployed) is retried slowly, harmlessly', () async {
      final h = Harness(script: [const ArsbConnectRejected(404), const ArsbConnectRejected(404), FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      expect(h.state, ArsbWsState.rejected);
      expect(h.refreshCalls, 0, reason: '404 is not an auth problem');
      expect(h.timers.active.single.delay, h.service.slowRetry);
      await h.fireRetry();
      expect(h.state, ArsbWsState.rejected);
      await h.fireRetry();
      expect(h.state, ArsbWsState.connected);
      await h.dispose();
    });

    test('HTTP 401 refreshes once then retries; a second 401 goes slow', () async {
      final h = Harness(script: [
        const ArsbConnectRejected(401),
        const ArsbConnectRejected(401),
        FakeArsbSocket(),
      ]);
      await h.service.connectToRide('r1', 'jwt');
      expect(h.refreshCalls, 1);
      expect(h.connector.attempts, 2);
      expect(h.state, ArsbWsState.rejected);
      expect(h.timers.active.single.delay, h.service.slowRetry);
      await h.dispose();
    });

    test('an explicit connectToRide (the next ride status change) retries a refused ride at once', () async {
      final h = Harness(script: [
        const ArsbConnectRejected(403),
        const ArsbConnectRejected(403),
        FakeArsbSocket(),
      ]);
      await h.service.connectToRide('r1', 'jwt');
      expect(h.state, ArsbWsState.rejected);
      final slow = h.timers.active.single;

      await h.service.connectToRide('r1', 'jwt'); // e.g. the ride just started
      expect(h.state, ArsbWsState.connected);
      expect(slow.cancelled, isTrue, reason: 'the pending slow retry is replaced');
      await h.dispose();
    });

    test('resuming the app retries a refused ride at once', () async {
      final h = Harness(script: [
        const ArsbConnectRejected(403),
        const ArsbConnectRejected(403),
        FakeArsbSocket(),
      ]);
      await h.service.connectToRide('r1', 'jwt');
      expect(h.state, ArsbWsState.rejected);

      h.service.onAppResumed();
      await h.settle();

      expect(h.state, ArsbWsState.connected);
      await h.dispose();
    });

    test('the end of the ride stops the slow retries', () async {
      final h = Harness(script: [const ArsbConnectRejected(403), const ArsbConnectRejected(403), FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      final slow = h.timers.active.single;

      await h.service.disconnect();

      expect(slow.cancelled, isTrue);
      expect(h.timers.active, isEmpty);
      // Even if the platform fires the stale callback:
      slow.cancelled = false;
      slow.fire();
      await h.settle();
      expect(h.connector.attempts, 2);
      await h.dispose();
    });

    test('withdrawing consent stops the slow retries', () async {
      final h = Harness(script: [const ArsbConnectRejected(403), const ArsbConnectRejected(403), FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      final slow = h.timers.active.single;

      h.consentChanges.add(false);
      await h.settle();

      expect(slow.cancelled, isTrue);
      expect(h.state, ArsbWsState.awaitingConsent);
      expect(h.connector.attempts, 2);
      await h.dispose();
    });

    test('a ride that is switched stops the old ride\'s slow retry', () async {
      final h = Harness(script: [
        const ArsbConnectRejected(403),
        const ArsbConnectRejected(403),
        FakeArsbSocket(),
      ]);
      await h.service.connectToRide('r1', 'jwt');
      final slow = h.timers.active.single;
      await h.service.connectToRide('r2', 'jwt');
      expect(slow.cancelled, isTrue);
      expect(h.connector.uris.last.queryParameters['ride_id'], 'r2');
      await h.dispose();
    });
  });

  group('session freshness', () {
    test('an expired token is refreshed before connecting', () async {
      final h = Harness(script: [FakeArsbSocket()]);
      h.currentToken = jwtWithExp(h.clock.now.subtract(const Duration(minutes: 5)));
      await h.service.connectToRide('r1', 'jwt');
      expect(h.refreshCalls, 1);
      expect(h.connector.headers.single['Authorization'], 'Bearer tok-refreshed-1');
      await h.dispose();
    });

    test('a token about to expire is refreshed too', () async {
      final h = Harness(script: [FakeArsbSocket()]);
      h.currentToken = jwtWithExp(h.clock.now.add(const Duration(seconds: 20)));
      await h.service.connectToRide('r1', 'jwt');
      expect(h.refreshCalls, 1);
      await h.dispose();
    });

    test('a valid token is used as-is', () async {
      final h = Harness(script: [FakeArsbSocket()]);
      final good = jwtWithExp(h.clock.now.add(const Duration(hours: 1)));
      h.currentToken = good;
      await h.service.connectToRide('r1', 'jwt');
      expect(h.refreshCalls, 0);
      expect(h.connector.headers.single['Authorization'], 'Bearer $good');
      await h.dispose();
    });

    test('a token that is not a JWT is used as-is', () async {
      final h = Harness(script: [FakeArsbSocket()], token: 'opaque');
      await h.service.connectToRide('r1', 'jwt');
      expect(h.refreshCalls, 0);
      await h.dispose();
    });

    test('a reconnect uses the freshest token, not the one from accept time', () async {
      final first = FakeArsbSocket();
      final h = Harness(script: [first, FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      h.currentToken = 'rotated-token';
      await first.serverClose();
      await h.settle();
      await h.fireRetry();
      expect(h.connector.headers.last['Authorization'], 'Bearer rotated-token');
      await h.dispose();
    });
  });

  group('consent gating (PIPEDA)', () {
    test('with no consent the socket is never opened', () async {
      final h = Harness(consent: false, script: [FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      expect(h.connector.attempts, 0);
      expect(h.state, ArsbWsState.awaitingConsent);
      expect(h.service.activeRideId.value, 'r1');
      expect(h.consentChecks, 1);
      await h.dispose();
    });

    test('an unreadable consent answer counts as no', () async {
      final h = Harness(script: [FakeArsbSocket()]);
      h.consentThrows = true;
      await h.service.connectToRide('r1', 'jwt');
      expect(h.connector.attempts, 0);
      expect(h.state, ArsbWsState.awaitingConsent);
      await h.dispose();
    });

    test('opting in mid-ride opens the socket', () async {
      final h = Harness(consent: false, script: [FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      expect(h.connector.attempts, 0);

      h.consentChanges.add(true);
      await h.settle();

      expect(h.connector.attempts, 1);
      expect(h.state, ArsbWsState.connected);
      await h.dispose();
    });

    test('opting out closes the socket at once and stops retries', () async {
      final socket = FakeArsbSocket();
      final h = Harness(script: [socket, FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      expect(h.state, ArsbWsState.connected);

      h.consentChanges.add(false);
      await h.settle();

      expect(socket.closed, isTrue);
      expect(h.state, ArsbWsState.awaitingConsent);
      expect(h.service.isConnected, isFalse);
      expect(h.timers.active, isEmpty);
      expect(h.connector.attempts, 1);
      await h.dispose();
    });

    test('opting out while a retry is pending cancels it', () async {
      final h = Harness(script: [const SocketFailure(), FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      final retry = h.timers.active.single;

      h.consentChanges.add(false);
      await h.settle();

      expect(retry.cancelled, isTrue);
      expect(h.connector.attempts, 1);
      expect(h.state, ArsbWsState.awaitingConsent);
      await h.dispose();
    });

    test('opting out while connecting closes the socket as soon as it appears', () async {
      final socket = FakeArsbSocket();
      final gate = Completer<void>();
      final h = Harness(script: [socket]);
      h.connector.gate = gate;
      final pending = h.service.connectToRide('r1', 'jwt');
      await h.settle();

      h.consentChanges.add(false);
      await h.settle();
      gate.complete();
      await pending;
      await h.settle();

      expect(socket.closed, isTrue);
      expect(h.service.isConnected, isFalse);
      expect(h.state, ArsbWsState.awaitingConsent);
      await h.dispose();
    });

    test('opting back in after opting out reconnects', () async {
      final h = Harness(script: [FakeArsbSocket(), FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      h.consentChanges.add(false);
      await h.settle();
      h.consentChanges.add(true);
      await h.settle();
      expect(h.connector.attempts, 2);
      expect(h.state, ArsbWsState.connected);
      await h.dispose();
    });

    test('a consent change with no ride in progress does nothing', () async {
      final h = Harness(script: [FakeArsbSocket()]);
      h.consentChanges.add(true);
      h.consentChanges.add(false);
      await h.settle();
      expect(h.connector.attempts, 0);
      expect(h.state, ArsbWsState.idle);
      await h.dispose();
    });

    test('an explicit connect re-asks about consent', () async {
      final h = Harness(consent: false, script: [FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      expect(h.state, ArsbWsState.awaitingConsent);

      h.consent = true; // granted elsewhere; the change event was missed
      await h.service.connectToRide('r1', 'jwt');
      expect(h.state, ArsbWsState.connected);
      expect(h.consentChecks, 2);
      await h.dispose();
    });

    test('consent is never sent audio before it is given: sendAudio refuses', () async {
      final h = Harness(consent: false, script: [FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      expect(h.service.sendAudio(Uint8List.fromList([1, 2, 3])), isFalse);
      await h.dispose();
    });
  });

  group('resuming the app mid-ride', () {
    test('reconnects immediately instead of waiting out the backoff', () async {
      final first = FakeArsbSocket();
      final h = Harness(script: [first, const SocketFailure(), FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      await first.serverClose();
      await h.settle();
      await h.fireRetry(); // fails -> backoff grows to 2 s
      expect(h.state, ArsbWsState.retrying);
      final pending = h.timers.active.single;
      expect(pending.delay, const Duration(seconds: 2));

      h.service.onAppResumed();
      await h.settle();

      expect(pending.cancelled, isTrue);
      expect(h.state, ArsbWsState.connected);
      expect(h.connector.attempts, 3);
      await h.dispose();
    });

    test('resume resets the ladder', () async {
      final first = FakeArsbSocket();
      final h = Harness(script: [
        first,
        const SocketFailure(),
        const SocketFailure(),
        const SocketFailure(),
      ]);
      await h.service.connectToRide('r1', 'jwt');
      await first.serverClose();
      await h.settle();
      await h.fireRetry();
      await h.fireRetry();
      expect(h.timers.active.single.delay, const Duration(seconds: 4));

      h.service.onAppResumed();
      await h.settle();
      // Failed again right after the resume: back to 1 s, not 8 s.
      expect(h.timers.active.single.delay, const Duration(seconds: 1));
      await h.dispose();
    });

    test('is a no-op while connected', () async {
      final h = Harness(script: [FakeArsbSocket(), FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      h.service.onAppResumed();
      await h.settle();
      expect(h.connector.attempts, 1);
      await h.dispose();
    });

    test('a socket that reports itself closed is replaced at once, with no backoff', () async {
      final dead = FakeArsbSocket();
      final fresh = FakeArsbSocket();
      final h = Harness(script: [dead, fresh]);
      await h.service.connectToRide('r1', 'jwt');

      dead.open = false; // killed in the background; nothing has noticed yet
      h.service.onAppResumed();
      await h.settle();

      expect(h.connector.attempts, 2);
      expect(h.state, ArsbWsState.connected);
      expect(dead.closed, isTrue);
      expect(h.timers.active.where((t) => t.delay < const Duration(seconds: 15)), isEmpty,
          reason: 'no backoff timer: the old socket\'s close is not a "drop"');
      await h.dispose();
    });

    test('after a long stay in the background a healthy-looking socket is replaced (verify)', () async {
      final old = FakeArsbSocket();
      final fresh = FakeArsbSocket();
      final h = Harness(script: [old, fresh]);
      await h.service.connectToRide('r1', 'jwt');

      h.service.onAppResumed(verify: true);
      await h.settle();

      expect(old.closed, isTrue);
      expect(h.connector.attempts, 2);
      expect(h.state, ArsbWsState.connected);
      // The replaced socket's late close does not trigger a second reconnect.
      await h.settle();
      expect(h.connector.attempts, 2);
      // ...and traffic now flows on the new socket.
      expect(h.service.sendAudio(Uint8List.fromList([1, 2, 3])), isTrue);
      expect(fresh.sent, hasLength(1));
      expect(old.sent, isEmpty);
      await h.dispose();
    });

    test('a healthy socket with no verify is left alone', () async {
      final socket = FakeArsbSocket();
      final h = Harness(script: [socket, FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      h.service.onAppResumed();
      await h.settle();
      expect(h.connector.attempts, 1);
      expect(socket.closed, isFalse);
      await h.dispose();
    });

    test('is a no-op with no ride and with no consent', () async {
      final idle = Harness(script: [FakeArsbSocket()]);
      idle.service.onAppResumed();
      await idle.settle();
      expect(idle.connector.attempts, 0);
      await idle.dispose();

      final noConsent = Harness(consent: false, script: [FakeArsbSocket()]);
      await noConsent.service.connectToRide('r1', 'jwt');
      noConsent.service.onAppResumed();
      await noConsent.settle();
      expect(noConsent.connector.attempts, 0);
      await noConsent.dispose();
    });

    test('does not start a second attempt while one is in flight', () async {
      final gate = Completer<void>();
      final h = Harness(script: [FakeArsbSocket(), FakeArsbSocket()]);
      h.connector.gate = gate;
      final pending = h.service.connectToRide('r1', 'jwt');
      await h.settle();
      h.service.onAppResumed();
      await h.settle();
      expect(h.connector.attempts, 1);
      gate.complete();
      await pending;
      await h.dispose();
    });
  });

  group('messages', () {
    String frame(Map<String, dynamic> m) => jsonEncode(m);

    test('each type reaches its own stream', () async {
      final socket = FakeArsbSocket();
      final h = Harness(script: [socket]);
      final all = <ArsbMessage>[];
      final checkIns = <ArsbCheckInRequest>[];
      final nudges = <ArsbNudge>[];
      final coaching = <ArsbCoaching>[];
      final geofence = <ArsbGeofenceAlert>[];
      h.service.messages.listen(all.add);
      h.service.checkIns.listen(checkIns.add);
      h.service.nudges.listen(nudges.add);
      h.service.coaching.listen(coaching.add);
      h.service.geofenceAlerts.listen(geofence.add);
      await h.service.connectToRide('r1', 'jwt');

      socket.push(frame({
        'type': 'CHECK_IN_REQUEST',
        'ride_id': 'r1',
        'text': 'Say maple',
        'challenge_word': 'maple',
      }));
      socket.push(frame({'type': 'NUDGE', 'text': 'Okay?'}));
      socket.push(frame({'type': 'COACHING', 'text': 'Nice braking.'}));
      socket.push(frame({'type': 'GEOFENCE_ALERT', 'zone_name': 'School', 'restriction': 'school'}));
      await h.settle();

      expect(all, hasLength(4));
      expect(checkIns.single.challengeWord, 'maple');
      expect(nudges.single.text, 'Okay?');
      expect(coaching.single.text, 'Nice braking.');
      expect(geofence.single.zoneName, 'School');
      await h.dispose();
    });

    test('garbage and unknown frames are ignored and the socket stays up', () async {
      final socket = FakeArsbSocket();
      final h = Harness(script: [socket]);
      final all = <ArsbMessage>[];
      h.service.messages.listen(all.add);
      await h.service.connectToRide('r1', 'jwt');

      socket.push('not json');
      socket.push('[1,2]');
      socket.push(frame({'type': 'FUTURE_THING'}));
      socket.push(<int>[1, 2, 3]);
      socket.push(frame({'type': 'COACHING', 'text': 'Still works.'}));
      await h.settle();

      expect(all.single, isA<ArsbCoaching>());
      expect(h.state, ArsbWsState.connected);
      await h.dispose();
    });

    test('a check-in for a different ride is dropped', () async {
      final socket = FakeArsbSocket();
      final h = Harness(script: [socket]);
      final checkIns = <ArsbCheckInRequest>[];
      h.service.checkIns.listen(checkIns.add);
      await h.service.connectToRide('r2', 'jwt');

      socket.push(frame({'type': 'CHECK_IN_REQUEST', 'ride_id': 'r1', 'text': 'stale'}));
      socket.push(frame({'type': 'CHECK_IN_REQUEST', 'ride_id': 'r2', 'text': 'current'}));
      socket.push(frame({'type': 'CHECK_IN_REQUEST', 'text': 'unlabelled'}));
      await h.settle();

      expect(checkIns.map((c) => c.text), ['current', 'unlabelled']);
      await h.dispose();
    });
  });

  group('sendConfirm', () {
    test('sends exactly {"type":"CONFIRM"} on an open socket', () async {
      final socket = FakeArsbSocket();
      final h = Harness(script: [socket]);
      await h.service.connectToRide('r1', 'jwt');
      expect(h.service.sendConfirm(), isTrue);
      expect(socket.sent, ['{"type":"CONFIRM"}']);
      await h.dispose();
    });

    test('refuses when there is no verified open socket', () async {
      final idle = Harness();
      expect(idle.service.sendConfirm(), isFalse);
      await idle.dispose();

      final noConsent = Harness(consent: false, script: [FakeArsbSocket()]);
      await noConsent.service.connectToRide('r1', 'jwt');
      expect(noConsent.service.sendConfirm(), isFalse);
      await noConsent.dispose();

      final retrying = Harness(script: [const SocketFailure(), FakeArsbSocket()]);
      await retrying.service.connectToRide('r1', 'jwt');
      expect(retrying.service.sendConfirm(), isFalse);
      await retrying.dispose();
    });

    test('refuses after the socket closed, and when the socket cannot take it', () async {
      final socket = FakeArsbSocket();
      final h = Harness(script: [socket, FakeArsbSocket()]);
      await h.service.connectToRide('r1', 'jwt');
      socket.failSend = true;
      expect(h.service.sendConfirm(), isFalse);
      socket.failSend = false;
      await socket.serverClose(1006);
      await h.settle();
      expect(h.service.sendConfirm(), isFalse);
      expect(socket.sent, isEmpty);
      await h.dispose();
    });
  });

  group('sendAudio', () {
    test('sends the AUDIO frame the contract describes', () async {
      final socket = FakeArsbSocket();
      final h = Harness(script: [socket]);
      await h.service.connectToRide('r1', 'jwt');

      final wav = Uint8List.fromList(List<int>.generate(100, (i) => i));
      expect(h.service.sendAudio(wav), isTrue);

      final sent = jsonDecode(socket.sent.single) as Map<String, dynamic>;
      expect(sent['type'], 'AUDIO');
      expect(sent['mime'], 'audio/wav');
      expect(base64Decode(sent['audio_b64'] as String), wav);
      await h.dispose();
    });

    test('refuses when there is no open socket', () async {
      final h = Harness(script: [const SocketFailure(), FakeArsbSocket()]);
      expect(h.service.sendAudio(Uint8List.fromList([1])), isFalse);
      await h.service.connectToRide('r1', 'jwt'); // fails -> retrying
      expect(h.service.sendAudio(Uint8List.fromList([1])), isFalse);
      await h.dispose();
    });

    test('refuses empty audio', () async {
      final socket = FakeArsbSocket();
      final h = Harness(script: [socket]);
      await h.service.connectToRide('r1', 'jwt');
      expect(h.service.sendAudio(Uint8List(0)), isFalse);
      expect(socket.sent, isEmpty);
      await h.dispose();
    });

    test('reports a socket that could not take the frame', () async {
      final socket = FakeArsbSocket()..failSend = true;
      final h = Harness(script: [socket]);
      await h.service.connectToRide('r1', 'jwt');
      expect(h.service.sendAudio(Uint8List.fromList([1, 2, 3])), isFalse);
      await h.dispose();
    });
  });
}

/// A connection attempt that fails like a dropped network.
class SocketFailure implements Exception {
  const SocketFailure();
}
