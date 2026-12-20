// Device fingerprint: the pure signal helpers, extraction from (fake) plugin
// data on Android and iOS, the per-install id, failure/timeout behaviour, the
// request-merge helper, and that no value ever reaches a log.

import 'dart:async';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/device_fingerprint_service.dart';

import 'support/device_harness.dart';

class FakeSource implements DeviceSignalSource {
  FakeSource({
    this.device = const DeviceFacts.android(
        isPhysicalDevice: true, sdkInt: 34, manufacturer: 'samsung'),
    this.app = const AppFacts(version: '1.4.2', buildNumber: '57'),
    this.network = const [ConnectivityResult.wifi],
    this.compromised = false,
    this.mocked = false,
  });

  DeviceFacts device;
  AppFacts app;
  List<ConnectivityResult> network;
  bool? compromised;
  bool? mocked;

  Object? deviceError;
  Object? appError;
  Object? networkError;
  Object? compromisedError;
  Object? mockedError;
  Completer<DeviceFacts>? hang;

  @override
  Future<DeviceFacts> deviceFacts() async {
    if (hang != null) return hang!.future;
    if (deviceError != null) throw deviceError!;
    return device;
  }

  @override
  Future<AppFacts> appFacts() async {
    if (appError != null) throw appError!;
    return app;
  }

  @override
  Future<List<ConnectivityResult>> connectivity() async {
    if (networkError != null) throw networkError!;
    return network;
  }

  @override
  Future<bool?> rootedOrJailbroken() async {
    if (compromisedError != null) throw compromisedError!;
    return compromised;
  }

  @override
  Future<bool?> lastFixIsMocked() async {
    if (mockedError != null) throw mockedError!;
    return mocked;
  }
}

class MemoryInstallIdStore implements InstallIdStore {
  String? value;
  int writes = 0;
  int reads = 0;
  Object? writeError;
  Object? readError;

  @override
  Future<String?> read() async {
    reads++;
    if (readError != null) throw readError!;
    return value;
  }

  @override
  Future<void> write(String id) async {
    if (writeError != null) throw writeError!;
    writes++;
    value = id;
  }
}

DeviceFingerprintCollector collectorFor(FakeSource source,
        {MemoryInstallIdStore? store, Duration? timeout}) =>
    DeviceFingerprintCollector(
      source: source,
      installId: InstallIdProvider(store: store ?? MemoryInstallIdStore()),
      timeout: timeout ?? kFingerprintCollectTimeout,
    );

