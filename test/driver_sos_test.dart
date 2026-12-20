// The driver SOS flow (DESIGN.md §5) against a scripted server: the new
// POST /driver/sos, the legacy fallback on an older server, retries with
// backoff, the dial-after-alert rule, cancel vs the 409 window → I'm safe,
// the location loop and its stop, and restoring an open incident.

import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/driver_sos.dart';
import 'package:riden_driver_app/services/driver_sos.dart';
import 'package:riden_driver_app/services/driver_sos_api.dart';

import 'support/device_harness.dart';
import 'support/fake_timers.dart';

String _path(String url) => Uri.parse(url).path;

final sosPath = _path(ApiConstants.driverSosEndpoint);
final activePath = _path(ApiConstants.driverSosActiveEndpoint);
final legacyRidePath = _path(ApiConstants.driverRideSosEndpoint('ride-1'));
final legacyReportPath = _path(ApiConstants.sosReportEndpoint);
String locationPath(String id) => _path(ApiConstants.driverSosLocationEndpoint(id));
String cancelPath(String id) => _path(ApiConstants.driverSosCancelEndpoint(id));
String safePath(String id) => _path(ApiConstants.driverSosSafeEndpoint(id));
String callPath(String id) => _path(ApiConstants.driverSosEmergencyCallEndpoint(id));

const fix = SosFix(
  latitude: 49.2827,
  longitude: -123.1207,
  accuracyM: 8,
  speedKmh: 36,
  heading: 90,
);

/// The new API's view of an open incident.
Map<String, dynamic> view(
  FakeClock clock, {
  String id = 'inc-1',
  String status = 'open',
  bool acknowledged = false,
  bool canCancel = true,
  int interval = 5,
}) =>
    {
      'id': id,
      'ride_id': 'ride-1',
      'status': status,
      'acknowledged': acknowledged,
      'assigned': false,
      'can_cancel': canCancel,
      'cancel_until': clock.now.add(const Duration(seconds: 60)).toIso8601String(),
      'location_interval_s': interval,
      'message': "Riden safety team alerted. Stay where it's safe.",
    };

Map<String, dynamic> created(FakeClock clock) => {
      'success': true,
      'incident_id': 'inc-1',
      'id': 'inc-1',
      'status': 'open',
      'deduplicated': false,
      'incident': view(clock),
      'cancel_window_s': 60,
    };

/// Answers by "METHOD /path"; a list is consumed one response per call (the
/// last one repeats).
class Script {
  final Map<String, List<http.Response Function()>> _routes = {};

  void on(String line, List<http.Response Function()> answers) => _routes[line] = answers;

