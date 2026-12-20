// Phase K Item 9 (F3): routing_base_url + the forced-update gate from
// GET /config/client-flags. The gate never blocks when the flags are missing
// or unreachable; routing falls back to the compiled public OSRM server.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/map/map_types.dart' show LatLng;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:riden_driver_app/services/app_update_gate.dart';
import 'package:riden_driver_app/services/client_config.dart';
import 'package:riden_driver_app/services/smart_routing.dart';
import 'package:riden_driver_app/utils/app_version.dart';
import 'package:riden_driver_app/widgets/app_update_gate_layer.dart';

PackageInfo _info(String version, {String? installerStore}) => PackageInfo(
      appName: 'Riden Driver',
      packageName: 'com.riden.driver',
      version: version,
      buildNumber: '1',
      installerStore: installerStore,
    );

Map<String, Object?> _body({Map<String, String>? min, Map<String, String>? latest, String? base}) => {
      'trip_issues_enabled': true,
      'routing_base_url': ?base,
      'min_supported_versions': ?min,
      'latest_versions': ?latest,
    };

AppUpdateGate _gate(
        {String version = '1.0.4',
        String? key = 'driver_ios',
        List<Uri>? opened,
        String? installerStore}) =>
    AppUpdateGate(
      packageInfo: () async => _info(version, installerStore: installerStore),
      platformKey: () => key,
      launcher: (u) async {
        opened?.add(u);
        return true;
      },
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final svc = ClientConfigService.I;

  setUp(svc.resetForTests);
  tearDown(svc.resetForTests);

  group('AppVersion', () {
    test('parse and compare', () {
      expect(AppVersion.parse('1.0.4+12'), [1, 0, 4]);
      expect(AppVersion.parse('v1'), isNull);
      expect(AppVersion.parse('1.2.3.4.5'), isNull);
      expect(AppVersion.compare('1.0.10', '1.0.4'), 1);
      expect(AppVersion.compare('1.2', '1.2.0'), 0);
      expect(AppVersion.isOlder('1.0.3', '1.0.4'), isTrue);
      expect(AppVersion.isOlder('1.0.3', null), isFalse);
      expect(AppVersion.isOlder('dev', '9.0.0'), isFalse);
    });
  });

  group('ClientConfig.parse', () {
    test('an older server: no routing base, no versions', () {
      final c = ClientConfig.parse({'trip_issues_enabled': true});
      expect(c.routingBaseUrl, isNull);
      expect(c.minSupportedVersions, isEmpty);
      expect(c.latestVersions, isEmpty);
      expect(c.driverAndroidApkUrl, isNull);
      expect(ClientConfig.parse('nope').routingBaseUrl, isNull);
    });

    test('valid values; malformed ones dropped', () {
      final c = ClientConfig.parse({
        'routing_base_url': 'https://osrm.riden.example/osrm/',
        'min_supported_versions': {'driver_ios': '1.0.4', 'driver_android': 'x', 'web': '1'},
        'latest_versions': ['1.0'],
      });
      expect(c.routingBaseUrl, 'https://osrm.riden.example/osrm');
      expect(c.minSupportedVersions, {'driver_ios': '1.0.4'});
      expect(c.latestVersions, isEmpty);
      expect(
        ClientConfig.parse({
          'driver_android_apk_url': 'https://downloads.riden.example/driver.apk',
        }).driverAndroidApkUrl,
        'https://downloads.riden.example/driver.apk',
      );
      for (final url in <Object?>[
        'http://downloads.riden.example/driver.apk',
        'javascript:alert(1)',
        'https://user@downloads.riden.example/driver.apk',
      ]) {
        expect(
          ClientConfig.parse({'driver_android_apk_url': url}).driverAndroidApkUrl,
          isNull,
        );
      }
      for (final v in <Object?>['osrm.example', 'ftp://x', 'https://x/?a=1', 42, '']) {
        expect(ClientConfig.normalizeRoutingBase(v), isNull, reason: '$v');
      }
    });
  });

  group('routing base', () {
    test('before any answer: the public OSRM server', () {
      expect(svc.routingBase, 'https://router.project-osrm.org');
      expect(OsrmRouteQuery.base, 'https://router.project-osrm.org/route/v1/driving/');
    });

    test('server value used by every OSRM request; a later failure keeps it', () async {
      ClientConfigService.fetcher = () async => _body(base: 'https://osrm.riden.example/');
      await svc.refresh();
      expect(svc.osrmDrivingPrefix, 'https://osrm.riden.example/route/v1/driving/');
      final u = OsrmRouteQuery.build(
          origin: const LatLng(49.28, -123.12), destination: const LatLng(49.29, -123.11));
      expect(u.toString(), startsWith('https://osrm.riden.example/route/v1/driving/'));

      var now = DateTime.now().add(const Duration(minutes: 6));
      ClientConfigService.clock = () => now;
      ClientConfigService.fetcher = () async => throw StateError('offline');
      await svc.refresh();
      expect(svc.routingBase, 'https://osrm.riden.example');

      now = now.add(const Duration(minutes: 6));
      ClientConfigService.fetcher = () async => _body();
      await svc.refresh();
      expect(svc.routingBase, ClientConfigService.defaultRoutingBase);
    });
  });

  group('UpdateGateDecider', () {
    UpdateGateState d(String? v, ClientConfig? c, {String? key = 'driver_ios'}) =>
        UpdateGateDecider.decide(config: c, platformKey: key, currentVersion: v);

    test('no config / no key / unparsable: none', () {
      final c = ClientConfig.parse(_body(min: {'driver_ios': '9.0.0'}));
      expect(d('1.0.0', null), UpdateGateState.none);
      expect(d('1.0.0', ClientConfig.empty), UpdateGateState.none);
      expect(d('1.0.0', c, key: null), UpdateGateState.none);
      expect(d(null, c), UpdateGateState.none);
      expect(d('dev', c), UpdateGateState.none);
    });

    test('below min: required; below latest: available; else none', () {
      final c = ClientConfig.parse(
          _body(min: {'driver_ios': '1.0.4'}, latest: {'driver_ios': '1.2.0'}));
      expect(d('1.0.3', c), UpdateGateState.required);
      expect(d('1.0.4', c), UpdateGateState.available);
      expect(d('1.2.0', c), UpdateGateState.none);
      expect(d('1.0.3', c, key: 'driver_android'), UpdateGateState.none);
    });

    test('platform keys and store links', () {
      expect(UpdateGateDecider.platformKey(isWeb: false, platform: TargetPlatform.iOS),
          'driver_ios');
      expect(UpdateGateDecider.platformKey(isWeb: false, platform: TargetPlatform.android),
          'driver_android');
      expect(UpdateGateDecider.platformKey(isWeb: true, platform: TargetPlatform.iOS), isNull);
      // A copy downloaded from riden.ca (any installer but Play, or none)
      // updates from riden.ca; only a Play install goes to Play.
      expect(AppStoreLinks.storeUrl(platformKey: 'driver_android', packageName: 'com.x'),
          AppStoreLinks.androidDirectDownloadUrl);
      expect(
          AppStoreLinks.storeUrl(
              platformKey: 'driver_android',
              packageName: 'com.x',
              installerStore: 'com.google.android.packageinstaller'),
          'https://riden.ca/driver-app');
      expect(
          AppStoreLinks.storeUrl(
              platformKey: 'driver_android',
              packageName: 'com.x',
              installerStore: 'com.android.vending'),
          'https://play.google.com/store/apps/details?id=com.x');
      expect(
        AppStoreLinks.storeUrl(
          platformKey: 'driver_android',
          packageName: 'com.x',
          androidApkUrl: 'https://downloads.riden.example/driver.apk',
        ),
        'https://downloads.riden.example/driver.apk',
      );
      expect(AppStoreLinks.storeUrl(platformKey: 'driver_ios', packageName: 'com.x'),
          AppStoreLinks.iosAppStoreSearchFallbackUrl);
      expect(
          AppStoreLinks.storeUrl(
              platformKey: 'driver_ios', packageName: 'com.x', iosAppStoreId: '123'),
          'https://apps.apple.com/app/id123');
    });
  });

  group('AppUpdateGate', () {
    test('unreachable flags never block', () async {
      ClientConfigService.fetcher = () async => throw StateError('offline');
      final g = _gate(version: '0.0.1');
      await g.check();
      expect(g.state, UpdateGateState.none);
      expect(g.blocking, isFalse);
    });

    test('required, then lifted when ops lowers the minimum', () async {
      ClientConfigService.fetcher = () async => _body(min: {'driver_ios': '2.0.0'});
      final g = _gate();
      await g.check();
      expect(g.blocking, isTrue);
      expect(await g.didPopRoute(), isTrue); // Android back swallowed

      var now = DateTime.now().add(const Duration(minutes: 6));
      ClientConfigService.clock = () => now;
      ClientConfigService.fetcher = () async => _body();
      await g.check();
      expect(g.state, UpdateGateState.none);
      expect(await g.didPopRoute(), isFalse);
    });

    test('banner dismissal holds until a newer latest arrives', () async {
      ClientConfigService.fetcher = () async => _body(latest: {'driver_ios': '1.1.0'});
      final g = _gate();
      await g.check();
      expect(g.showBanner, isTrue);
      g.dismissBanner();
      expect(g.showBanner, isFalse);

      var now = DateTime.now().add(const Duration(minutes: 6));
      ClientConfigService.clock = () => now;
      ClientConfigService.fetcher = () async => _body(latest: {'driver_ios': '1.2.0'});
      await g.check();
      expect(g.showBanner, isTrue);
    });

    test('Android update opens the configured private APK URL', () async {
      ClientConfigService.fetcher = () async => {
            ..._body(min: {'driver_android': '2.0.0'}),
            'driver_android_apk_url':
                'https://downloads.riden.example/driver.apk',
          };
      final opened = <Uri>[];
      final g = _gate(key: 'driver_android', opened: opened, installerStore: 'com.android.vending');
      await g.check();
      await g.openStore();
      expect(opened.single.toString(), 'https://downloads.riden.example/driver.apk');
    });

    test('a copy downloaded from riden.ca updates from riden.ca', () async {
      ClientConfigService.fetcher = () async => _body(min: {'driver_android': '2.0.0'});
      final opened = <Uri>[];
      final g = _gate(
          key: 'driver_android', opened: opened, installerStore: 'com.google.android.packageinstaller');
      await g.check();
      await g.openStore();
      expect(opened.single.toString(), 'https://riden.ca/driver-app');
    });
  });

  group('AppUpdateGateLayer', () {
    Future<void> pump(WidgetTester tester, AppUpdateGate g) => tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => AppUpdateGateLayer(gate: g, child: child!),
            home: const Scaffold(body: Center(child: Text('home'))),
          ),
        );

    testWidgets('required: blocking screen', (tester) async {
      ClientConfigService.fetcher = () async => _body(min: {'driver_ios': '2.0.0'});
      final opened = <Uri>[];
      final g = _gate(opened: opened);
      await tester.runAsync(g.check);
      await pump(tester, g);
      expect(find.text('Update required'), findsOneWidget);
      expect(find.byType(UpdateAvailableBanner), findsNothing);
      await tester.tap(find.text('Update now'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      expect(opened, hasLength(1));
    });

    testWidgets('available: dismissible banner', (tester) async {
      ClientConfigService.fetcher = () async => _body(latest: {'driver_ios': '1.5.0'});
      final g = _gate();
      await tester.runAsync(g.check);
      await pump(tester, g);
      expect(find.text('home'), findsOneWidget);
      expect(find.byType(UpdateAvailableBanner), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      expect(find.byType(UpdateAvailableBanner), findsNothing);
    });

    testWidgets('no flags: nothing', (tester) async {
      ClientConfigService.fetcher = () async => _body();
      final g = _gate(version: '0.0.1');
      await tester.runAsync(g.check);
      await pump(tester, g);
      expect(find.text('Update required'), findsNothing);
      expect(find.byType(UpdateAvailableBanner), findsNothing);
    });
  });
}