void main() {
  installFakeSecureStorage();

  group('manufacturerBucket', () {
    final cases = <String?, String>{
      'samsung': 'samsung',
      'Samsung': 'samsung',
      'SAMSUNG ': 'samsung',
      'Google': 'google',
      'Apple': 'apple',
      'Xiaomi': 'xiaomi',
      'Redmi': 'xiaomi',
      'POCO': 'xiaomi',
      'OnePlus': 'oneplus',
      'HUAWEI': 'huawei',
      'motorola': 'other',
      'HMD Global': 'other',
      '': 'other',
      '   ': 'other',
      null: 'other',
    };
    for (final c in cases.entries) {
      test('${c.key} -> ${c.value}', () {
        expect(manufacturerBucket(c.key), c.value);
      });
    }
  });

  group('iosMajorVersion', () {
    test('parses the major number', () {
      expect(iosMajorVersion('17.5.1'), 17);
      expect(iosMajorVersion('16'), 16);
      expect(iosMajorVersion(' 18.0'), 18);
    });
    test('null for anything else', () {
      expect(iosMajorVersion(null), isNull);
      expect(iosMajorVersion(''), isNull);
      expect(iosMajorVersion('beta'), isNull);
    });
  });

  group('vpnActive (connectivity_plus >= 6 returns a list)', () {
    test('vpn anywhere in the list counts', () {
      expect(vpnActive([ConnectivityResult.vpn]), isTrue);
      expect(vpnActive([ConnectivityResult.wifi, ConnectivityResult.vpn]), isTrue);
      expect(vpnActive([ConnectivityResult.vpn, ConnectivityResult.mobile]), isTrue);
    });
    test('no vpn: false', () {
      expect(vpnActive([ConnectivityResult.wifi]), isFalse);
      expect(vpnActive([ConnectivityResult.wifi, ConnectivityResult.mobile]), isFalse);
      expect(vpnActive([ConnectivityResult.none]), isFalse);
      expect(vpnActive(const <ConnectivityResult>[]), isFalse);
    });
  });

  group('vpnSignal (iOS cannot see a VPN through connectivity_plus)', () {
    test('Android: the list decides, true or false', () {
      expect(vpnSignal('android', [ConnectivityResult.wifi, ConnectivityResult.vpn]), true);
      expect(vpnSignal('android', [ConnectivityResult.wifi]), false);
      expect(vpnSignal('android', const <ConnectivityResult>[]), false);
    });
    test('iOS: sent only when a VPN was reported, never as a made-up false', () {
      expect(vpnSignal('ios', [ConnectivityResult.vpn]), true);
      expect(vpnSignal('ios', [ConnectivityResult.wifi]), isNull);
      expect(vpnSignal('ios', [ConnectivityResult.other]), isNull);
      expect(vpnSignal('ios', const <ConnectivityResult>[]), isNull);
    });
  });

  group('UUID v4', () {
    test('well formed, version and variant bits set', () {
      final id = generateUuidV4(Random(1));
      expect(isUuidV4(id), isTrue, reason: id);
      expect(id[14], '4');
      expect('89ab'.contains(id[19]), isTrue);
    });
    test('two ids differ', () {
      expect(generateUuidV4(), isNot(generateUuidV4()));
    });
    test('isUuidV4 rejects other shapes', () {
      expect(isUuidV4(null), isFalse);
      expect(isUuidV4(''), isFalse);
      expect(isUuidV4('0123456789abcdef0123456789abcdef'), isFalse);
      expect(isUuidV4('11111111-2222-1333-8444-555555555555'), isFalse); // v1
    });
  });

  group('DeviceFacts from the real plugin models (fake plugin data)', () {
    AndroidDeviceInfo android({
      required bool physical,
      String manufacturer = 'samsung',
      int sdk = 34,
    }) =>
        AndroidDeviceInfo.setMockInitialValues(
          version: AndroidBuildVersion.setMockInitialValues(
              codename: 'REL',
              incremental: 'x',
              previewSdkInt: 0,
              release: '14',
              sdkInt: sdk),
          board: 'b',
          bootloader: 'b',
          brand: 'b',
          device: 'd',
          display: 'd',
          fingerprint: 'SENTINEL-BUILD-FINGERPRINT',
          hardware: 'h',
          host: 'SENTINEL-HOST',
          id: 'SENTINEL-ANDROID-ID',
          manufacturer: manufacturer,
          model: 'SENTINEL-MODEL',
          product: 'p',
          name: 'SENTINEL-NAME',
          supported32BitAbis: const [],
          supported64BitAbis: const [],
          supportedAbis: const [],
          tags: 't',
          type: 't',
          isPhysicalDevice: physical,
          freeDiskSize: 1,
          totalDiskSize: 1,
          systemFeatures: const [],
          isLowRamDevice: false,
          physicalRamSize: 1,
          availableRamSize: 1,
        );

    IosDeviceInfo ios({required bool physical, String version = '17.5.1'}) =>
        IosDeviceInfo.setMockInitialValues(
          name: 'SENTINEL-DEVICE-NAME',
          systemName: 'iOS',
          systemVersion: version,
          model: 'iPhone',
          modelName: 'iPhone 15',
          localizedModel: 'iPhone',
          freeDiskSize: 1,
          totalDiskSize: 1,
          identifierForVendor: 'SENTINEL-IDFV',
          isPhysicalDevice: physical,
          isiOSAppOnMac: false,
          isiOSAppOnVision: false,
          physicalRamSize: 1,
          availableRamSize: 1,
          utsname: IosUtsname.setMockInitialValues(
              sysname: 's', nodename: 'n', release: 'r', version: 'v', machine: 'm'),
        );

    test('Android: only manufacturer, sdk and physical flag are read', () {
      final f = DeviceFacts.fromAndroidInfo(android(physical: true));
      expect(f.platform, 'android');
      expect(f.isPhysicalDevice, isTrue);
      expect(f.sdkInt, 34);
      expect(f.manufacturer, 'samsung');
    });

    test('iOS: only system version and physical flag are read', () {
      final f = DeviceFacts.fromIosInfo(ios(physical: false));
      expect(f.platform, 'ios');
      expect(f.isPhysicalDevice, isFalse);
      expect(f.iosSystemVersion, '17.5.1');
    });

    test('end to end: no hardware identifier or model ends up in the map', () async {
      Future<Map<String, Object>?> run(DeviceFacts facts) =>
          collectorFor(FakeSource(device: facts)).collect();

      for (final fp in [
        await run(DeviceFacts.fromAndroidInfo(android(physical: true))),
        await run(DeviceFacts.fromIosInfo(ios(physical: true))),
      ]) {
        final text = fp.toString();
        expect(text, isNot(contains('SENTINEL')));
        for (final forbidden in const [
          'android_id', 'idfv', 'identifier_for_vendor', 'advertising_id',
          'imei', 'serial', 'mac', 'model', 'device_name',
        ]) {
          expect(fp!.keys, isNot(contains(forbidden)));
        }
      }
    });
  });

  group('collector: Android', () {
    test('a physical Samsung with nothing wrong', () async {
      final fp = (await collectorFor(FakeSource()).collect())!;
      expect(fp.keys.toSet(), {
        'install_id', 'app_version', 'build_number', 'platform',
        'is_physical_device', 'is_emulator', 'manufacturer_bucket',
        'vpn_active', 'mock_location_enabled', 'sdk_version', 'is_rooted',
      });
      expect(fp['platform'], 'android');
      expect(fp['app_version'], '1.4.2');
      expect(fp['build_number'], '57');
      expect(fp['is_physical_device'], true);
      expect(fp['is_emulator'], false);
      expect(fp['manufacturer_bucket'], 'samsung');
      expect(fp['sdk_version'], 34);
      expect(fp['vpn_active'], false);
      expect(fp['mock_location_enabled'], false);
      expect(fp['is_rooted'], false);
      expect(isUuidV4(fp['install_id'] as String), isTrue);
      // iOS-only keys never appear on Android.
      expect(fp.containsKey('is_jailbroken'), isFalse);
      expect(fp.containsKey('ios_version_major'), isFalse);
    });

    test('emulator', () async {
      final fp = (await collectorFor(FakeSource(
        device: const DeviceFacts.android(
            isPhysicalDevice: false, sdkInt: 33, manufacturer: 'Google'),
      )).collect())!;
      expect(fp['is_emulator'], true);
      expect(fp['is_physical_device'], false);
      expect(fp['manufacturer_bucket'], 'google');
    });

    test('rooted + mock location + vpn', () async {
      final fp = (await collectorFor(FakeSource(
        compromised: true,
        mocked: true,
        network: [ConnectivityResult.wifi, ConnectivityResult.vpn],
      )).collect())!;
      expect(fp['is_rooted'], true);
      expect(fp['mock_location_enabled'], true);
      expect(fp['vpn_active'], true);
    });

    test('an unknown OEM is bucketed as other', () async {
      final fp = (await collectorFor(FakeSource(
        device: const DeviceFacts.android(
            isPhysicalDevice: true, sdkInt: 30, manufacturer: 'Fairphone'),
      )).collect())!;
      expect(fp['manufacturer_bucket'], 'other');
    });
  });

  group('collector: iOS', () {
    test('a physical iPhone', () async {
      final fp = (await collectorFor(FakeSource(
        device: const DeviceFacts.ios(
            isPhysicalDevice: true, systemVersion: '17.5.1'),
      )).collect())!;
      expect(fp.keys.toSet(), {
        'install_id', 'app_version', 'build_number', 'platform',
        'is_physical_device', 'is_emulator', 'manufacturer_bucket',
        'mock_location_enabled', 'ios_version_major', 'is_jailbroken',
        // no vpn_active: not knowable on iOS unless a VPN is reported
      });
      expect(fp['platform'], 'ios');
      expect(fp['manufacturer_bucket'], 'apple');
      expect(fp['ios_version_major'], 17);
      expect(fp['is_jailbroken'], false);
      // Android-only keys never appear on iOS.
      expect(fp.containsKey('sdk_version'), isFalse);
      expect(fp.containsKey('is_rooted'), isFalse);
    });

    test('a reported VPN is sent as true', () async {
      final fp = (await collectorFor(FakeSource(
        device: const DeviceFacts.ios(
            isPhysicalDevice: true, systemVersion: '17.5.1'),
        network: [ConnectivityResult.wifi, ConnectivityResult.vpn],
      )).collect())!;
      expect(fp['vpn_active'], true);
    });

    test('simulator, jailbroken, mocked', () async {
      final fp = (await collectorFor(FakeSource(
        device: const DeviceFacts.ios(
            isPhysicalDevice: false, systemVersion: '18.0'),
        compromised: true,
        mocked: true,
      )).collect())!;
      expect(fp['is_emulator'], true);
      expect(fp['is_jailbroken'], true);
      expect(fp['mock_location_enabled'], true);
      expect(fp['ios_version_major'], 18);
    });
  });

  group('unknown optional signals are omitted, not sent as false', () {
    test('null results', () async {
      final fp = (await collectorFor(
              FakeSource(compromised: null, mocked: null))
          .collect())!;
      expect(fp.containsKey('is_rooted'), isFalse);
      expect(fp.containsKey('mock_location_enabled'), isFalse);
      expect(fp['vpn_active'], false); // known
    });

    test('an optional read that throws is left out; the rest is still sent', () async {
      final fp = (await collectorFor(FakeSource()
            ..networkError = StateError('x')
            ..compromisedError = StateError('x')
            ..mockedError = StateError('x'))
          .collect())!;
      expect(fp.containsKey('vpn_active'), isFalse);
      expect(fp.containsKey('is_rooted'), isFalse);
      expect(fp.containsKey('mock_location_enabled'), isFalse);
      expect(fp['platform'], 'android');
      expect(isUuidV4(fp['install_id'] as String), isTrue);
    });
  });

  group('failure and timeout: nothing is sent', () {
    test('device facts fail', () async {
      expect(await collectorFor(FakeSource()..deviceError = StateError('x')).collect(),
          isNull);
    });

    test('app facts fail', () async {
      expect(await collectorFor(FakeSource()..appError = StateError('x')).collect(),
          isNull);
    });

    test('install id cannot be persisted', () async {
      final store = MemoryInstallIdStore()..writeError = StateError('keychain');
      expect(await collectorFor(FakeSource(), store: store).collect(), isNull);
    });

    test('a hung platform call times out and yields nothing (no partial map)', () async {
      final source = FakeSource()..hang = Completer<DeviceFacts>();
      final sw = Stopwatch()..start();
      final fp = await collectorFor(source, timeout: const Duration(milliseconds: 50))
          .collect();
      expect(fp, isNull);
      expect(sw.elapsedMilliseconds, lessThan(1000));
    });

    test('the default ceiling is 2 seconds', () {
      expect(kFingerprintCollectTimeout, const Duration(seconds: 2));
      expect(DeviceFingerprintCollector(source: FakeSource()).timeout,
          const Duration(seconds: 2));
    });
  });

  group('install id', () {
    test('generated once, stored once, then stable across collections', () async {
      final store = MemoryInstallIdStore();
      final collector = collectorFor(FakeSource(), store: store);
      final a = (await collector.collect())!['install_id'];
      final b = (await collector.collect())!['install_id'];
      expect(a, b);
      expect(store.writes, 1);
      expect(isUuidV4(store.value), isTrue);
      expect(store.value, a);
    });

    test('stable across a fresh collector reading the same store (a relaunch)', () async {
      final store = MemoryInstallIdStore();
      final first = (await collectorFor(FakeSource(), store: store).collect())!;
      final second = (await collectorFor(FakeSource(), store: store).collect())!;
      expect(second['install_id'], first['install_id']);
      expect(store.writes, 1);
    });

    test('a corrupt stored value is replaced by a fresh UUID v4', () async {
      final store = MemoryInstallIdStore()..value = 'not-a-uuid';
      final fp = (await collectorFor(FakeSource(), store: store).collect())!;
      expect(isUuidV4(fp['install_id'] as String), isTrue);
      expect(store.value, fp['install_id']);
    });

    test('an unreadable stored value is replaced, then stable', () async {
      final store = MemoryInstallIdStore()
        ..value = 'undecryptable'
        ..readError = StateError('BadPaddingException');
      final provider = InstallIdProvider(store: store);
      final first = await provider.getOrCreate();
      expect(isUuidV4(first), isTrue);
      expect(store.value, first);
      expect(await provider.getOrCreate(), first); // cached for the session
      store.readError = null;
      expect(await InstallIdProvider(store: store).getOrCreate(), first);
    });

    test('concurrent first collections still produce one id', () async {
      final store = MemoryInstallIdStore();
      final provider = InstallIdProvider(store: store);
      final ids = await Future.wait([
        provider.getOrCreate(),
        provider.getOrCreate(),
        provider.getOrCreate(),
      ]);
      expect(ids.toSet(), hasLength(1));
      expect(store.writes, 1);
    });

    test('two installs get different ids', () async {
      final a = (await collectorFor(FakeSource()).collect())!['install_id'];
      final b = (await collectorFor(FakeSource()).collect())!['install_id'];
      expect(a, isNot(b));
    });
  });

  group('SecureInstallIdStore (keychain channel faked)', () {
    setUp(() => fakeKeychain.clear());

    test('persists under riden_install_id and reads it back', () async {
      final store = SecureInstallIdStore();
      expect(await store.read(), isNull);
      final provider = InstallIdProvider(store: store);
      final id = await provider.getOrCreate();
      expect(fakeKeychain['riden_install_id'], id);
      expect(await InstallIdProvider(store: SecureInstallIdStore()).getOrCreate(), id);
    });

    test('is a different slot from the trusted-device id', () async {
      fakeKeychain['riden_device_id'] = 'abc123';
      final id = await InstallIdProvider(store: SecureInstallIdStore()).getOrCreate();
      expect(id, isNot('abc123'));
      expect(fakeKeychain['riden_device_id'], 'abc123');
    });
  });

  group('mergeDeviceFingerprint', () {
    final fp = <String, Object>{'platform': 'android', 'is_emulator': false};

    test('no fingerprint: the body is returned as is, key absent', () {
      final body = {'a': 1};
      final out = mergeDeviceFingerprint(body, null);
      expect(identical(out, body), isTrue);
      expect(out!.containsKey('device_fingerprint'), isFalse);
    });

    test('an empty fingerprint is treated as none (never an empty object)', () {
      final out = mergeDeviceFingerprint({'a': 1}, <String, Object>{});
      expect(out!.containsKey('device_fingerprint'), isFalse);
    });

    test('a null body stays null without a fingerprint', () {
      expect(mergeDeviceFingerprint(null, null), isNull);
    });

    test('with a fingerprint: added, original body untouched, value copied', () {
      final body = {'a': 1};
      final out = mergeDeviceFingerprint(body, fp)!;
      expect(out['a'], 1);
      expect(out['device_fingerprint'], fp);
      expect(body.containsKey('device_fingerprint'), isFalse);
      (out['device_fingerprint'] as Map)['x'] = 1;
      expect(fp.containsKey('x'), isFalse);
    });

    test('a null body gets a body holding just the fingerprint', () {
      expect(mergeDeviceFingerprint(null, fp), {'device_fingerprint': fp});
    });

    test('a key the caller already set is not overwritten', () {
      final body = {'device_fingerprint': 'caller'};
      expect(mergeDeviceFingerprint(body, fp)!['device_fingerprint'], 'caller');
    });
  });

  group('wantsDeviceFingerprint', () {
    test('exactly the calls that carry it', () {
      for (final p in const [
        '/auth/login', '/auth/social-login', '/otp/verify',
        '/auth/verify-device', '/auth/refresh', '/rides/create',
        '/stripe/pre-authorize',
      ]) {
        expect(wantsDeviceFingerprint(p), isTrue, reason: p);
      }
      expect(wantsDeviceFingerprint('auth/login'), isTrue);
      expect(wantsDeviceFingerprint('/rides/create?x=1'), isTrue);
    });

    test('nothing else', () {
      for (final p in const [
        '/auth/register', '/auth/logout', '/auth/forgot-password',
        '/otp/send', '/rides/create/extra', '/rides/estimate',
        '/stripe/payment-methods', '/users/me', '/',
      ]) {
        expect(wantsDeviceFingerprint(p), isFalse, reason: p);
      }
    });
  });

  group('logging: presence only, never a value', () {
    test('collection success and failure print nothing sensitive', () async {
      final printed = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => printed.add(message ?? '');
      addTearDown(() => debugPrint = originalDebugPrint);

      final store = MemoryInstallIdStore();
      final okSource = FakeSource(
        device: const DeviceFacts.android(
            isPhysicalDevice: true, sdkInt: 34, manufacturer: 'samsung'),
        app: const AppFacts(version: '9.8.7', buildNumber: '6543'),
        compromised: true,
        mocked: true,
      );
      await runZoned(
        () async {
          final fp = await collectorFor(okSource, store: store).collect();
          await collectorFor(FakeSource()..deviceError = StateError('SECRET-DETAIL'))
              .collect();
          // Prove the capture really sees output from this code path.
          expect(fp, isNotNull);
        },
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => printed.add(line),
        ),
      );

      final log = printed.join('\n');
      expect(log, isNotEmpty);
      expect(log, contains('[device-fingerprint]'));
      for (final secret in [
        store.value!, 'samsung', '9.8.7', '6543', 'SECRET-DETAIL',
        'install_id', 'is_rooted', 'true', 'false',
      ]) {
        expect(log, isNot(contains(secret)), reason: 'log leaked "$secret"');
      }
    });
  });
}
