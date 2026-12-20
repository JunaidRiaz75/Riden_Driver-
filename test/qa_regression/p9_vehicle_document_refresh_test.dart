// P9-04 regression: uploadVehicleDocument must refresh the token on 401 and
// retry once, like uploadDocument. Harness from the QA repro
// (qa-bug-hunt/repros/P9__vehicle_uploads_test.dart).
import 'dart:io';

import 'package:flutter/widgets.dart' show MediaQueryData, Size;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/utils/session_secrets.dart';

import '../support/device_harness.dart';

// A JPEG header is enough for the server's magic-byte check.
final _jpeg = [0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10, 0x4A, 0x46, 0x49, 0x46, 0, 1];

void main() {
  installFakeSecureStorage();
  Get.testMode = true;
  late Wire wire;

  setUp(() {
    ScreenUtil.configure(
      data: const MediaQueryData(size: Size(390, 844)),
      designSize: const Size(390, 844),
      splitScreenMode: false,
      minTextAdapt: false,
    );
    resetDeviceState();
    Get.reset();
    wire = Wire();
  });

  test('P9-04 vehicle document upload refreshes the token on 401 like uploadDocument', () async {
    await SessionSecrets.write(SessionSecrets.refreshToken, 'r-1');
    final dir = Directory.systemTemp.createTempSync('p9');
    final f = File('${dir.path}/ins.jpg')..writeAsBytesSync(_jpeg);
    var uploads = 0;
    http.Response route(http.Request req) {
      final line = '${req.method} ${req.url.path}';
      if (line == 'POST /auth/refresh') return json({'access_token': 'fresh'});
      if (req.method == 'POST' && req.url.path.contains('/documents/')) {
        uploads++;
        return req.headers['Authorization'] == 'Bearer fresh'
            ? json({'ok': true}, 201)
            : json({'detail': 'Could not validate credentials'}, 401);
      }
      if (req.method == 'GET') return json([]);
      return json({});
    }

    var ok = false;
    await withServer(wire, route, () async {
      final auth = Get.put(AuthController());
      await auth.ready;
      auth.token.value = 'tok';
      wire.requests.clear();
      try {
        ok = await auth.uploadVehicleDocument('v1', 'insurance', f);
      } catch (_) {}
    });
    expect(wire.to('POST /auth/refresh'), isNotEmpty, reason: 'no refresh attempted');
    expect(uploads, 2);
    expect(ok, isTrue);
  });
}
