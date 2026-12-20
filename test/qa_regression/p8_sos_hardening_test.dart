// P8 follow-ups for the driver SOS and risk challenge (fix/qa-d6-sos):
//  * P8-1: out-of-range telemetry never reaches the server; a 422 is resent
//    with the position alone, then with no position (create and location).
//  * null location: no fix at all still sends the SOS (no position).
//  * P8-3: a stopped press whose answer arrives first is held, not cancelled,
//    while a newer SOS is sending.
//  * P8-5: an undelivered SOS is kept on disk and resumed on the next start.
//  * P8-4: 410 expired / locked / attempts_remaining from the server.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/map/map_types.dart' show LatLng;
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/risk_challenge_controller.dart';
import 'package:riden_driver_app/models/driver_sos.dart';
import 'package:riden_driver_app/services/driver_sos.dart';
import 'package:riden_driver_app/services/driver_sos_api.dart';
import 'package:riden_driver_app/services/driver_sos_pending.dart';
import 'package:riden_driver_app/services/risk_challenge_repository.dart';

import '../support/fake_periodic.dart';
import '../support/fake_timers.dart';

Map<String, dynamic> _incident(DateTime now, String id) => {
      'id': id,
      'status': 'open',
      'acknowledged': false,
      'can_cancel': true,
      'cancel_until': now.add(const Duration(seconds: 60)).toIso8601String(),
      'location_interval_s': 5,
    };

