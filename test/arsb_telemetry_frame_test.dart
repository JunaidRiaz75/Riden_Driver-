import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';

Position pos({
  double accuracy = 8.5,
  double speed = 10.0,
  double heading = 90.0,
  bool isMocked = false,
}) =>
    Position(
      longitude: -97.1384,
      latitude: 49.8951,
      timestamp: DateTime.utc(2026, 10, 3, 15),
      accuracy: accuracy,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: heading,
      headingAccuracy: 0,
      speed: speed,
      speedAccuracy: 0,
      isMocked: isMocked,
    );

Map<String, Object?> frame(Position p, {bool android = true, bool ios = false, double? accelG}) => buildTelemetryFrame(
      rideId: 'r1',
      driverId: 'd1',
      now: DateTime.utc(2026, 10, 3, 15, 0, 1),
      position: p,
      accelG: accelG,
      androidPlatform: android,
      iosPlatform: ios,
    );

void main() {
  group('buildTelemetryFrame', () {
    test('keeps every field M-01 already reads, unchanged', () {
      final f = frame(pos(speed: 10, heading: 90), accelG: -0.12);
      expect(f['ride_id'], 'r1');
      expect(f['driver_id'], 'd1');
      expect(f['ts'], '2026-10-03T15:00:01.000Z');
      expect(f['lat'], 49.8951);
      expect(f['lng'], -97.1384);
      expect(f['speed_kmh'], closeTo(36.0, 1e-9));
      expect(f['heading_deg'], 90.0);
      expect(f['accel_g'], -0.12);
    });

    test('speed is clamped to 0..300 km/h and an unknown heading is null', () {
      expect(frame(pos(speed: 200))['speed_kmh'], 300);
      expect(frame(pos(speed: -1))['speed_kmh'], 0);
      expect(frame(pos(heading: -1))['heading_deg'], isNull);
    });

    test('ts is UTC even when the clock handed in is local', () {
      final f = buildTelemetryFrame(
        rideId: 'r1',
        driverId: 'd1',
        now: DateTime.utc(2026, 10, 3, 15).toLocal(),
        position: pos(),
        androidPlatform: true,
        iosPlatform: false,
      );
      expect((f['ts'] as String).endsWith('Z'), isTrue);
    });

    test('carries the fix accuracy', () {
      expect(frame(pos(accuracy: 8.5))['accuracy_m'], 8.5);
      expect(frame(pos(accuracy: 3.2))['accuracy_m'], 3.2);
    });

    test('an accuracy the platform does not provide is null, not 0', () {
      expect(frame(pos(accuracy: 0))['accuracy_m'], isNull);
      expect(frame(pos(accuracy: -1))['accuracy_m'], isNull);
    });

    test('a non-finite accuracy is dropped so jsonEncode cannot fail the whole frame', () {
      for (final bad in [double.nan, double.infinity, double.negativeInfinity]) {
        final f = frame(pos(accuracy: bad));
        expect(f['accuracy_m'], isNull);
        expect(() => jsonEncode(f), returnsNormally);
      }
    });

    test('Android reports the mock-location flag as it is', () {
      expect(frame(pos(isMocked: true))['is_mocked'], isTrue);
      expect(frame(pos(isMocked: false))['is_mocked'], isFalse);
    });

    test('iOS reports isSimulatedBySoftware (iOS 15+) through the same flag', () {
      expect(frame(pos(isMocked: true), android: false, ios: true)['is_mocked'], isTrue);
      expect(frame(pos(isMocked: false), android: false, ios: true)['is_mocked'], isFalse);
    });

    test('a platform that cannot say sends null, never a false that would read as verified genuine', () {
      expect(frame(pos(isMocked: false), android: false)['is_mocked'], isNull);
      expect(frame(pos(isMocked: true), android: false)['is_mocked'], isNull);
    });

    test('the frame round-trips through JSON with the new keys', () {
      final decoded = jsonDecode(jsonEncode(frame(pos(isMocked: true)))) as Map<String, dynamic>;
      expect(decoded.keys, containsAll(['accuracy_m', 'is_mocked']));
      expect(decoded['accuracy_m'], 8.5);
      expect(decoded['is_mocked'], isTrue);
    });

    test('the platform default is used when none is injected', () {
      final f = buildTelemetryFrame(rideId: 'r1', driverId: 'd1', now: DateTime.utc(2026), position: pos());
      expect(f.containsKey('is_mocked'), isTrue); // true/false on Android and iOS, null elsewhere (a Mac or Linux test host)
    });
  });
}
