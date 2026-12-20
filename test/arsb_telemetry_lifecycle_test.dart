// ArsbTelemetryService start/stop lifecycle: one session at a time, no matter
// how many restore paths call start() (a cold start resumes a ride from two
// places at once), and nothing left running after stop().

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';

import 'support/arsb_fakes.dart';

void main() {
  late Rig rig;

  setUp(() {
    rig = Rig()..install();
  });

  tearDown(() async {
    await ArsbTelemetryService.I.stop();
    uninstallArsbSeams();
  });

  group('start', () {
    test('arms one timer, one GPS listener and one socket for the ride', () async {
      await ArsbTelemetryService.I.start('r1', 'd1');
      expect(ArsbTelemetryService.I.active, isTrue);
      expect(ArsbTelemetryService.I.debugRideId, 'r1');
      expect(rig.urls, [telemetryUrl(ApiConstants.arsbTelemetryWs, 'r1')]);
      expect(rig.openSockets, 1);
      expect(rig.liveTimers, 1);
      expect(rig.liveGpsListeners, 1);
    });

    test('calling it again once streaming changes nothing', () async {
      await ArsbTelemetryService.I.start('r1', 'd1');
      await ArsbTelemetryService.I.start('r1', 'd1');
      expect(rig.urls, hasLength(1));
      expect(rig.openSockets, 1);
      expect(rig.liveTimers, 1);
      expect(rig.liveGpsListeners, 1);
    });

    test('two restore paths starting the same ride at once still make one session', () async {
      // Cold start: checkMissedCancellation and fetchActiveBooking both resume
      // the ride, so start() is called twice before the first has connected.
      await Future.wait([
        ArsbTelemetryService.I.start('r1', 'd1'),
        ArsbTelemetryService.I.start('r1', 'd1'),
      ]);
      await rig.settle();
      expect(rig.urls, hasLength(1), reason: 'one connect attempt');
      expect(rig.openSockets, 1);
      expect(rig.liveTimers, 1, reason: 'a leaked second timer would double the 1 Hz frames');
      expect(rig.liveGpsListeners, 1);
    });

    test('a start during the reconnect backoff does not open another socket', () async {
      rig.failConnects = 1;
      await ArsbTelemetryService.I.start('r1', 'd1'); // refused; retry is scheduled
      await ArsbTelemetryService.I.start('r1', 'd1'); // another restore path
      expect(rig.urls, hasLength(1), reason: 'the retry timer owns reconnects');
      await rig.settle();
      expect(rig.urls, hasLength(2), reason: 'the scheduled retry connected');
      expect(rig.openSockets, 1);
      expect(rig.liveTimers, 1);
    });

    test('a different ride replaces the session completely', () async {
      await ArsbTelemetryService.I.start('r1', 'd1');
      await ArsbTelemetryService.I.start('r2', 'd1');
      await rig.settle();
      expect(ArsbTelemetryService.I.debugRideId, 'r2');
      expect(rig.sockets[0].closed, isTrue);
      expect(rig.timers[0].isActive, isFalse);
      expect(rig.gps[0].hasListener, isFalse);
      expect(rig.urls, hasLength(2));
      expect(rig.openSockets, 1);
      expect(rig.liveTimers, 1);
      expect(rig.liveGpsListeners, 1);
    });

    test('the old socket closing after a restart does not reconnect or unseat the new one', () async {
      await ArsbTelemetryService.I.start('r1', 'd1');
      await ArsbTelemetryService.I.start('r2', 'd1');
      // r1's socket reports done a moment after the swap.
      await rig.settle();
      expect(rig.urls, hasLength(2), reason: 'no stray reconnect for the replaced socket');
      expect(rig.openSockets, 1);

      // The new session is still the one that sends.
      rig.gps[1].add(pos());
      await pumpEventQueue();
      rig.timers[1].fire();
      expect(rig.sockets[1].sent, hasLength(1));
      expect(jsonDecode(rig.sockets[1].sent.single)['ride_id'], 'r2');
    });
  });

  group('frames', () {
    test('accel_g goes out once per GPS fix, not on every repeat of it', () async {
      await ArsbTelemetryService.I.start('r1', 'd1');
      rig.gps[0].add(pos(speed: 20));
      await pumpEventQueue();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      rig.gps[0].add(pos(speed: 5)); // a hard brake, seen once
      await pumpEventQueue();
      rig.timers[0].fire();
      rig.timers[0].fire(); // no new fix: the timer repeats the last position
      rig.timers[0].fire();
      final sent = rig.sockets[0].sent.map((s) => jsonDecode(s)['accel_g']).toList();
      expect(sent.first, isNotNull);
      expect(sent.skip(1), everyElement(isNull));
    });
  });

  group('reconnect backoff', () {
    test('doubles per failure, up to the cap', () {
      ArsbTelemetryService.reconnectDelay = const Duration(seconds: 5);
      addTearDown(() => ArsbTelemetryService.reconnectDelay = Duration.zero);
      expect([for (var i = 0; i < 6; i++) ArsbTelemetryService.backoff(i).inSeconds], [5, 10, 20, 40, 60, 60]);
      expect(ArsbTelemetryService.backoff(1000).inSeconds, 60);
    });
  });

  group('stop', () {
    test('releases the timer, the GPS stream and the socket', () async {
      await ArsbTelemetryService.I.start('r1', 'd1');
      await ArsbTelemetryService.I.stop();
      expect(ArsbTelemetryService.I.active, isFalse);
      expect(ArsbTelemetryService.I.debugRideId, isNull);
      expect(rig.liveTimers, 0);
      expect(rig.liveGpsListeners, 0);
      expect(rig.openSockets, 0);
    });

    test('takes effect immediately, before its Future completes', () async {
      // Logout does not wait for the socket close handshake.
      await ArsbTelemetryService.I.start('r1', 'd1');
      final pending = ArsbTelemetryService.I.stop();
      expect(ArsbTelemetryService.I.active, isFalse);
      expect(rig.liveTimers, 0);
      await pending;
    });

    test('is safe to call when nothing is running, and twice', () async {
      await ArsbTelemetryService.I.stop();
      await ArsbTelemetryService.I.start('r1', 'd1');
      await ArsbTelemetryService.I.stop();
      await ArsbTelemetryService.I.stop();
      expect(ArsbTelemetryService.I.active, isFalse);
    });

    test('while the socket is still connecting leaves nothing running once it connects', () async {
      rig.connectGate = Completer<void>();
      final starting = ArsbTelemetryService.I.start('r1', 'd1');
      await pumpEventQueue();
      expect(rig.urls, hasLength(1));

      await ArsbTelemetryService.I.stop(); // logout while the connect is in flight
      rig.connectGate!.complete();
      await starting;
      await rig.settle();

      expect(ArsbTelemetryService.I.active, isFalse);
      expect(rig.liveTimers, 0, reason: 'a timer armed after stop() would stream for a signed-out driver');
      expect(rig.liveGpsListeners, 0);
      expect(rig.openSockets, 0, reason: 'the late socket is closed, not kept');
      expect(rig.urls, hasLength(1), reason: 'and it does not reconnect');
    });

    test('a connect that fails after stop() does not schedule a reconnect', () async {
      rig.connectGate = Completer<void>();
      rig.failConnects = 1;
      final starting = ArsbTelemetryService.I.start('r1', 'd1');
      await pumpEventQueue();
      await ArsbTelemetryService.I.stop();
      rig.connectGate!.complete();
      await starting;
      await rig.settle();
      expect(rig.urls, hasLength(1));
      expect(ArsbTelemetryService.I.active, isFalse);
    });

    test('no frame is sent for the old ride, and none carries its last position into the next', () async {
      await ArsbTelemetryService.I.start('r1', 'd1');
      rig.gps[0].add(pos(speed: 20));
      await pumpEventQueue();
      rig.timers[0].fire();
      expect(rig.sockets[0].sent, hasLength(1));

      await ArsbTelemetryService.I.stop();
      rig.timers[0].fire(); // cancelled: a no-op
      expect(rig.sockets[0].sent, hasLength(1));

      await ArsbTelemetryService.I.start('r2', 'd1');
      rig.timers[1].fire(); // no fix yet for r2: nothing to send
      expect(rig.sockets[1].sent, isEmpty);
    });
  });
}
