import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/utils/backend_id.dart';

String _jwt(Map<String, dynamic> claims) {
  String part(Object o) => base64Url.encode(utf8.encode(json.encode(o))).replaceAll('=', '');
  return '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part(claims)}.sig';
}

void main() {
  const realId = '6aa47142c7262052c00c3045';
  final token = _jwt({'sub': realId, 'role': 'driver', 'type': 'access'});

  test('the email placeholder from a password sign-in becomes the backend id', () {
    expect(backendDriverId(storedId: 'mjunaidriaz575@gmail.com', token: token), realId);
  });

  test('a Firebase uid placeholder (Google / phone sign-in) becomes the backend id', () {
    expect(backendDriverId(storedId: 'w6jyGsxEPdROdrrHHRBdJ75nJy23', token: token), realId);
  });

  test('a stored backend id is kept', () {
    expect(backendDriverId(storedId: '64f000000000000000000001', token: token),
        '64f000000000000000000001');
  });

  test('no usable token leaves the stored id alone', () {
    expect(backendDriverId(storedId: 'someone@x.com', token: 'not-a-jwt'), 'someone@x.com');
    expect(backendDriverId(storedId: 'someone@x.com', token: _jwt({'sub': 'firebase-uid'})),
        'someone@x.com');
  });

  test('isBackendId', () {
    expect(isBackendId(realId), isTrue);
    expect(isBackendId('driver-1'), isFalse);
    expect(isBackendId(''), isFalse);
    expect(isBackendId(null), isFalse);
  });
}
