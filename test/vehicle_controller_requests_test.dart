// VehicleController against a scripted server: edits go to
// PUT /driver/vehicle/{id} (never a new POST), the garage comes from
// GET /driver/vehicle/all, and switch / activate / photo calls target the
// car by id instead of the bare primary-only routes.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/vehicle_controller.dart';
import 'package:riden_driver_app/models/driver_vehicle.dart';
import 'package:riden_driver_app/models/vehicle_facts.dart';

import 'support/device_harness.dart';

const _primary = {
  'id': 'v1',
  'model': 'Toyota Camry',
  'plate_number': 'ABC-123',
  'color': 'Silver',
  'category': 'economy',
  'vehicle_type': 'sedan',
  'manufacturing_year': 2019,
  'seating_capacity': 4,
  'photo_url': null,
  'is_active': true,
  'verification_status': 'approved',
};

const _garage = {
  'items': [
    {
      'id': 'v1',
      'model': 'Toyota Camry',
      'plate_number': 'ABC-123',
      'color': 'Silver',
      'category': 'economy',
      'is_primary': true,
      'is_active': true,
      'verification_status': 'approved',
    },
    {
      'id': 'v2',
      'model': 'Honda CR-V',
      'plate_number': 'XYZ-9',
      'color': 'Blue',
      'category': 'suv',
      'is_primary': false,
      'is_active': false,
      'verification_status': 'approved',
    },
  ],
};

http.Response _route(http.Request req) {
  final line = '${req.method} ${req.url.path}';
  if (line == 'GET /driver/vehicle') return json(_primary);
  if (line == 'GET /driver/vehicle/all') return json(_garage);
  if (req.method == 'GET') return json([]);
  if (line == 'PUT /driver/vehicle/v1') {
    return json({
      ..._primary,
      'plate_number': 'NEW-1',
      'verification_status': 'pending',
    });
  }
  if (line == 'POST /driver/vehicle')
    return json({..._primary, 'id': 'v3'}, 201);
  return json({..._primary, 'id': 'v2'});
}

