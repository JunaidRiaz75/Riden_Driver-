// support_phone / emergency_number from GET /config/client-flags?market_id=
// (gaps contract, Driver app 3): parsing, the market query, and the
// emergency number the SOS dials (server first, per-country table after).

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/client_config.dart';
import 'package:riden_driver_app/utils/emergency_number.dart';

import 'support/device_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final svc = ClientConfigService.I;

  setUp(svc.resetForTests);
  tearDown(() {
    svc.resetForTests();
    EmergencyNumber.detector = EmergencyNumber.detect;
  });

  group('ClientConfig.parse', () {
    test('reads both numbers', () {
      final c = ClientConfig.parse({
        'support_phone': '+16045550100',
        'emergency_number': '911',
      });
      expect(c.supportPhone, '+16045550100');
      expect(c.emergencyNumber, '911');
    });

    test('absent, empty, or not a number: empty', () {
      expect(ClientConfig.parse({}).supportPhone, '');
      expect(ClientConfig.parse({'support_phone': ''}).supportPhone, '');
      expect(ClientConfig.parse({'support_phone': 5}).supportPhone, '');
      expect(
        ClientConfig.parse({'support_phone': 'call us'}).supportPhone,
        '',
      );
      expect(ClientConfig.parse({'emergency_number': '9'}).emergencyNumber, '');
      expect(
        ClientConfig.parse({'emergency_number': '911; rm'}).emergencyNumber,
        '',
      );
      expect(ClientConfig.empty.supportPhone, '');
    });

    test('formatting is dropped', () {
      expect(
        ClientConfig.parse({'support_phone': '+1 (604) 555-0100'}).supportPhone,
        '+16045550100',
      );
    });
  });

  group('the market query', () {
    test('?market_id= is sent when the driver has a market, else no query',
        () async {
      final wire = Wire();
      Future<void> read(String market) async {
        svc.resetForTests();
        ClientConfigService.marketId = () => market;
        await withServer(
          wire,
          (r) => json({'support_phone': '+16045550100'}),
          () => svc.refresh(),
        );
      }

      await read('mkt-van');
      await read('');
      final urls = wire.requests.map((r) => r.url).toList();
      expect(urls, hasLength(2));
      expect(urls[0].path, endsWith('/config/client-flags'));
      expect(urls[0].queryParameters, {'market_id': 'mkt-van'});
      expect(urls[1].queryParameters, isEmpty);
    });

    test('a different market is not served from the cache', () async {
      var market = 'a';
      var reads = 0;
      ClientConfigService.marketId = () => market;
      ClientConfigService.fetcher = () async {
        reads++;
        return {'support_phone': market == 'a' ? '+11111111' : '+22222222'};
      };
      expect((await svc.refresh())!.supportPhone, '+11111111');
      await svc.refresh();
      expect(reads, 1);
      market = 'b';
      expect((await svc.refresh())!.supportPhone, '+22222222');
      expect(reads, 2);
    });
  });

  group('EmergencyNumber.resolve', () {
    setUp(() => EmergencyNumber.detector = () async => '999');

    test('the server number wins', () async {
      ClientConfigService.fetcher = () async => {'emergency_number': '911'};
      expect(await EmergencyNumber.resolve(), '911');
    });

    test('empty from the server: the per-country table', () async {
      ClientConfigService.fetcher = () async => {'emergency_number': ''};
      expect(await EmergencyNumber.resolve(), '999');
    });

    test('older API (no key) or a failure: the per-country table', () async {
      ClientConfigService.fetcher = () async => {'routing_base_url': 'x'};
      expect(await EmergencyNumber.resolve(), '999');
      svc.resetForTests();
      ClientConfigService.fetcher = () async => throw StateError('down');
      expect(await EmergencyNumber.resolve(), '999');
    });

    test('a slow server never holds the number up', () async {
      ClientConfigService.fetcher = () =>
          Future.delayed(const Duration(seconds: 3), () => {'emergency_number': '911'});
      expect(
        await EmergencyNumber.resolve(serverWait: const Duration(milliseconds: 50)),
        '999',
      );
    });
  });
}
