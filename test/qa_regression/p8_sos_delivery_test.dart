// P8 QA regressions for the driver SOS flow (lib/services/driver_sos.dart).
// The three repros failed on c0e2f35 and pass with the fix.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/models/driver_sos.dart';
import 'package:riden_driver_app/services/driver_sos.dart';
import 'package:riden_driver_app/services/driver_sos_api.dart';

import '../support/fake_timers.dart';

Map<String, dynamic> _created(DateTime now, String id) => {
      'success': true,
      'incident_id': id,
      'id': id,
      'status': 'open',
      'deduplicated': false,
      'incident': {
        'id': id,
        'status': 'open',
        'acknowledged': false,
        'can_cancel': true,
        'cancel_until': now.add(const Duration(seconds: 60)).toIso8601String(),
        'location_interval_s': 5,
      },
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeClock clock;
  late FakeTimers timers;
  Future<void> settle() => pumpEventQueue(times: 30);

  setUp(() {
    clock = FakeClock(DateTime.utc(2026, 10, 9, 18));
    timers = FakeTimers(clock: clock);
  });

  DriverSos make(DriverSosApi api, SosLocate locate) => DriverSos(
        api: api,
        timers: timers.create,
        clock: clock.call,
        locate: locate,
        emergencyNumber: () async => '911',
        dialer: (_) async => true,
        currentRideId: () => null,
        signedIn: () => true,
        observeLifecycle: false,
      );

  Future<void> countdown() async {
    for (var i = 0; i < DriverSos.countdownSeconds; i++) {
      timers.fireDelay(const Duration(seconds: 1));
    }
    await settle();
  }

  test('P8-1: a GPS speed spike (>400 km/h, server 422) must not block the SOS forever',
      () async {
    final createBodies = <Map<String, dynamic>>[];
    final api = DriverSosApi(
      post: (url, {body, timeout = DriverSosApi.callTimeout}) async {
        if (url.path.endsWith('/driver/sos')) {
          final b = jsonDecode(body as String) as Map<String, dynamic>;
          createBodies.add(b);
          // DriverSOSPressRequest: speed_kmh Field(ge=0, le=400) -> FastAPI 422.
          if ((b['speed_kmh'] as num? ?? 0) > 400) {
            return http.Response(jsonEncode({'detail': [{'type': 'less_than_equal'}]}), 422);
          }
          return http.Response(jsonEncode(_created(clock.now, 'inc-1')), 201);
        }
        return http.Response('{}', 200);
      },
      // The incident stays open while the follow-up timers fire.
      get: (url, {timeout = DriverSosApi.callTimeout}) async =>
          http.Response(jsonEncode({'incident': _created(clock.now, 'inc-1')['incident']}), 200),
    );
    final sos = make(api, ({required bool fresh}) async => const SosFix(
        latitude: 49.28, longitude: -123.12, speedKmh: 450));
    sos.begin(source: SosSource.appButton, silent: true);
    await countdown();
    for (var i = 0; i < 8; i++) {
      timers.fireFirst();
      await settle();
    }
    // Expected: Riden has the alert (e.g. resent without the out-of-range field).
    expect(sos.phase, SosPhase.alerted,
        reason: 'after ${sos.attempts} attempts, bodies all had speed_kmh='
            '${createBodies.map((b) => b['speed_kmh']).toSet()}');
  });

  test('P8-2: a retry after a network outage must use a fresh fix, not the countdown one',
      () async {
    var calls = 0;
    final createLats = <double>[];
    final api = DriverSosApi(
      post: (url, {body, timeout = DriverSosApi.callTimeout}) async {
        if (url.path.endsWith('/driver/sos')) {
          createLats.add((jsonDecode(body as String)['latitude'] as num).toDouble());
          if (createLats.length < 4) throw Exception('offline');
          return http.Response(jsonEncode(_created(clock.now, 'inc-1')), 201);
        }
        return http.Response('{}', 200);
      },
      get: (url, {timeout = DriverSosApi.callTimeout}) async => http.Response('{"incident":null}', 200),
    );
    // The car is moving: each locate() returns a new position.
    final sos = make(api, ({required bool fresh}) async {
      calls++;
      return SosFix(latitude: 49.0 + calls / 100, longitude: -123.1);
    });
    sos.begin(source: SosSource.appButton, silent: true);
    await countdown();
    for (var i = 0; i < 3; i++) {
      timers.fireFirst(); // 1 s, 3 s, 5 s retry waits (~9 s later)
      await settle();
    }
    expect(sos.phase, SosPhase.alerted);
    expect(createLats.last, isNot(createLats.first),
        reason: 'delivered attempt resent the countdown-time fix: $createLats (locate calls=$calls)');
  });

  test('P8-3: stopping an in-flight SOS and pressing again must not cancel the new alert',
      () async {
    final pending = <Completer<http.Response>>[];
    final cancelled = <String>[];
    final api = DriverSosApi(
      post: (url, {body, timeout = DriverSosApi.callTimeout}) {
        if (url.path.endsWith('/driver/sos')) {
          final c = Completer<http.Response>();
          pending.add(c);
          return c.future;
        }
        if (url.path.endsWith('/cancel')) {
          cancelled.add(url.pathSegments[url.pathSegments.length - 2]);
        }
        return Future.value(http.Response('{}', 200));
      },
      get: (url, {timeout = DriverSosApi.callTimeout}) async => http.Response('{"incident":null}', 200),
    );
    final sos = make(api, ({required bool fresh}) async =>
        const SosFix(latitude: 49.28, longitude: -123.12));

    sos.begin(source: SosSource.appButton, silent: true);
    await countdown();
    expect(pending.length, 1); // press #1 in flight (slow network)
    await sos.cancelAlert(); // driver stops it...
    sos.begin(source: SosSource.appButton, silent: true); // ...then needs it for real
    await countdown();
    expect(pending.length, 2);
    // Server deduplicates both presses (DRIVER_SOS_DEDUPE_WINDOW_S=600) into inc-X.
    pending[1].complete(http.Response(jsonEncode(_created(clock.now, 'inc-X')), 200));
    await settle();
    expect(sos.phase, SosPhase.alerted);
    pending[0].complete(http.Response(jsonEncode(_created(clock.now, 'inc-X')), 201));
    await settle();
    expect(cancelled, isEmpty,
        reason: 'the live SOS incident ${sos.incident?.id} was withdrawn as a false alarm');
  });
}
