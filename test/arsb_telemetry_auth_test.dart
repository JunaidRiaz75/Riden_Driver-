import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';

String jwt({int? exp}) {
  String part(Map<String, Object?> m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': 'driver-1', 'exp': ?exp})}.sig';
}

int inSeconds(int s) => DateTime.now().toUtc().add(Duration(seconds: s)).millisecondsSinceEpoch ~/ 1000;

void main() {
  tearDown(() async {
    ArsbTelemetryService.tokenProvider = null;
    ArsbTelemetryService.connector = null;
    await ArsbTelemetryService.I.stop();
  });

  group('telemetryUrl', () {
    test('carries only the ride id — never the token', () {
      final url = telemetryUrl('wss://arsb.example/ws/telemetry', '66ab12');
      expect(url, 'wss://arsb.example/ws/telemetry?ride_id=66ab12');
      expect(url.contains('token'), isFalse);
    });

    test('encodes the ride id', () {
      expect(telemetryUrl('wss://h/ws', 'a b&c'), 'wss://h/ws?ride_id=a+b%26c');
    });
  });

  group('connect arguments', () {
    test('send the access token as a Bearer header and keep it out of the URL', () async {
      ArsbTelemetryService.tokenProvider = () async => 'header.payload.sig';
      final args = await ArsbTelemetryService.I.connectArgs('r1');
      expect(args.headers, {'Authorization': 'Bearer header.payload.sig'});
      expect(args.url.contains('header.payload.sig'), isFalse);
      expect(args.url.endsWith('?ride_id=r1'), isTrue);
    });

    test('no token (signed out) sends no Authorization header', () async {
      ArsbTelemetryService.tokenProvider = () async => '';
      expect((await ArsbTelemetryService.I.connectArgs('r1')).headers, isNull);
    });

    test('the connect attempt passes those arguments to the socket factory', () async {
      ArsbTelemetryService.tokenProvider = () async => 'a.b.c';
      String? seenUrl;
      Map<String, dynamic>? seenHeaders;
      ArsbTelemetryService.connector = (url, {headers}) async {
        seenUrl = url;
        seenHeaders = headers;
        throw const SocketException('refused'); // an upgrade the server refused; the service retries quietly
      };
      await ArsbTelemetryService.I.debugConnect('r42', 'driver-1');
      expect(seenUrl, endsWith('?ride_id=r42'));
      expect(seenHeaders, {'Authorization': 'Bearer a.b.c'});
    });
  });

  group('jwtExpiresWithin', () {
    const window = Duration(minutes: 2);

    test('a token valid well past the window is fine', () {
      expect(jwtExpiresWithin(jwt(exp: inSeconds(3600)), window), isFalse);
    });

    test('a token about to expire needs a refresh', () {
      expect(jwtExpiresWithin(jwt(exp: inSeconds(60)), window), isTrue);
    });

    test('an expired token needs a refresh', () {
      expect(jwtExpiresWithin(jwt(exp: inSeconds(-30)), window), isTrue);
    });

    test('unreadable tokens are treated as needing a refresh', () {
      expect(jwtExpiresWithin('not-a-jwt', window), isTrue);
      expect(jwtExpiresWithin('a.b', window), isTrue);
      expect(jwtExpiresWithin('a.!!!.c', window), isTrue);
      expect(jwtExpiresWithin(jwt(), window), isTrue); // no exp claim
    });

    test('uses the supplied clock', () {
      final exp = inSeconds(600);
      final now = DateTime.now().toUtc().add(const Duration(minutes: 9));
      expect(jwtExpiresWithin(jwt(exp: exp), window, now: now), isTrue);
    });
  });
}
