import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Home_options/insurance_certificate_sheet.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/services/waybill_repository.dart';

const _rideId = '66f1a2b3c4d5e6f7a8b9c0d1';

BookingModel ride(String id) =>
    BookingModel.fromJson(<String, dynamic>{'id': id, 'status': 'completed'});

Map<String, dynamic> waybill({Map<String, dynamic>? insurance}) => {
      'ride_id': _rideId,
      'status': 'completed',
      'ride': {'ride_number': 'R-1', 'time': '8:57 PM ; PDT'},
      'driver': {'name': 'Driver', 'license_plate': 'ABC123'},
      'insurance': insurance ??
          {'provider': null, 'policy_number': null, 'valid_until': null},
      'fare': <String, dynamic>{},
    };

void main() {
  group('resolveRideId', () {
    test('uses the Mongo id string, never the int id (0 for Mongo ids)', () {
      final current = ride(_rideId);
      expect(current.id, 0);
      expect(WaybillRepository.resolveRideId(current: current), _rideId);
    });

    test('an explicit trip wins, then the current ride, then history', () {
      final current = ride('cur');
      final history = [ride('h1'), ride('h2')];
      expect(
          WaybillRepository.resolveRideId(
              explicit: 'x', current: current, history: history),
          'x');
      expect(
          WaybillRepository.resolveRideId(current: current, history: history),
          'cur');
      expect(WaybillRepository.resolveRideId(history: history), 'h1');
      expect(WaybillRepository.resolveRideId(), isNull);
    });
  });

  group('fetch', () {
    test('asks for the string id with the driver timezone', () async {
      final calls = <Uri>[];
      final repo = WaybillRepository(
        get: (u) async {
          calls.add(u);
          return http.Response(jsonEncode(waybill()), 200);
        },
        timezone: () async => 'America/Vancouver',
      );
      final r = await repo.fetch(_rideId);
      expect(calls.single.path, endsWith('/driver-rides/$_rideId/waybill'));
      expect(calls.single.queryParameters['tz'], 'America/Vancouver');
      expect(r.section('ride')?['ride_number'], 'R-1');
      expect(r.offline, isFalse);
    });

    test('no tz param when the zone is unknown', () async {
      Uri? called;
      final repo = WaybillRepository(
        get: (u) async {
          called = u;
          return http.Response(jsonEncode(waybill()), 200);
        },
        timezone: () async => null,
      );
      await repo.fetch(_rideId);
      expect(called!.queryParameters.containsKey('tz'), isFalse);
    });

    test('no ride means no request', () async {
      var called = false;
      final repo = WaybillRepository(
        get: (u) async {
          called = true;
          return http.Response('{}', 200);
        },
        timezone: () async => null,
      );
      final r = await repo.fetch(null);
      expect(r.noRide, isTrue);
      expect(called, isFalse);
    });

    test('the offline refusal is reported', () async {
      final repo = WaybillRepository(
        get: (u) async => http.Response(
            jsonEncode({
              'detail': {'code': 'WAYBILL_OFFLINE', 'message': 'Go online'}
            }),
            403),
        timezone: () async => null,
      );
      final r = await repo.fetch(_rideId);
      expect(r.offline, isTrue);
      expect(r.data, isNull);
    });

    test('other failures come back empty', () async {
      final repo = WaybillRepository(
        get: (u) async => http.Response('{"detail":"Ride not found"}', 404),
        timezone: () async => null,
      );
      final r = await repo.fetch(_rideId);
      expect(r.data, isNull);
      expect(r.offline, isFalse);
      expect(r.noRide, isFalse);
    });
  });

  group('WaybillInsurance', () {
    test('reads the policy from the waybill', () {
      final ins = WaybillInsurance.fromSection({
        'provider': 'ICBC',
        'policy_number': 'P-42',
        'valid_until': '2027-03-14T23:59:59',
      })!;
      expect(ins.provider, 'ICBC');
      expect(ins.policyNumber, 'P-42');
      expect(ins.validUntilLabel, '2027-03-14');
    });

    test('no policy on file is null, not a blank card', () {
      expect(
          WaybillInsurance.fromSection(
              {'provider': null, 'policy_number': '', 'valid_until': null}),
          isNull);
      expect(WaybillInsurance.fromSection(null), isNull);
    });
  });

  group('insuranceEmptyMessage', () {
    test('says why there is nothing to show, never a fake document', () {
      expect(insuranceEmptyMessage(const WaybillResult(offline: true)),
          contains('online'));
      expect(insuranceEmptyMessage(const WaybillResult(noRide: true)),
          contains('first trip'));
      expect(insuranceEmptyMessage(const WaybillResult()),
          contains("Couldn't load"));
      expect(insuranceEmptyMessage(WaybillResult(data: waybill())),
          contains('policy on file'));
    });
  });
}