Map<String, dynamic> _created(DateTime now, String id) =>
    {'success': true, 'incident_id': id, 'incident': _incident(now, id)};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeClock clock;
  late FakeTimers timers;
  Future<void> settle() => pumpEventQueue(times: 30);

  setUp(() {
    clock = FakeClock(DateTime.utc(2026, 10, 9, 18));
    timers = FakeTimers(clock: clock);
  });

  DriverSos make(
    DriverSosApi api,
    SosLocate locate, {
    SosPendingStore? store,
    String? rideId,
    List<String>? dialed,
  }) =>
      DriverSos(
        api: api,
        timers: timers.create,
        clock: clock.call,
        locate: locate,
        emergencyNumber: () async => '911',
        dialer: (n) async {
          dialed?.add(n);
          return true;
        },
        currentRideId: () => rideId,
        signedIn: () => true,
        pendingStore: store ?? MemorySosPendingStore(),
        observeLifecycle: false,
      );

  Future<void> countdown() async {
    for (var i = 0; i < DriverSos.countdownSeconds; i++) {
      timers.fireDelay(const Duration(seconds: 1));
    }
    await settle();
  }

  group('P8-1 bounds', () {
    test('SosFix.toJson drops out-of-range telemetry and folds the heading', () {
      const glitch = SosFix(
          latitude: 49.28, longitude: -123.12, speedKmh: 450, accuracyM: 2e6, heading: 365);
      expect(glitch.toJson(), {'latitude': 49.28, 'longitude': -123.12, 'heading': 5.0});
      const ok = SosFix(
          latitude: 49.28, longitude: -123.12, speedKmh: 400, accuracyM: 12, heading: 90);
      expect(ok.toJson(), containsPair('speed_kmh', 400.0));
      expect(ok.toJson(minimal: true).keys, ['latitude', 'longitude']);
      const nan = SosFix(latitude: 49.28, longitude: -123.12, speedKmh: double.nan);
      expect(() => jsonEncode(nan.toJson()), returnsNormally);
      const badPosition = SosFix(latitude: 91, longitude: 0);
      expect(badPosition.toJson(), isEmpty);
    });

    test('a 422 on create is resent with the position alone, then with none', () async {
      final bodies = <Map<String, dynamic>>[];
      final api = DriverSosApi(
        post: (url, {body, timeout = DriverSosApi.callTimeout}) async {
          final b = jsonDecode(body as String) as Map<String, dynamic>;
          bodies.add(b);
          // A server stricter than the client: rejects any position at all.
          if (b.containsKey('latitude')) return http.Response('{"detail":[]}', 422);
          return http.Response(jsonEncode(_created(clock.now, 'inc-1')), 201);
        },
      );
      final r = await api.create(
          fix: const SosFix(latitude: 49.28, longitude: -123.12, accuracyM: 5),
          source: SosSource.appButton);
      expect(r.ok, isTrue);
      expect(bodies, hasLength(3));
      expect(bodies[0].containsKey('accuracy_m'), isTrue);
      expect(bodies[1].keys.toSet(), {'latitude', 'longitude', 'reason', 'source'});
      expect(bodies[2].containsKey('latitude'), isFalse);
    });

    test('a 422 on a location post is resent once with the position alone', () async {
      final bodies = <Map<String, dynamic>>[];
      final api = DriverSosApi(
        post: (url, {body, timeout = DriverSosApi.callTimeout}) async {
          final b = jsonDecode(body as String) as Map<String, dynamic>;
          bodies.add(b);
          if (b.containsKey('recorded_at')) return http.Response('{"detail":[]}', 422);
          return http.Response('{"accepted":true}', 200);
        },
      );
      final r = await api.location(
          'inc-1',
          SosFix(latitude: 49.28, longitude: -123.12, speedKmh: 999, at: clock.now));
      expect(r.ok, isTrue);
      expect(bodies.first.containsKey('speed_kmh'), isFalse);
      expect(bodies.last.keys.toSet(), {'latitude', 'longitude'});
      // No valid position: nothing is posted.
      bodies.clear();
      expect((await api.location('inc-1', const SosFix(latitude: 200, longitude: 0))).ok, isFalse);
      expect(bodies, isEmpty);
    });
  });

  group('no location', () {
    test('with no fix at all the SOS still goes out, with no position', () async {
      final bodies = <Map<String, dynamic>>[];
      final api = DriverSosApi(
        post: (url, {body, timeout = DriverSosApi.callTimeout}) async {
          bodies.add(jsonDecode(body as String) as Map<String, dynamic>);
          return http.Response(jsonEncode(_created(clock.now, 'inc-1')), 201);
        },
        get: (url, {timeout = DriverSosApi.callTimeout}) async =>
            http.Response(jsonEncode({'incident': _incident(clock.now, 'inc-1')}), 200),
      );
      final sos = make(api, ({required bool fresh}) async => null);
      sos.begin(source: SosSource.appButton, silent: true);
      await countdown();
      expect(sos.phase, SosPhase.alerted);
      expect(bodies.single.containsKey('latitude'), isFalse);
      expect(bodies.single.containsKey('longitude'), isFalse);
      // The location loop posts nothing without a fix.
      timers.fireDelay(const Duration(seconds: 5));
      await settle();
      expect(bodies, hasLength(1));
    });

    test('the last-resort map cache: null (no real fix yet) means no position', () {
      expect(DriverSos.fixFromCache(null), isNull);
      final f = DriverSos.fixFromCache(const LatLng(49.28, -123.12));
      expect(f?.latitude, 49.28);
    });

    test('a retry whose fresh fix fails uses the last fix it had', () async {
      final lats = <Object?>[];
      var n = 0;
      final api = DriverSosApi(
        post: (url, {body, timeout = DriverSosApi.callTimeout}) async {
          lats.add((jsonDecode(body as String) as Map)['latitude']);
          if (lats.length < 2) throw Exception('offline');
          return http.Response(jsonEncode(_created(clock.now, 'inc-1')), 201);
        },
        get: (url, {timeout = DriverSosApi.callTimeout}) async =>
            http.Response('{"incident":null}', 200),
      );
      final sos = make(api, ({required bool fresh}) async {
        n++;
        if (n > 1) throw Exception('no GPS');
        return const SosFix(latitude: 49.5, longitude: -123.1);
      });
      sos.begin(source: SosSource.appButton, silent: true);
      await countdown();
      timers.fireFirst();
      await settle();
      expect(sos.phase, SosPhase.alerted);
      expect(lats, [49.5, 49.5]);
    });
  });

  group('P8-3 withdrawals', () {
    late List<Completer<http.Response>> pending;
    late List<String> cancelled;
    late DriverSosApi api;

    setUp(() {
      pending = [];
      cancelled = [];
      api = DriverSosApi(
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
        get: (url, {timeout = DriverSosApi.callTimeout}) async =>
            http.Response('{"incident":null}', 200),
      );
    });

    Future<DriverSos> stopAndPressAgain() async {
      final sos = make(api, ({required bool fresh}) async =>
          const SosFix(latitude: 49.28, longitude: -123.12));
      sos.begin(source: SosSource.appButton, silent: true);
      await countdown();
      await sos.cancelAlert();
      sos.begin(source: SosSource.appButton, silent: true);
      await countdown();
      expect(pending, hasLength(2));
      return sos;
    }

    test('the stopped press answers first with the incident the new one gets: '
        'nothing is cancelled', () async {
      final sos = await stopAndPressAgain();
      pending[0].complete(http.Response(jsonEncode(_created(clock.now, 'inc-X')), 201));
      await settle();
      expect(cancelled, isEmpty, reason: 'held while the new SOS is sending');
      pending[1].complete(http.Response(jsonEncode(_created(clock.now, 'inc-X')), 200));
      await settle();
      expect(sos.phase, SosPhase.alerted);
      expect(cancelled, isEmpty);
    });

    test('a different incident for the new press: the stopped one is withdrawn', () async {
      final sos = await stopAndPressAgain();
      pending[0].complete(http.Response(jsonEncode(_created(clock.now, 'inc-old')), 201));
      await settle();
      pending[1].complete(http.Response(jsonEncode(_created(clock.now, 'inc-new')), 201));
      await settle();
      expect(sos.incident?.id, 'inc-new');
      expect(cancelled, ['inc-old']);
    });

    test('with nothing live, a late answer is withdrawn at once', () async {
      final sos = make(api, ({required bool fresh}) async =>
          const SosFix(latitude: 49.28, longitude: -123.12));
      sos.begin(source: SosSource.appButton, silent: true);
      await countdown();
      await sos.cancelAlert();
      pending[0].complete(http.Response(jsonEncode(_created(clock.now, 'inc-1')), 201));
      await settle();
      expect(cancelled, ['inc-1']);
    });
  });

  group('P8-5 pending SOS survives an app kill', () {
    test('kept on disk while undelivered; the next start resumes it', () async {
      final store = MemorySosPendingStore();
      var online = false;
      final creates = <Map<String, dynamic>>[];
      final api = DriverSosApi(
        post: (url, {body, timeout = DriverSosApi.callTimeout}) async {
          if (url.path.endsWith('/driver/sos')) {
            creates.add(jsonDecode(body as String) as Map<String, dynamic>);
            if (!online) throw Exception('offline');
            return http.Response(jsonEncode(_created(clock.now, 'inc-1')), 201);
          }
          return http.Response('{}', 200);
        },
        get: (url, {timeout = DriverSosApi.callTimeout}) async =>
            http.Response(jsonEncode({'incident': _incident(clock.now, 'inc-1')}), 200),
      );
      final dialed = <String>[];
      final first = make(api, ({required bool fresh}) async =>
          const SosFix(latitude: 49.28, longitude: -123.12),
          store: store, rideId: 'ride-9', dialed: dialed);
      first.begin(source: SosSource.appButton, silent: true);
      await countdown();
      await first.storeIdle;
      expect(first.phase, SosPhase.retrying);
      final saved = store.value;
      expect(saved, isNotNull);
      expect(saved!.rideId, 'ride-9');
      expect(saved.latitude, 49.28);
      expect(saved.source, 'app_button');
      expect(jsonEncode(saved.toJson()), isNot(contains('911')));

      // The app is killed; a minute later it starts again, online, with no GPS.
      clock.advance(const Duration(minutes: 1));
      online = true;
      timers = FakeTimers(clock: clock);
      final second = make(api, ({required bool fresh}) async => null,
          store: store, dialed: dialed);
      expect(await second.restore(), isTrue);
      await settle();
      await second.storeIdle;
      expect(second.phase, SosPhase.alerted);
      expect(creates.last['ride_id'], 'ride-9');
      expect(creates.last['latitude'], 49.28, reason: 'the stored fix is the fallback');
      expect(store.value, isNull, reason: 'cleared once delivered');
      expect(dialed, isEmpty, reason: 'a resumed SOS never dials by itself');
    });

    test('a pending SOS older than 15 minutes is dropped, not resent', () async {
      final store = MemorySosPendingStore()
        ..value = PendingSos(
            id: 'sos-old',
            createdAt: clock.now.subtract(const Duration(minutes: 16)));
      var creates = 0;
      final api = DriverSosApi(
        post: (url, {body, timeout = DriverSosApi.callTimeout}) async {
          creates++;
          return http.Response('{}', 200);
        },
        get: (url, {timeout = DriverSosApi.callTimeout}) async =>
            http.Response('{"incident":null}', 200),
      );
      final sos = make(api, ({required bool fresh}) async => null, store: store);
      expect(await sos.restore(), isFalse);
      await sos.storeIdle;
      expect(sos.phase, SosPhase.idle);
      expect(creates, 0);
      expect(store.value, isNull);
    });

    test('stopping an undelivered SOS clears it from disk', () async {
      final store = MemorySosPendingStore();
      final api = DriverSosApi(
        post: (url, {body, timeout = DriverSosApi.callTimeout}) async =>
            throw Exception('offline'),
      );
      final sos = make(api, ({required bool fresh}) async =>
          const SosFix(latitude: 49.28, longitude: -123.12), store: store);
      sos.begin(source: SosSource.appButton, silent: true);
      await countdown();
      await sos.storeIdle;
      expect(store.value, isNotNull);
      await sos.cancelAlert();
      await sos.storeIdle;
      expect(store.value, isNull);
    });

    test('PendingSos round-trips through JSON', () {
      final p = PendingSos(
          id: 'sos-1', createdAt: clock.now, rideId: 'r', latitude: 1, longitude: 2);
      final back = PendingSos.fromJson(jsonDecode(jsonEncode(p.toJson())))!;
      expect(back.id, 'sos-1');
      expect(back.createdAt, clock.now);
      expect(back.rideId, 'r');
      expect(back.latitude, 1);
      expect(PendingSos.fromJson({'id': ''}), isNull);
    });
  });

  group('P8-4 risk challenge', () {
    HttpRiskChallengeRepository repo(int status, Object body) =>
        HttpRiskChallengeRepository(
            post: (url, b) async => http.Response(jsonEncode(body), status));

    test('410 expired is expired; 200 locked is locked; attempts_remaining passes through',
        () async {
      expect(
          await repo(410, {'detail': 'This challenge has expired'}).verify(rideId: 'r', code: '1'),
          RiskVerifyOutcome.expired);
      expect(
          await repo(200, {'verified': false, 'attempts_remaining': 0, 'locked': true})
              .verify(rideId: 'r', code: '1'),
          RiskVerifyOutcome.locked);
      final r = await repo(200, {'verified': false, 'attempts_remaining': 1})
          .verifyDetailed(rideId: 'r', code: '1');
      expect(r.outcome, RiskVerifyOutcome.incorrect);
      expect(r.attemptsRemaining, 1);
    });

    RiskChallengeController controller(List<http.Response> answers, List<RiskDeclineReason> declined) {
      final periodic = FakePeriodicFactory();
      final c = RiskChallengeController(
        rideId: 'r1',
        repository: HttpRiskChallengeRepository(post: (url, b) async => answers.removeAt(0)),
        onDeclined: declined.add,
        periodic: periodic.call,
        once: (d, cb) {
          cb();
          return Timer(Duration.zero, () {});
        },
      );
      c.onInit();
      return c;
    }

    test('the server\'s attempts_remaining sets the attempt; locked ends it', () async {
      final declined = <RiskDeclineReason>[];
      final c = controller([
        http.Response(jsonEncode({'verified': false, 'attempts_remaining': 1}), 200),
        http.Response(jsonEncode({'verified': false, 'attempts_remaining': 0, 'locked': true}), 200),
      ], declined);
      c.setCode('1111');
      await c.verify();
      expect(c.status.value, RiskChallengeStatus.incorrect);
      expect(c.attempt.value, 3, reason: 'server says one guess left of three');
      c.setCode('2222');
      await c.verify();
      expect(c.status.value, RiskChallengeStatus.lockedOut);
      expect(declined, [RiskDeclineReason.tooManyAttempts]);
    });

    test('410 already verified verifies; 410 expired is time up', () async {
      final declined = <RiskDeclineReason>[];
      final ok = controller(
          [http.Response(jsonEncode({'detail': 'This challenge was already verified'}), 410)],
          declined);
      ok.setCode('1234');
      await ok.verify();
      expect(ok.status.value, RiskChallengeStatus.verified);

      final late = controller(
          [http.Response(jsonEncode({'detail': 'This challenge has expired'}), 410)], declined);
      late.setCode('1234');
      await late.verify();
      expect(late.status.value, RiskChallengeStatus.timeUp);
      expect(declined, [RiskDeclineReason.timeUp]);
    });
  });
}
