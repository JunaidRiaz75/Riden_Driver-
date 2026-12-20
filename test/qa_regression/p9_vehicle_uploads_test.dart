// P9 repros: vehicle photo / vehicle document uploads and the add-car flow.
// Harness copied from test/vehicle_controller_requests_test.dart.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/models/vehicle_facts.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/vehicle_controller.dart';

import '../support/device_harness.dart';

const _primary = {
  'id': 'v1',
  'model': 'Toyota Camry',
  'plate_number': 'ABC-123',
  'color': 'Silver',
  'category': 'economy',
  'vehicle_type': 'sedan',
  'manufacturing_year': 2019,
  'seating_capacity': 4,
  'is_active': true,
  'verification_status': 'approved',
};

// A JPEG header is enough for the server's magic-byte check.
final _jpeg = [0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10, 0x4A, 0x46, 0x49, 0x46, 0, 1];

/// The part header the server's FileService.validate_file reads.
String _partType(http.Request r) {
  final text = latin1.decode(r.bodyBytes);
  final m = RegExp(r'content-type: ([^\r\n]+)', caseSensitive: false)
      .allMatches(text)
      .map((e) => e.group(1)!)
      .toList();
  return m.isEmpty ? '' : m.last;
}

const _sedan = VehicleFacts(
    bodyType: 'sedan', seats: 4, wheelchairAccessible: false, powertrain: 'gas');

void main() {
  installFakeSecureStorage();
  Get.testMode = true;
  late Wire wire;

  setUp(() {
    resetDeviceState();
    Get.reset();
    wire = Wire();
  });

  Future<void> run(Responder route, Future<void> Function(AuthController a, VehicleController v) body) =>
      withServer(wire, route, () async {
        final auth = Get.put(AuthController());
        auth.token.value = 'tok';
        final vc = Get.put(VehicleController());
        await vc.fetchMyVehicle();
        await vc.fetchGarage();
        wire.requests.clear();
        try {
          await body(auth, vc);
        } catch (_) {}
      });

  http.Response backendLike(http.Request req) {
    final line = '${req.method} ${req.url.path}';
    if (line == 'GET /driver/vehicle') return json(_primary);
    if (line == 'GET /driver/vehicle/all') return json({'items': [_primary]});
    if (req.method == 'GET') return json([]);
    if (line.endsWith('/photo')) {
      // app/services/file_service.py validate_file: ALLOWED_IMAGE_TYPES
      final t = _partType(req);
      if (!['image/jpeg', 'image/png', 'image/jpg'].contains(t)) {
        return json({'detail': 'Unsupported file type.'}, 400);
      }
      return json({..._primary, 'photo_status': 'pending'});
    }
    if (line == 'POST /driver/vehicle') {
      // second car: created inactive / not primary / pending review
      return json({..._primary, 'id': 'v2', 'model': 'Honda Civic',
        'plate_number': 'NEW-2', 'is_active': false, 'verification_status': 'pending'}, 201);
    }
    return json({});
  }

  test('P9-01 vehicle photo goes out as image/jpeg (server refuses octet-stream)', () async {
    final dir = Directory.systemTemp.createTempSync('p9');
    final f = File('${dir.path}/car.jpg')..writeAsBytesSync(_jpeg);
    await run(backendLike, (a, vc) async {
      await vc.uploadVehiclePhoto(f.path, vehicleId: 'v1');
    });
    final post = wire.to('POST /driver/vehicle/v1/photo').single;
    expect(_partType(post), 'image/jpeg');
  });

  test('P9-02 plate is sent normalised (trimmed, upper-case)', () async {
    await run(backendLike, (a, vc) async {
      // exactly what add_new_car.dart:500 / add_car_details_sheet.dart:442 pass
      await vc.createVehicle(model: 'Honda Civic', plate: ' new-2 ', color: 'Red',
          manufacturingYear: 2020, facts: _sedan);
    });
    final body = wire.bodyOf(wire.to('POST /driver/vehicle').single);
    expect(body['plate_number'], 'NEW-2');
  });

  test('P9-03 adding a 2nd (inactive, pending) car keeps the active car as the card / vehicleId', () async {
    late AuthController auth;
    late VehicleController v;
    await run(backendLike, (a, vc) async {
      auth = a;
      v = vc;
      await vc.createVehicle(model: 'Honda Civic', plate: 'NEW-2', color: 'Red',
          manufacturingYear: 2020, facts: _sedan);
    });
    // card header and the record behind Edit / verification label must agree
    expect(v.vehicleModel.value, v.currentVehicle.value?.model,
        reason: 'card shows the new car while currentVehicle is still the primary');
    expect(auth.vehicleId.value, 'v1', reason: 'vehicleId now points at the unapproved new car');
  });

  test('P9-03 the first car (created active) is adopted as the current car', () async {
    late AuthController auth;
    late VehicleController v;
    http.Response firstCar(http.Request req) {
      final line = '${req.method} ${req.url.path}';
      if (line == 'GET /driver/vehicle') return json({'detail': 'No vehicle'}, 404);
      if (line == 'GET /driver/vehicle/all') return json({'items': []});
      if (line == 'POST /driver/vehicle') {
        return json({..._primary, 'id': 'v9', 'model': 'Honda Civic',
          'plate_number': 'NEW-2', 'is_active': true}, 201);
      }
      return backendLike(req);
    }
    await run(firstCar, (a, vc) async {
      auth = a;
      v = vc;
      await vc.createVehicle(model: 'Honda Civic', plate: 'NEW-2', color: 'Red',
          manufacturingYear: 2020, facts: _sedan);
    });
    expect(v.vehicleModel.value, 'Honda Civic');
    expect(v.currentVehicle.value?.id, 'v9');
    expect(auth.vehicleId.value, 'v9');
    expect(v.lastCreatedVehicleId.value, 'v9');
  });

  test('P9-03 a 2nd car is still reported as the car just created', () async {
    late VehicleController v;
    await run(backendLike, (a, vc) async {
      v = vc;
      await vc.createVehicle(model: 'Honda Civic', plate: 'NEW-2', color: 'Red',
          manufacturingYear: 2020, facts: _sedan);
    });
    expect(v.lastCreatedVehicleId.value, 'v2');
  });

  group('P9-02 normalizePlate', () {
    test('trims, collapses inner spaces, upper-cases', () {
      expect(normalizePlate(' new-2 '), 'NEW-2');
      expect(normalizePlate('ab   12\t3'), 'AB 12 3');
    });
    test('an all-space plate normalises to empty (the forms reject it)', () {
      expect(normalizePlate('   '), isEmpty);
    });
  });
}