void main() {
  installFakeSecureStorage();
  Get.testMode = true;

  late Wire wire;
  late VehicleController vc;

  setUp(() {
    resetDeviceState();
    Get.reset();
    wire = Wire();
  });

  /// Runs [body] against the scripted server with a signed-in driver and a
  /// controller whose start-up fetches have landed. Snackbars can't render
  /// without an Overlay; only the requests matter here.
  Future<void> run(Future<void> Function() body) =>
      withServer(wire, _route, () async {
        final before = wire.requests.length;
        Get.reset();
        final auth = Get.put(AuthController());
        auth.token.value = 'tok';
        vc = Get.put(VehicleController());
        await vc.fetchMyVehicle();
        await vc.fetchGarage();
        wire.requests.removeRange(before, wire.requests.length);
        try {
          await body();
        } catch (_) {}
      });

  test('the start-up fetch fills the card record and the garage', () async {
    await withServer(wire, _route, () async {
      final auth = Get.put(AuthController());
      auth.token.value = 'tok';
      vc = Get.put(VehicleController());
      await vc.fetchMyVehicle();
      await vc.fetchGarage();
    });
    expect(vc.currentVehicle.value?.id, 'v1');
    expect(vc.currentVehicle.value?.manufacturingYear, 2019);
    expect(vc.garage.map((v) => v.id), ['v1', 'v2']);
  });

  test(
    'concurrent vehicle refreshes share a single request per endpoint',
    () async {
      await run(() async {
        await Future.wait([
          vc.fetchMyVehicle(),
          vc.fetchMyVehicle(),
          vc.fetchGarage(),
          vc.fetchGarage(),
        ]);
      });
      expect(wire.to('GET /driver/vehicle'), hasLength(1));
      expect(wire.to('GET /driver/vehicle/all'), hasLength(1));
    },
  );

  test('Edit PUTs only the changed fields to the car\'s own id', () async {
    await run(() async {
      final original = vc.currentVehicle.value!;
      await vc.editVehicle(
        original,
        vehicleEditChanges(
          original,
          model: original.model,
          plate: 'NEW-1',
          color: original.color,
        ),
      );
    });
    final put = wire.to('PUT /driver/vehicle/v1').single;
    expect(wire.bodyOf(put), {'plate_number': 'NEW-1'});
    expect(wire.to('POST /driver/vehicle'), isEmpty);
    // The card and garage are reloaded after the save.
    expect(wire.to('GET /driver/vehicle'), isNotEmpty);
    expect(wire.to('GET /driver/vehicle/all'), isNotEmpty);
  });

  test('an edit with nothing changed sends no request', () async {
    await run(() async {
      await vc.editVehicle(vc.currentVehicle.value!, const {});
    });
    expect(wire.requests.where((r) => r.method != 'GET'), isEmpty);
  });

  test('Add sends the year and the facts — never a class', () async {
    await run(() async {
      await vc.createVehicle(
        model: 'Kia Soul',
        plate: 'KIA-1',
        color: 'Red',
        manufacturingYear: 2018,
        facts: const VehicleFacts(
          bodyType: 'hatchback',
          seats: 4,
          wheelchairAccessible: false,
          powertrain: 'electric',
        ),
      );
    });
    final body = wire.bodyOf(wire.to('POST /driver/vehicle').single);
    expect(body['manufacturing_year'], 2018);
    expect(body['make'], 'Kia');
    expect(body['body_type'], 'hatchback');
    expect(body['vehicle_type'], 'hatchback');
    expect(body['seating_capacity'], 4);
    expect(body['wheelchair_accessible'], false);
    expect(body['powertrain'], 'electric');
    expect(body.containsKey('category'), isFalse);
  });

  test(
    'an older server that requires category gets the tag-rule category',
    () async {
      for (final entry in {
        const VehicleFacts(
          bodyType: 'sedan',
          seats: 4,
          wheelchairAccessible: false,
          powertrain: 'gas',
        ): 'standard',
        const VehicleFacts(
          bodyType: 'compact',
          seats: 4,
          wheelchairAccessible: false,
          powertrain: 'gas',
        ): 'economy',
        const VehicleFacts(
          bodyType: 'minivan',
          seats: 7,
          wheelchairAccessible: false,
          powertrain: 'gas',
        ): 'van',
        const VehicleFacts(
          bodyType: 'van',
          seats: 8,
          wheelchairAccessible: true,
          powertrain: 'gas',
        ): 'handicap',
      }.entries) {
        wire.requests.clear();
        await withServer(
          wire,
          (req) {
            if ('${req.method} ${req.url.path}' == 'POST /driver/vehicle') {
              final sent = wire.bodyOf(req);
              if (!sent.containsKey('category')) {
                return json({
                  'detail': [
                    {
                      'type': 'missing',
                      'loc': ['body', 'category'],
                      'msg': 'Field required',
                    },
                  ],
                }, 422);
              }
              return json({..._primary, 'id': 'v3'}, 201);
            }
            return _route(req);
          },
          () async {
            Get.reset();
            final auth = Get.put(AuthController());
            auth.token.value = 'tok';
            vc = Get.put(VehicleController());
            try {
              await vc.createVehicle(
                model: 'Car',
                plate: 'P-1',
                color: 'Red',
                manufacturingYear: 2020,
                facts: entry.key,
              );
            } catch (_) {}
          },
        );
        final posts = wire.to('POST /driver/vehicle');
        expect(posts, hasLength(2), reason: entry.key.bodyType);
        expect(
          wire.bodyOf(posts.last)['category'],
          entry.value,
          reason: entry.key.bodyType,
        );
        expect(vc.lastCreatedVehicleId.value, 'v3');
      }
    },
  );

  test('Make primary / activate / deactivate target the car by id', () async {
    // One run each: the success snackbar (no Overlay here) ends a run.
    await run(() => vc.makePrimary('v2'));
    await run(() => vc.activateVehicle(vehicleId: 'v2'));
    await run(() => vc.deactivateVehicle(vehicleId: 'v2'));
    expect(wire.to('POST /driver/vehicle/v2/make-primary'), hasLength(1));
    expect(wire.to('PATCH /driver/vehicle/v2/activate'), hasLength(1));
    expect(wire.to('PATCH /driver/vehicle/v2/deactivate'), hasLength(1));
    expect(wire.to('PATCH /driver/vehicle/activate'), isEmpty);
  });

  test('without an id, activate uses the car the app has on file', () async {
    await run(() async {
      Get.find<AuthController>().vehicleId.value = 'v1';
      await vc.activateVehicle();
    });
    expect(wire.to('PATCH /driver/vehicle/v1/activate'), hasLength(1));
  });
}
