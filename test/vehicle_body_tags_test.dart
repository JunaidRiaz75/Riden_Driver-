// Vehicle body-style tags + the "Active vehicle" choice (driver side of the
// 2026-10-13 vehicle-tags contract): the garage reads body_tag /
// body_tag_display / can_make_primary, falls back to today's category text
// on an older server, make-primary refusals show the server's words, and
// presence_offline VEHICLE_NOT_DISPATCHABLE gets its own title.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/vehicle_controller.dart';
import 'package:riden_driver_app/models/driver_vehicle.dart';
import 'package:riden_driver_app/services/server_offline_service.dart';

import 'support/device_harness.dart';

Map<String, dynamic> _err(String code, String message) => {
      'detail': {'code': code, 'message': message},
    };

void main() {
  group('DriverVehicle body tag', () {
    test('reads body_tag, the server display name and can_make_primary', () {
      final v = DriverVehicle.fromJson({
        'id': 'v1',
        'model': 'Toyota Sienna',
        'category': 'van',
        'body_tag': 'VAN_XL',
        'body_tag_display': 'Van / XL',
        'verification_status': 'approved',
        'is_primary': true,
        'can_make_primary': true,
      });
      expect(v.bodyTag, 'van_xl');
      expect(v.tagLabel, 'Van / XL');
      expect(v.selectableAsActive, isTrue);
      expect(v.notSelectableReason, isEmpty);
    });

    test('a tag without a display name uses the known name', () {
      final v = DriverVehicle.fromJson({
        'id': 'v1',
        'category': 'luxury',
        'body_tag': 'black_badge',
      });
      expect(v.tagLabel, 'Black Badge (chauffeur)');
      for (final t in const {
        'economy': 'Economy',
        'standard': 'Standard',
        'suv': 'SUV',
        'van_xl': 'Van / XL',
        'premium': 'Premium',
        'premium_suv': 'Premium SUV',
        'black_badge': 'Black Badge (chauffeur)',
        'wheelchair': 'Wheelchair accessible',
      }.entries) {
        expect(bodyTagDisplayName(t.key), t.value);
      }
      expect(bodyTagDisplayName(''), isNull);
      expect(bodyTagDisplayName('hovercraft'), isNull);
    });

    test('an older server without body_tag shows the category text', () {
      final v = DriverVehicle.fromJson({
        'id': 'v1',
        'category': 'handicap',
        'verification_status': 'approved',
      });
      expect(v.bodyTag, isEmpty);
      expect(v.tagLabel, 'Wheelchair accessible');
      // No can_make_primary: approval decides.
      expect(v.canMakePrimary, isNull);
      expect(v.selectableAsActive, isTrue);
    });

    test('not selectable: the server reason is shown', () {
      final v = DriverVehicle.fromJson({
        'id': 'v2',
        'category': 'suv',
        'body_tag': 'suv',
        'verification_status': 'pending',
        'can_make_primary': false,
        'can_make_primary_reason': 'VEHICLE_NOT_APPROVED',
        'can_make_primary_message': 'Waiting for Riden to approve this car.',
      });
      expect(v.selectableAsActive, isFalse);
      expect(v.notSelectableReason, 'Waiting for Riden to approve this car.');
    });

    test('the reason code is not shown; can_make_primary_message is', () {
      final v = DriverVehicle.fromJson({
        'id': 'v2',
        'verification_status': 'pending',
        'can_make_primary': false,
        'can_make_primary_reason': 'VEHICLE_NOT_APPROVED',
        'can_make_primary_message':
            'Only an approved vehicle can be your active vehicle.',
      });
      expect(v.notSelectableReason,
          'Only an approved vehicle can be your active vehicle.');
      final codeOnly = DriverVehicle.fromJson({
        'id': 'v3',
        'verification_status': 'suspended',
        'can_make_primary': false,
        'can_make_primary_reason': 'VEHICLE_SUSPENDED',
      });
      expect(codeOnly.notSelectableReason,
          'Only an approved vehicle can be your active vehicle.');
    });

    test('can_make_primary as {allowed, reason} is read too', () {
      final v = DriverVehicle.fromJson({
        'id': 'v2',
        'verification_status': 'suspended',
        'can_make_primary': {'allowed': false, 'reason': 'Suspended by Riden.'},
      });
      expect(v.selectableAsActive, isFalse);
      expect(v.notSelectableReason, 'Suspended by Riden.');
      expect(v.verificationLabel, 'Suspended');
    });

    test('an unapproved car with no server verdict gets the contract line', () {
      final v = DriverVehicle.fromJson({
        'id': 'v2',
        'verification_status': 'rejected',
      });
      expect(v.selectableAsActive, isFalse);
      expect(v.notSelectableReason,
          'Only an approved vehicle can be your active vehicle.');
    });

    test('the server verdict wins over the local approval check', () {
      final v = DriverVehicle.fromJson({
        'id': 'v2',
        'verification_status': 'approved',
        'can_make_primary': false,
        'can_make_primary_reason': 'VEHICLE_INACTIVE',
        'can_make_primary_message': 'Deactivated by Riden.',
      });
      expect(v.selectableAsActive, isFalse);
      expect(v.notSelectableReason, 'Deactivated by Riden.');
    });
  });

  group('makePrimaryError', () {
    test('each 409 code keeps the server message', () {
      final cases = {
        'VEHICLE_NOT_APPROVED': 'Vehicle not approved',
        'GO_OFFLINE_FIRST': 'Go offline first',
        'RIDE_IN_PROGRESS': 'Ride in progress',
      };
      for (final c in cases.entries) {
        final e = makePrimaryError(
            409, '{"detail":{"code":"${c.key}","message":"From the server."}}');
        expect(e.title, c.value);
        expect(e.message, 'From the server.');
      }
    });

    test('a code without a message gets a sensible line', () {
      final e = makePrimaryError(409, '{"detail":{"code":"GO_OFFLINE_FIRST"}}');
      expect(e.message, 'Go offline to switch vehicles');
    });

    test('anything else is a generic failure', () {
      final e = makePrimaryError(500, 'oops');
      expect(e.title, 'Could not switch vehicle');
      expect(e.message, 'Could not switch vehicle (500)');
    });
  });

  test('presence_offline VEHICLE_NOT_DISPATCHABLE → "Vehicle unavailable"', () {
    final n = ServerOfflineNotice.fromPayload({
      'reason': 'VEHICLE_NOT_DISPATCHABLE',
      'message': 'Your active vehicle is no longer available for rides.',
    }, ServerOfflineSource.socket);
    expect(n.title, 'Vehicle unavailable');
    expect(n.message, 'Your active vehicle is no longer available for rides.');
  });

  group('VehicleController.makePrimary', () {
    installFakeSecureStorage();
    Get.testMode = true;

    late Wire wire;
    late VehicleController vc;
    late http.Response makePrimaryReply;

    final primary = {
      'id': 'v1',
      'model': 'Toyota Camry',
      'plate_number': 'ABC-123',
      'color': 'Silver',
      'category': 'standard',
      'body_tag': 'standard',
      'body_tag_display': 'Standard',
      'is_active': true,
      'verification_status': 'approved',
    };
    final garage = {
      'items': [
        {...primary, 'is_primary': true, 'can_make_primary': true},
        {
          'id': 'v2',
          'model': 'Honda CR-V',
          'plate_number': 'XYZ-9',
          'category': 'standard',
          'body_tag': 'suv',
          'body_tag_display': 'SUV',
          'is_primary': false,
          'is_active': false,
          'verification_status': 'approved',
          'can_make_primary': true,
        },
      ],
    };

    http.Response route(http.Request req) {
      final line = '${req.method} ${req.url.path}';
      if (line == 'GET /driver/vehicle') return json(primary);
      if (line == 'GET /driver/vehicle/all') return json(garage);
      if (line == 'POST /driver/vehicle/v2/make-primary') return makePrimaryReply;
      return json([]);
    }

    setUp(() {
      resetDeviceState();
      Get.reset();
      wire = Wire();
    });

    Future<bool?> run() async {
      bool? result;
      await withServer(wire, route, () async {
        final auth = Get.put(AuthController());
        auth.token.value = 'tok';
        vc = Get.put(VehicleController());
        await vc.fetchMyVehicle();
        await vc.fetchGarage();
        wire.requests.clear();
        try {
          result = await vc.makePrimary('v2');
        } catch (_) {}
      });
      return result;
    }

    test('the menu card shows the active car\'s tag', () async {
      makePrimaryReply = json({'ok': true});
      await run();
      expect(vc.garage.first.isPrimary, isTrue);
      expect(vc.activeTagLabel, 'Standard');
    });

    test('success re-reads the card and the garage', () async {
      makePrimaryReply = json({'ok': true});
      await run();
      expect(wire.to('POST /driver/vehicle/v2/make-primary'), hasLength(1));
      expect(wire.to('GET /driver/vehicle'), hasLength(1));
      expect(wire.to('GET /driver/vehicle/all'), hasLength(1));
      expect(vc.switchingToId.value, isEmpty);
    });

    for (final code in const [
      'VEHICLE_NOT_APPROVED',
      'GO_OFFLINE_FIRST',
      'RIDE_IN_PROGRESS',
    ]) {
      test('409 $code: refused, garage re-read, nothing else changes',
          () async {
        makePrimaryReply = json(_err(code, 'Server says no.'), 409);
        final ok = await run();
        expect(ok, isNot(true));
        expect(wire.to('GET /driver/vehicle/all'), hasLength(1));
        expect(wire.to('GET /driver/vehicle'), isEmpty);
        expect(vc.switchingToId.value, isEmpty);
      });
    }

    test('an older server without tags: the card falls back to category',
        () async {
      primary.remove('body_tag');
      primary.remove('body_tag_display');
      primary['category'] = 'suv';
      (garage['items'] as List).first
        ..remove('body_tag')
        ..remove('body_tag_display')
        ..['category'] = 'suv';
      makePrimaryReply = json({'ok': true});
      await run();
      expect(vc.currentVehicle.value?.bodyTag, isEmpty);
      expect(vc.activeTagLabel, 'SUV');
    });
  });
}
