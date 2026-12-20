// SEAM-01 / P4-05: a stale token is rejected either as an HTTP 403
// handshake failure (backend closes before accept) or as close 4401 after
// accept. Both refresh the token ONCE per auth episode and reconnect with
// 2/4/8… s backoff; the episode and the reconnect counter reset only on a
// real frame. 4403/4404 are terminal until a new login (token) or new ride.
// P4-06: no frame within two ping intervals closes the socket and reconnects.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';

import '../support/device_harness.dart';

class FakeSocket extends Stream<dynamic> implements WebSocket {
  final _in = StreamController<dynamic>();
  bool closed = false;
  int? _code;
  final sent = <dynamic>[];
  void frame(String f) => _in.add(f);
  void serverClose(int code) {
    _code = code;
    _in.close();
  }

  @override
  int? get closeCode => _code;
  @override
  StreamSubscription<dynamic> listen(void Function(dynamic)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      _in.stream.listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  void add(dynamic data) => sent.add(data);
  @override
  Future<dynamic> close([int? code, String? reason]) async => closed = true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Future<void> settle([int ms = 0]) async {
  if (ms > 0) await Future<void>.delayed(Duration(milliseconds: ms));
  await pumpEventQueue(times: 20);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  installFakeSecureStorage();
  Get.testMode = true;

  final origConnector = DriverSocketService.connector;
  final origRefresher = DriverSocketService.tokenRefresher;
  final origBackoff = DriverSocketService.authBackoffBase;
  final origPing = DriverSocketService.pingInterval;
  final svc = DriverSocketService.I;

  late AuthController auth;
  late int refreshes;
  late List<String> tokensUsed;

  setUp(() async {
    resetDeviceState();
    Get.reset();
    auth = Get.put(AuthController());
    await auth.ready;
    auth.userId.value = 'driver-1';
    auth.token.value = 'tok-0';
    refreshes = 0;
    tokensUsed = [];
    DriverSocketService.authBackoffBase = const Duration(milliseconds: 40);
    DriverSocketService.tokenRefresher = () async {
      refreshes++;
      auth.token.value = 'tok-$refreshes';
      return true;
    };
  });

  tearDown(() {
    svc.disconnect();
    DriverSocketService.connector = origConnector;
    DriverSocketService.tokenRefresher = origRefresher;
    DriverSocketService.authBackoffBase = origBackoff;
    DriverSocketService.pingInterval = origPing;
  });

  String tokenOf(String url) => Uri.parse(url).queryParameters['token'] ?? '';

  group('handshake rejection (backend closes before accept)', () {
    test('classification: 401/403/no-status non-upgrade are auth, 503 is not',
        () {
      bool auth(Object e) => DriverSocketService.isHandshakeAuthRejection(e);
      expect(auth(const WebSocketException('x was not upgraded to websocket', 403)), isTrue);
      expect(auth(const WebSocketException('x was not upgraded to websocket', 401)), isTrue);
      expect(auth(const WebSocketException('x was not upgraded to websocket')), isTrue);
      expect(auth(const WebSocketException('x was not upgraded to websocket', 503)), isFalse);
      expect(auth(const SocketException('offline')), isFalse);
    });

    test('a 403 handshake refreshes the token and reconnects with it', () async {
      final sockets = <FakeSocket>[];
      DriverSocketService.connector = (u, {Map<String, dynamic>? headers}) async {
        tokensUsed.add(tokenOf(u));
        if (tokenOf(u) == 'tok-0') {
          throw const WebSocketException('not upgraded to websocket', 403);
        }
        final s = FakeSocket()..frame('{"event":"pong"}');
        sockets.add(s);
        return s;
      };
      svc.ensureConnected();
      await settle(120);
      expect(refreshes, 1);
      expect(tokensUsed, ['tok-0', 'tok-1']);
      expect(svc.isConnected, isTrue);
    });

    test('repeated 403s refresh only once per episode and back off', () async {
      final at = <DateTime>[];
      DriverSocketService.connector = (u, {Map<String, dynamic>? headers}) async {
        at.add(DateTime.now());
        throw const WebSocketException('not upgraded to websocket', 403);
      };
      svc.ensureConnected();
      await settle(40 + 80 + 160 + 120); // 2 s / 4 s / 8 s, scaled
      expect(refreshes, 1, reason: 'one refresh per auth episode');
      expect(at.length, greaterThanOrEqualTo(3));
      final gap1 = at[1].difference(at[0]);
      final gap2 = at[2].difference(at[1]);
      expect(gap2 > gap1, isTrue, reason: 'backoff grows ($gap1 then $gap2)');
      expect(svc.isTerminallyBlocked, isFalse, reason: 'old backends: keep trying');
    });

    test('a 503 handshake is a plain failure: no token refresh', () async {
      DriverSocketService.connector = (u, {Map<String, dynamic>? headers}) async =>
          throw const WebSocketException('not upgraded to websocket', 503);
      svc.ensureConnected();
      await settle(100);
      expect(refreshes, 0);
    });
  });

  group('accept-then-close (new backend)', () {
    test('4401 after accept: one refresh per episode, reset by a real frame',
        () async {
      final sockets = <FakeSocket>[];
      DriverSocketService.connector = (u, {Map<String, dynamic>? headers}) async {
        tokensUsed.add(tokenOf(u));
        final s = FakeSocket();
        sockets.add(s);
        return s;
      };
      svc.ensureConnected();
      await settle();
      expect(svc.isConnected, isTrue, reason: 'connect "succeeds" first');

      sockets.last.serverClose(4401); // episode starts: refresh + 40 ms
      await settle(80);
      expect(refreshes, 1);
      expect(sockets, hasLength(2));
      expect(tokensUsed.last, 'tok-1');

      sockets.last.serverClose(4401); // same episode: back off, no refresh
      await settle(30);
      expect(sockets, hasLength(2), reason: '2nd delay is 80 ms, not 40');
      await settle(100);
      expect(refreshes, 1, reason: 'connect success did not reset the episode');
      expect(sockets, hasLength(3));

      sockets.last.frame('{"event":"pong"}'); // server really accepted us
      await settle();
      sockets.last.serverClose(4401); // a NEW episode may refresh again
      await settle(80);
      expect(refreshes, 2);
      expect(sockets, hasLength(4));
    });

    for (final code in [4403, 4404]) {
      test('$code is terminal until a new token or a new ride', () async {
        final sockets = <FakeSocket>[];
        DriverSocketService.connector = (u, {Map<String, dynamic>? headers}) async {
          final s = FakeSocket();
          sockets.add(s);
          return s;
        };
        svc.ensureConnected();
        await settle();
        sockets.last.serverClose(code);
        await settle(200);
        expect(sockets, hasLength(1), reason: 'no reconnect');
        expect(refreshes, 0);
        expect(svc.isTerminallyBlocked, isTrue);

        svc.ensureConnected(); // refreshProfile with the same token
        await settle();
        expect(sockets, hasLength(1));

        svc.clearTerminalBlock(); // a new ride
        await settle();
        expect(sockets, hasLength(2));

        sockets.last.serverClose(code);
        await settle();
        auth.token.value = 'new-login'; // a new login
        svc.ensureConnected();
        await settle();
        expect(sockets, hasLength(3));
      });
    }
  });

  group('liveness (P4-06)', () {
    test('no frame within two ping intervals: closed and reconnected',
        () async {
      DriverSocketService.pingInterval = const Duration(milliseconds: 50);
      final sockets = <FakeSocket>[];
      DriverSocketService.connector = (u, {Map<String, dynamic>? headers}) async {
        final s = FakeSocket();
        sockets.add(s);
        return s;
      };
      svc.ensureConnected();
      await settle();
      expect(svc.isConnected, isTrue);
      await settle(160); // > 2 × 50 ms with silence
      expect(sockets.first.closed, isTrue);
      expect(svc.isConnected, isFalse);
      expect(sockets.first.sent, isNotEmpty, reason: 'pings went out');
    });

    test('pongs keep the socket alive', () async {
      DriverSocketService.pingInterval = const Duration(milliseconds: 50);
      final sockets = <FakeSocket>[];
      DriverSocketService.connector = (u, {Map<String, dynamic>? headers}) async {
        final s = FakeSocket();
        sockets.add(s);
        return s;
      };
      svc.ensureConnected();
      await settle();
      for (var i = 0; i < 6; i++) {
        await settle(40);
        sockets.first.frame('{"event":"pong"}');
      }
      await settle();
      expect(sockets.first.closed, isFalse);
      expect(svc.isConnected, isTrue);
      expect(sockets, hasLength(1));
    });

    test('a late frame from a dropped socket routes nothing', () async {
      DriverSocketService.pingInterval = const Duration(milliseconds: 50);
      final sockets = <FakeSocket>[];
      DriverSocketService.connector = (u, {Map<String, dynamic>? headers}) async {
        final s = FakeSocket();
        sockets.add(s);
        return s;
      };
      svc.ensureConnected();
      await settle(160);
      expect(svc.isConnected, isFalse);
      sockets.first.frame('{"event":"pong"}'); // stale generation
      await settle(160);
      expect(svc.isConnected, isFalse);
    });
  });
}
