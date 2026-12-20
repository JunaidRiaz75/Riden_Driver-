// DeviceController: the server flag gates everything. Flag off (or unknown)
// means nothing is collected and the key is absent from request bodies.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/device_controller.dart';
import 'package:riden_driver_app/services/device_fingerprint_service.dart';

import 'device_fingerprint_service_test.dart'
    show FakeSource, MemoryInstallIdStore;
import 'support/device_harness.dart';

class FakeFlags implements ClientFlagsSource {
  FakeFlags(this.answer);
  Object answer; // bool, or an Object to throw
  int calls = 0;

  @override
  Future<bool> behavioralAnalyticsEnabled() async {
    calls++;
    final a = answer;
    if (a is bool) return a;
    throw a;
  }
}

class CountingSource extends FakeSource {
  int reads = 0;

  @override
  Future<DeviceFacts> deviceFacts() {
    reads++;
    return super.deviceFacts();
  }
}

class Clock {
  DateTime now = DateTime(2026, 10, 3, 12);
  void advance(Duration d) => now = now.add(d);
}

void main() {
  installFakeSecureStorage();
  Get.testMode = true;

  late Clock clock;
  late CountingSource source;
  late MemoryInstallIdStore store;

  setUp(() {
    resetDeviceState();
    Get.reset();
    clock = Clock();
    source = CountingSource();
    store = MemoryInstallIdStore();
  });

  DeviceController build(FakeFlags flags, {Duration? ttl}) => DeviceController(
        flags: flags,
        collector: DeviceFingerprintCollector(
          source: source,
          installId: InstallIdProvider(store: store),
        ),
        clock: () => clock.now,
        flagTtl: ttl ?? const Duration(minutes: 10),
      );

  group('flag off: nothing is collected', () {
    test('no platform read, no install id minted, no fingerprint', () async {
      final c = build(FakeFlags(false));
      await c.ensureLoaded();
      expect(c.analyticsEnabled, isFalse);
      expect(c.fingerprintOrNull, isNull);
      expect(source.reads, 0);
      expect(store.reads, 0);
      expect(store.writes, 0);
      expect(store.value, isNull);
    });

    test('the key is absent from request bodies', () async {
      Get.put<DeviceController>(build(FakeFlags(false)));
      await Get.find<DeviceController>().ensureLoaded();
      final body = <String, dynamic>{'identifier': 'a@b.c'};
      final out = DeviceController.attach(body)!;
      expect(out.containsKey('device_fingerprint'), isFalse);
      expect(out, {'identifier': 'a@b.c'});
    });

    test('refreshAfterSignIn does not collect either', () async {
      final c = build(FakeFlags(false));
      await c.ensureLoaded();
      c.refreshAfterSignIn();
      await c.ensureLoaded(recollect: true);
      expect(source.reads, 0);
    });
  });

  group('flag unknown or malformed: also off (fail closed)', () {
    test('endpoint unreachable', () async {
      final c = build(FakeFlags(Exception('offline')));
      await c.ensureLoaded();
      expect(c.analyticsEnabled, isFalse);
      expect(c.fingerprintOrNull, isNull);
      expect(source.reads, 0);
      expect(store.writes, 0);
    });

    test('retries after the failure window, not before', () async {
      final flags = FakeFlags(Exception('offline'));
      final c = build(flags);
      await c.ensureLoaded();
      await c.ensureLoaded();
      expect(flags.calls, 1); // within failureRetry: no hammering
      clock.advance(const Duration(minutes: 2));
      flags.answer = true;
      await c.ensureLoaded();
      expect(flags.calls, 2);
      expect(c.fingerprintOrNull, isNotNull);
    });
  });

  group('flag on: the fingerprint is collected and attached', () {
    test('collected once the flag is known', () async {
      final c = build(FakeFlags(true));
      expect(c.fingerprintOrNull, isNull); // before the first load: nothing
      await c.ensureLoaded();
      final fp = c.fingerprintOrNull!;
      expect(fp['platform'], 'android');
      expect(isUuidV4(fp['install_id'] as String), isTrue);
      expect(source.reads, 1);
    });

    test('attach puts it under device_fingerprint', () async {
      Get.put<DeviceController>(build(FakeFlags(true)));
      await Get.find<DeviceController>().ensureLoaded();
      final body = <String, dynamic>{'identifier': 'a@b.c'};
      final out = DeviceController.attach(body)!;
      expect(out['identifier'], 'a@b.c');
      expect(out['device_fingerprint'], isA<Map>());
      expect((out['device_fingerprint'] as Map)['platform'], 'android');
      expect(body.containsKey('device_fingerprint'), isFalse);
    });

    test('attach before the controller exists leaves the body alone', () {
      final body = <String, dynamic>{'a': 1};
      expect(identical(DeviceController.attach(body), body), isTrue);
    });

    test('collection failure: nothing is sent', () async {
      source.deviceError = StateError('boom');
      final c = build(FakeFlags(true));
      await c.ensureLoaded();
      expect(c.analyticsEnabled, isTrue);
      expect(c.fingerprintOrNull, isNull);
      Get.put<DeviceController>(c);
      expect(DeviceController.attach({'a': 1})!.containsKey('device_fingerprint'),
          isFalse);
    });

    test('collection timeout: nothing is sent', () async {
      final c = DeviceController(
        flags: FakeFlags(true),
        collector: DeviceFingerprintCollector(
          source: source..hang = Completer<DeviceFacts>(),
          installId: InstallIdProvider(store: store),
          timeout: const Duration(milliseconds: 30),
        ),
        clock: () => clock.now,
      );
      await c.ensureLoaded();
      expect(c.fingerprintOrNull, isNull);
    });
  });

  group('TTL and refresh', () {
    test('the flag is cached within the TTL', () async {
      final flags = FakeFlags(true);
      final c = build(flags);
      await c.ensureLoaded();
      clock.advance(const Duration(minutes: 9));
      await c.ensureLoaded();
      expect(flags.calls, 1);
      expect(source.reads, 1);
    });

    test('after the TTL the flag is asked again; still on keeps the fingerprint', () async {
      final flags = FakeFlags(true);
      final c = build(flags);
      await c.ensureLoaded();
      clock.advance(const Duration(minutes: 11));
      await c.ensureLoaded();
      expect(flags.calls, 2);
      expect(c.fingerprintOrNull, isNotNull);
      expect(source.reads, 1); // no needless re-collection
    });

    test('a stale flag answer sends nothing until it is re-confirmed', () async {
      final flags = FakeFlags(true);
      final c = build(flags);
      await c.ensureLoaded();
      expect(c.fingerprintOrNull, isNotNull);
      clock.advance(const Duration(minutes: 11));
      // Stale: the getter returns nothing and starts a background re-check...
      expect(c.fingerprintOrNull, isNull);
      await c.ensureLoaded(); // joins that re-check
      expect(flags.calls, 2);
      // ...and once re-confirmed it is back.
      expect(c.fingerprintOrNull, isNotNull);
    });

    test('the server switching the flag off drops the fingerprint', () async {
      final flags = FakeFlags(true);
      final c = build(flags);
      await c.ensureLoaded();
      expect(c.fingerprintOrNull, isNotNull);
      flags.answer = false;
      clock.advance(const Duration(minutes: 11));
      await c.ensureLoaded();
      expect(c.analyticsEnabled, isFalse);
      expect(c.fingerprintOrNull, isNull);
    });

    test('the install id survives the flag going off and on again', () async {
      final flags = FakeFlags(true);
      final c = build(flags);
      await c.ensureLoaded();
      final first = c.fingerprintOrNull!['install_id'];
      flags.answer = false;
      clock.advance(const Duration(minutes: 11));
      await c.ensureLoaded();
      flags.answer = true;
      clock.advance(const Duration(minutes: 11));
      await c.ensureLoaded();
      expect(c.fingerprintOrNull!['install_id'], first);
    });

    test('refreshAfterSignIn re-collects, but not more often than the interval', () async {
      final c = build(FakeFlags(true));
      await c.ensureLoaded();
      expect(source.reads, 1);

      await c.ensureLoaded(recollect: true);
      expect(source.reads, 1); // too soon

      clock.advance(const Duration(minutes: 6));
      source.mocked = true;
      await c.ensureLoaded(recollect: true);
      expect(source.reads, 2);
      expect(c.fingerprintOrNull!['mock_location_enabled'], true);
    });

    test('a failed collection is retried by the next sign-in refresh', () async {
      source.deviceError = StateError('boom');
      final c = build(FakeFlags(true));
      await c.ensureLoaded();
      expect(c.fingerprintOrNull, isNull);
      source.deviceError = null;
      await c.ensureLoaded(recollect: true);
      expect(c.fingerprintOrNull, isNotNull);
    });

    test('concurrent callers share one load', () async {
      final flags = FakeFlags(true);
      final c = build(flags);
      await Future.wait([c.ensureLoaded(), c.ensureLoaded(), c.ensureLoaded()]);
      expect(flags.calls, 1);
      expect(source.reads, 1);
    });

    test('warmUp never throws, even if everything fails', () async {
      source.deviceError = StateError('boom');
      final c = build(FakeFlags(Exception('offline')));
      c.warmUp();
      await c.ensureLoaded();
      expect(c.fingerprintOrNull, isNull);
    });
  });

  test('the driver app reads the flag from the API root, not under /auth', () {
    final url = ApiConstants.clientFlagsEndpoint;
    expect(url, endsWith('/config/client-flags'));
    expect(url, isNot(contains('/auth/')));
    expect(Uri.parse(url).hasAuthority, isTrue);
  });

  group('HttpClientFlagsSource', () {
    late Wire wire;
    setUp(() => wire = Wire());

    final source = HttpClientFlagsSource('https://api.test/config/client-flags');

    test('on: only the literal true', () async {
      final on = await withServer(wire,
          (r) => json({'behavioral_analytics_enabled': true}),
          source.behavioralAnalyticsEnabled);
      expect(on, isTrue);
    });

    test('off', () async {
      expect(
          await withServer(wire, (r) => json({'behavioral_analytics_enabled': false}),
              source.behavioralAnalyticsEnabled),
          isFalse);
    });

    test('anything not literally true is off', () async {
      for (final body in <Object?>[
        {'behavioral_analytics_enabled': 'true'},
        {'behavioral_analytics_enabled': 1},
        {'behavioral_analytics_enabled': null},
        <String, Object?>{},
        ['behavioral_analytics_enabled'],
        'true',
      ]) {
        expect(await withServer(wire, (r) => json(body), source.behavioralAnalyticsEnabled),
            isFalse,
            reason: '$body');
      }
    });

    test('a non-200 throws (the controller then fails closed)', () async {
      await expectLater(
          withServer(wire, (r) => json({'behavioral_analytics_enabled': true}, 500),
              source.behavioralAnalyticsEnabled),
          throwsStateError);
    });

    test('public GET: no Authorization header, no body', () async {
      await withServer(wire, (r) => json({'behavioral_analytics_enabled': false}),
          source.behavioralAnalyticsEnabled);
      final req = wire.requests.single;
      expect(req.method, 'GET');
      expect(req.url.path, '/config/client-flags');
      expect(req.headers.containsKey('Authorization'), isFalse);
      expect(req.url.query, isEmpty);
      expect(req.body, isEmpty);
    });
  });
}