  http.Response call(http.Request r) {
    final key = '${r.method} ${r.url.path}';
    final answers = _routes[key];
    if (answers == null || answers.isEmpty) return json({'detail': 'Not Found'}, 404);
    return answers.length == 1 ? answers.single() : answers.removeAt(0)();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Wire wire;
  late Script server;
  late FakeClock clock;
  late FakeTimers timers;
  late List<String> dialed;
  String? rideId;
  SosFix? position;

  DriverSos make() => DriverSos(
        api: DriverSosApi(
          post: (url, {body, timeout = DriverSosApi.callTimeout}) =>
              http.post(url, body: body, headers: {'Content-Type': 'application/json'}),
          get: (url, {timeout = DriverSosApi.callTimeout}) => http.get(url),
        ),
        timers: timers.create,
        clock: clock.call,
        locate: ({required bool fresh}) async => position,
        emergencyNumber: () async => '911',
        dialer: (n) async {
          dialed.add(n);
          return true;
        },
        currentRideId: () => rideId,
        signedIn: () => true,
        observeLifecycle: false,
      );

  setUp(() {
    wire = Wire();
    server = Script();
    clock = FakeClock(DateTime.utc(2026, 10, 9, 18));
    timers = FakeTimers(clock: clock);
    dialed = [];
    rideId = 'ride-1';
    position = fix;
  });

  Future<void> settle() => pumpEventQueue(times: 30);

  /// Runs out the 3 s countdown.
  Future<void> countdown() async {
    for (var i = 0; i < DriverSos.countdownSeconds; i++) {
      expect(timers.fireDelay(const Duration(seconds: 1)), isTrue);
    }
    await settle();
  }

  Future<void> run(Future<void> Function() body) => withServer(wire, server.call, body);

  group('sending', () {
    test('new endpoint: awaited POST /driver/sos with the fix, ride and source, '
        'then the dialer, then the 911 log', () async {
      server.on('POST $sosPath', [() => json(created(clock), 201)]);
      server.on('POST ${callPath('inc-1')}', [() => json({'ok': true})]);
      final sos = make();
      await run(() async {
        sos.begin(source: SosSource.appButton);
        expect(sos.phase, SosPhase.countdown);
        expect(sos.call911, isTrue, reason: '"Alert Riden + call 911" is the default');
        expect(wire.requests, isEmpty, reason: 'nothing is sent during the countdown');
        await countdown();
      });

      expect(sos.phase, SosPhase.alerted);
      expect(sos.statusLine, 'Riden safety team alerted');
      final sent = wire.bodyOf(wire.to('POST $sosPath').single);
      expect(sent['ride_id'], 'ride-1');
      expect(sent['source'], 'app_button');
      expect(sent['latitude'], fix.latitude);
      expect(sent['longitude'], fix.longitude);
      expect(sent['accuracy_m'], 8);
      expect(sent['speed_kmh'], 36);
      expect(sent['heading'], 90);
      expect(dialed, ['911']);
      // Riden first: the alert went out before the 911 log.
      final order = wire.requests.map((r) => r.url.path).toList();
      expect(order.indexOf(sosPath), lessThan(order.indexOf(callPath('inc-1'))));
      expect(wire.bodyOf(wire.to('POST ${callPath('inc-1')}').single)['number'], '911');
      expect(sos.canCancel(clock.now), isTrue);
      expect(sos.cancelSecondsLeft(clock.now), 60);
    });

    test('silent alert: nothing is dialled and no call is logged', () async {
      server.on('POST $sosPath', [() => json(created(clock), 201)]);
      final sos = make();
      await run(() async {
        sos.begin(source: SosSource.appButton);
        sos.chooseCall911(false);
        await countdown();
        // The 4 s dial cap was never armed.
        expect(timers.fireDelay(DriverSos.dialCap), isFalse);
      });
      expect(sos.phase, SosPhase.alerted);
      expect(dialed, isEmpty);
      expect(wire.to('POST ${callPath('inc-1')}'), isEmpty);
    });

    test('an open offer is not "on a ride": no ride_id', () async {
      rideId = null;
      server.on('POST $sosPath', [() => json(created(clock), 201)]);
      final sos = make();
      await run(() async {
        sos.begin(source: SosSource.appSupport);
        await countdown();
      });
      final sent = wire.bodyOf(wire.to('POST $sosPath').single);
      expect(sent.containsKey('ride_id'), isFalse);
      expect(sent['source'], 'app_support');
    });

    test('Cancel on the countdown sends nothing', () async {
      final sos = make();
      await run(() async {
        sos.begin(source: SosSource.appButton);
        timers.fireDelay(const Duration(seconds: 1));
        sos.cancelCountdown();
        while (timers.fireFirst()) {}
        await settle();
      });
      expect(sos.phase, SosPhase.idle);
      expect(wire.requests, isEmpty);
      expect(dialed, isEmpty);
    });
  });

  group('older server', () {
    test('404 Not Found on POST /driver/sos falls back to the ride route, '
        'with the reduced screen', () async {
      server.on('POST $legacyRidePath', [() => json({'success': true, 'incident_id': 'old-1'})]);
      final sos = make();
      await run(() async {
        sos.begin(source: SosSource.appButton);
        await countdown();
      });
      expect(wire.to('POST $sosPath'), hasLength(1));
      expect(wire.bodyOf(wire.to('POST $legacyRidePath').single)['reason'], 'Emergency button');
      expect(sos.phase, SosPhase.legacyAlerted);
      expect(sos.isLegacy, isTrue);
      expect(sos.canCancel(), isFalse);
      expect(sos.following, isFalse, reason: 'no location loop or poll on a legacy server');
      expect(dialed, ['911'], reason: 'the call still follows the alert');
      expect(wire.requests.where((r) => r.url.path.contains('emergency-call')), isEmpty);
    });

    test('405 with no ride goes to POST /sos/report', () async {
      rideId = null;
      server.on('POST $sosPath', [() => json({'detail': 'Method Not Allowed'}, 405)]);
      server.on('POST $legacyReportPath', [() => json({'success': true})]);
      final sos = make();
      await run(() async {
        sos.begin(source: SosSource.appButton);
        await countdown();
      });
      expect(wire.to('POST $legacyReportPath'), hasLength(1));
      expect(sos.phase, SosPhase.legacyAlerted);
    });

    test('a 404 about the ride (not the route) is resent without the ride', () async {
      server.on('POST $sosPath', [
        () => json({'detail': 'Ride not found'}, 404),
        () => json(created(clock), 201),
      ]);
      final sos = make();
      await run(() async {
        sos.begin(source: SosSource.appButton);
        sos.chooseCall911(false);
        await countdown();
      });
      final sent = wire.to('POST $sosPath');
      expect(sent, hasLength(2));
      expect(wire.bodyOf(sent.first)['ride_id'], 'ride-1');
      expect(wire.bodyOf(sent.last).containsKey('ride_id'), isFalse);
      expect(sos.phase, SosPhase.alerted);
    });

    test('restore on an older server: GET /driver/sos/active 404 → nothing', () async {
      final sos = make();
      late bool restored;
      await run(() async => restored = await sos.restore());
      expect(restored, isFalse);
      expect(sos.phase, SosPhase.idle);
    });
  });

  group('retry', () {
    test('backs off 1 s, 3 s, 5 s, then every 10 s; the dialer opens at the '
        '4 s cap and the call is logged once Riden has the alert', () async {
      var fails = 5;
      server.on('POST $sosPath', [
        () => fails-- > 0 ? json({'detail': 'busy'}, 503) : json(created(clock), 201),
      ]);
      server.on('POST ${callPath('inc-1')}', [() => json({'ok': true})]);
      final sos = make();
      await run(() async {
        sos.begin(source: SosSource.appButton);
        await countdown();
        expect(sos.phase, SosPhase.retrying);
        expect(sos.statusLine, 'Not sent — retrying');

        expect(timers.fireDelay(const Duration(seconds: 1)), isTrue);
        await settle();
        expect(timers.fireDelay(const Duration(seconds: 3)), isTrue);
        await settle();
        // Riden still has nothing at 4 s: the call is not held back longer.
        expect(dialed, isEmpty);
        expect(timers.fireDelay(DriverSos.dialCap), isTrue);
        await settle();
        expect(dialed, ['911']);
        expect(wire.to('POST ${callPath('inc-1')}'), isEmpty,
            reason: 'no incident yet to log the call against');

        expect(timers.fireDelay(const Duration(seconds: 5)), isTrue);
        await settle();
        expect(timers.fireDelay(const Duration(seconds: 10)), isTrue);
        await settle();
        expect(sos.phase, SosPhase.retrying);
        expect(timers.fireDelay(const Duration(seconds: 10)), isTrue);
        await settle();
      });
      expect(wire.to('POST $sosPath'), hasLength(6));
      expect(sos.phase, SosPhase.alerted);
      expect(sos.attempts, 6);
      expect(dialed, ['911'], reason: 'dialled once');
      expect(wire.to('POST ${callPath('inc-1')}'), hasLength(1),
          reason: 'the early call is logged as soon as the incident exists');
    });

    test('stopping while it retries sends no more attempts', () async {
      server.on('POST $sosPath', [() => json({'detail': 'busy'}, 500)]);
      final sos = make();
      await run(() async {
        sos.begin(source: SosSource.appButton);
        sos.chooseCall911(false);
        await countdown();
        await sos.cancelAlert();
        while (timers.fireFirst()) {}
        await settle();
      });
      expect(sos.phase, SosPhase.idle);
      expect(wire.to('POST $sosPath'), hasLength(1));
    });

    test('the emergency-call log is retried once', () async {
      server.on('POST $sosPath', [() => json(created(clock), 201)]);
      server.on('POST ${callPath('inc-1')}', [() => json({}, 500), () => json({'ok': true})]);
      final sos = make();
      await run(() async {
        sos.begin(source: SosSource.appButton);
        await countdown();
        expect(timers.fireDelay(const Duration(seconds: 2)), isTrue);
        await settle();
      });
      expect(wire.to('POST ${callPath('inc-1')}'), hasLength(2));
    });
  });

  group('cancel and I\'m safe', () {
    Future<DriverSos> alerted() async {
      server.on('POST $sosPath', [() => json(created(clock), 201)]);
      final sos = make();
      sos.begin(source: SosSource.appButton);
      sos.chooseCall911(false);
      await countdown();
      expect(sos.phase, SosPhase.alerted);
      return sos;
    }

    test('inside the window: resolved as a false alarm, then dismissed', () async {
      server.on('POST ${cancelPath('inc-1')}',
          [() => json({'status': 'resolved', 'cancelled': true})]);
      late DriverSos sos;
      await run(() async {
        sos = await alerted();
        await sos.cancelAlert();
        expect(sos.phase, SosPhase.closed);
        expect(sos.statusLine, 'Alert cancelled');
        expect(sos.following, isFalse, reason: 'location and poll stop');
        expect(timers.fireDelay(DriverSos.closeAfter), isTrue);
      });
      expect(sos.phase, SosPhase.idle);
    });

    test('409 SOS_CANCEL_WINDOW_PASSED switches to "I\'m safe"', () async {
      server.on('POST ${cancelPath('inc-1')}', [
        () => json({
              'detail': {'code': 'SOS_CANCEL_WINDOW_PASSED', 'message': 'Too late to cancel'}
            }, 409)
      ]);
      server.on('POST ${safePath('inc-1')}', [
        () => json({
              ...view(clock, canCancel: false),
              'reporter_marked_safe_at': clock.now.toIso8601String(),
            })
      ]);
      late DriverSos sos;
      await run(() async {
        sos = await alerted();
        await sos.cancelAlert();
        expect(sos.phase, SosPhase.alerted, reason: 'still open for the safety team');
        expect(sos.canCancel(clock.now), isFalse);
        await sos.markSafe();
      });
      expect(wire.to('POST ${safePath('inc-1')}'), hasLength(1));
      expect(sos.safeSent, isTrue);
      expect(sos.notice, DriverSos.safeCopy);
      expect(sos.phase, SosPhase.alerted, reason: 'only a dispatcher closes it now');
    });

    test('the cancel countdown ends by itself after the window', () async {
      late DriverSos sos;
      await run(() async => sos = await alerted());
      expect(sos.canCancel(clock.now.add(const Duration(seconds: 59))), isTrue);
      expect(sos.canCancel(clock.now.add(const Duration(seconds: 61))), isFalse);
    });

    test('a phone clock behind the server never shows more than the window', () async {
      server.on('POST $sosPath', [
        () => json({
              ...created(clock),
              'incident': {
                ...view(clock),
                'cancel_until': clock.now.add(const Duration(minutes: 10)).toIso8601String(),
              },
            }, 201)
      ]);
      final sos = make();
      await run(() async {
        sos.begin(source: SosSource.appButton);
        sos.chooseCall911(false);
        await countdown();
      });
      expect(sos.cancelSecondsLeft(clock.now), DriverSos.defaultCancelWindowS);
    });
  });

  group('following the incident', () {
    test('location every location_interval_s; the answer updates the status; '
        'stops in the background and on sign-out', () async {
      server.on('POST $sosPath', [() => json(created(clock), 201)]);
      server.on('POST ${locationPath('inc-1')}', [
        () => json({'accepted': true, 'status': 'open', 'acknowledged': false, 'assigned': false}),
        () => json({'accepted': true, 'status': 'acknowledged', 'acknowledged': true, 'assigned': true}),
      ]);
      final sos = make();
      await run(() async {
        sos.begin(source: SosSource.appButton);
        sos.chooseCall911(false);
        await countdown();
        expect(sos.following, isTrue);

        expect(timers.fireDelay(const Duration(seconds: 5)), isTrue);
        await settle();
        expect(wire.to('POST ${locationPath('inc-1')}'), hasLength(1));
        final body = wire.bodyOf(wire.to('POST ${locationPath('inc-1')}').single);
        expect(body['latitude'], fix.latitude);
        expect(body['accuracy_m'], 8);
        expect(sos.phase, SosPhase.alerted);

        expect(timers.fireDelay(const Duration(seconds: 5)), isTrue);
        await settle();
        expect(sos.phase, SosPhase.acknowledged);
        expect(sos.statusLine, 'A Riden safety agent is on it');
        expect(timers.active.where((t) => t.delay == const Duration(seconds: 5)), hasLength(1),
            reason: 'one location timer, rescheduled after each post');

        // Background: location and the poll stop (foreground only).
        sos.didChangeAppLifecycleState(AppLifecycleState.paused);
        expect(sos.following, isFalse);
        expect(timers.active.where((t) => t.delay == const Duration(seconds: 5)), isEmpty);

        // Back in front: an immediate fix and the poll again.
        sos.didChangeAppLifecycleState(AppLifecycleState.resumed);
        expect(sos.following, isTrue);

        // Sign-out: everything stops, the screen goes.
        sos.endSession();
      });
      expect(sos.phase, SosPhase.idle);
      expect(sos.following, isFalse);
      expect(timers.active, isEmpty);
    });

    test('409 on a location post (resolved) closes the screen', () async {
      server.on('POST $sosPath', [() => json(created(clock), 201)]);
      server.on('POST ${locationPath('inc-1')}',
          [() => json({'detail': 'resolved'}, 409)]);
      server.on('GET $activePath', [() => json({'incident': null})]);
      final sos = make();
      await run(() async {
        sos.begin(source: SosSource.appButton);
        sos.chooseCall911(false);
        await countdown();
        timers.fireDelay(const Duration(seconds: 5));
        await settle();
      });
      expect(sos.phase, SosPhase.closed);
      expect(sos.statusLine, 'Closed by Riden safety team');
    });

    test('restore: GET /driver/sos/active puts an open incident back, polls '
        'every 15 s, and "Closed by Riden safety team" when it is resolved',
        () async {
      server.on('GET $activePath', [
        () => json({'incident': view(clock, acknowledged: true, canCancel: false)}),
        () => json({'incident': null}),
      ]);
      server.on('POST ${locationPath('inc-1')}',
          [() => json({'accepted': true, 'status': 'acknowledged', 'acknowledged': true})]);
      final sos = make();
      late bool restored;
      await run(() async {
        restored = await sos.restore();
        await settle();
        expect(sos.phase, SosPhase.acknowledged);
        expect(sos.canCancel(clock.now), isFalse);
        expect(dialed, isEmpty, reason: 'a restored SOS never dials by itself');
        // An immediate location post on restore.
        expect(timers.fireDelay(Duration.zero), isTrue);
        await settle();
        expect(wire.to('POST ${locationPath('inc-1')}'), hasLength(1));

        expect(timers.fireDelay(DriverSos.pollEvery), isTrue);
        await settle();
      });
      expect(restored, isTrue);
      expect(sos.phase, SosPhase.closed);
      expect(sos.statusLine, 'Closed by Riden safety team');
    });

    test('a follow-up push refreshes the open incident', () async {
      server.on('POST $sosPath', [() => json(created(clock), 201)]);
      server.on('GET $activePath', [() => json({'incident': view(clock, acknowledged: true)})]);
      final sos = make();
      late bool refreshed;
      await run(() async {
        sos.begin(source: SosSource.appButton);
        sos.chooseCall911(false);
        await countdown();
        refreshed = sos.onFollowup();
        await settle();
      });
      expect(refreshed, isTrue);
      expect(sos.phase, SosPhase.acknowledged);
    });
  });

  group('model', () {
    test('DriverSosView reads naive UTC timestamps as UTC', () {
      final v = DriverSosView.fromJson({
        'id': 'x',
        'cancel_until': '2026-10-09T18:01:00',
        'can_cancel': true,
      })!;
      expect(v.cancelUntil, DateTime.utc(2026, 10, 9, 18, 1));
      expect(v.locationIntervalS, 5);
    });

    test('the create response fills cancel_until from the top level', () {
      final v = DriverSosView.fromCreateResponse(jsonDecode(jsonEncode({
        'incident': {'id': 'x', 'status': 'open', 'can_cancel': true},
        'cancel_until': '2026-10-09T18:01:00Z',
      })))!;
      expect(v.cancelUntil, DateTime.utc(2026, 10, 9, 18, 1));
    });
  });
}
