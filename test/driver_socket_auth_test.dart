// The main-API sockets send the JWT as `Authorization: Bearer` AND keep the
// `?token=` query parameter: the header-reading API (PR #208) may not be
// deployed yet, and today's server reads only the query.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';

import 'support/device_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  installFakeSecureStorage();
  Get.testMode = true;

  final original = DriverSocketService.connector;

  tearDown(() {
    DriverSocketService.I.disconnect();
    DriverSocketService.connector = original;
    Get.delete<AuthController>(force: true);
  });

  test('wsAuthHeaders: a bearer header, nothing without a token', () {
    expect(ApiConstants.wsAuthHeaders('a.b.c'), {'Authorization': 'Bearer a.b.c'});
    expect(ApiConstants.wsAuthHeaders(''), isEmpty);
  });

  test('the ride chat URL still carries ?token= for older servers', () {
    expect(ApiConstants.rideChatWsUrl('r1', 'a.b.c'), endsWith('/ws/rides/r1?token=a.b.c'));
  });

  test('/ws/driver connects with the header and the query token', () async {
    resetDeviceState();
    Get.reset();
    final auth = Get.put(AuthController());
    await auth.ready;
    auth.userId.value = 'driver-1';
    auth.token.value = 'a.b.c';

    String? url;
    Map<String, dynamic>? sent;
    DriverSocketService.connector = (u, {Map<String, dynamic>? headers}) async {
      url = u;
      sent = headers;
      throw const SocketException('refused (test)');
    };
    DriverSocketService.I.ensureConnected();
    await pumpEventQueue(times: 20);

    expect(url, endsWith('/ws/driver/driver-1?token=a.b.c'));
    expect(sent, {'Authorization': 'Bearer a.b.c'});
  });

  test('/ws/driver uses the token\'s backend id when sign-in stored the email',
      () async {
    resetDeviceState();
    Get.reset();
    final auth = Get.put(AuthController());
    await auth.ready;
    String part(Object o) =>
        base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    final jwt = '${part({'alg': 'HS256'})}.'
        '${part({'sub': '6aa47142c7262052c00c3045', 'role': 'driver'})}.sig';
    auth.userId.value = 'mjunaidriaz575@gmail.com';
    auth.token.value = jwt;

    String? url;
    DriverSocketService.connector = (u, {Map<String, dynamic>? headers}) async {
      url = u;
      throw const SocketException('refused (test)');
    };
    DriverSocketService.I.ensureConnected();
    await pumpEventQueue(times: 20);

    expect(url, contains('/ws/driver/6aa47142c7262052c00c3045?token='));
    expect(url, isNot(contains('%40')));
  });
}
