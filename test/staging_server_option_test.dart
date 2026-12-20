// The server is chosen at build time (RIDEN_API_HOST); the default build talks
// to production, derives every URL from that host, and shows no staging banner.
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Config/constants.dart';

void main() {
  test('default build: production host, /auth base, no staging flag', () {
    expect(ApiConstants.apiHost,
        'https://driver-passenger-api-900179683499.northamerica-northeast1.run.app');
    expect(ApiConstants.baseUrl, '${ApiConstants.apiHost}/auth');
    expect(ApiConstants.isNonProduction, isFalse);
  });

  test('default build keeps the ARSB supervisor addresses', () {
    expect(ApiConstants.arsbTelemetryWs, startsWith('wss://arsb-m01-'));
    expect(ApiConstants.arsbM02CheckinWs, startsWith('wss://arsb-m02-'));
  });

  test('the driver socket is derived from the same host', () {
    final ws = ApiConstants.driverWsUrl('d1', 't');
    expect(ws, startsWith('wss://driver-passenger-api-900179683499'));
    expect(ws, contains('/ws/driver/d1'));
  });

  test('a trailing slash in the server address is dropped', () {
    const h = 'https://driver-passenger-api-900179683499.northamerica-northeast1.run.app';
    expect(ApiConstants.normaliseApiHost('$h/'), h);
    expect(ApiConstants.normaliseApiHost('$h///'), h);
    expect(ApiConstants.normaliseApiHost(' $h/ '), h);
    expect(ApiConstants.normaliseApiHost(h), h);
  });

  test('no doubled slash anywhere after the scheme', () {
    final urls = [
      ApiConstants.baseUrl,
      ApiConstants.loginEndpoint,
      ApiConstants.refreshTokenEndpoint,
      ApiConstants.driverWsUrl('d1', 't'),
    ];
    for (final u in urls) {
      expect(u.replaceFirst(RegExp(r'^[a-z]+://'), ''), isNot(contains('//')),
          reason: u);
    }
  });
}
