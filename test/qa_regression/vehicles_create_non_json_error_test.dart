import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/vehicle_controller.dart';
import 'package:riden_driver_app/models/vehicle_facts.dart';
import '../support/device_harness.dart';

void main() {
  installFakeSecureStorage();
  Get.testMode = true;
  test('a 503 with a plain-text body is reported as a server error, not "Connection error: FormatException"', () async {
    resetDeviceState();
    Get.reset();
    final wire = Wire();
    final logs = <String>[];
    await runZoned(() => withServer(wire, (req) {
          if ('${req.method} ${req.url.path}' == 'POST /driver/vehicle') {
            return http.Response('upstream connect error or disconnect/reset before headers', 503);
          }
          return json({}, 404);
        }, () async {
          final auth = Get.put(AuthController());
          auth.token.value = 'tok';
          final vc = Get.put(VehicleController());
          try {
            await vc.createVehicle(model: 'Kia Soul', plate: 'KIA-1', color: 'Red',
                manufacturingYear: 2018,
                facts: const VehicleFacts(bodyType: 'hatchback', seats: 4,
                    wheelchairAccessible: false, powertrain: 'gas'));
          } catch (_) {}
        }), zoneSpecification: ZoneSpecification(print: (s, p, z, line) => logs.add(line)));
    expect(logs.where((l) => l.contains('Update Vehicle Exception: FormatException')), isEmpty,
        reason: logs.join('\n'));
  });
}
