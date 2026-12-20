// Privacy-gated device signals ("device fingerprint") for the server-side
// account-takeover / fraud guard. See docs/PHASE_H_DEVICE_FINGERPRINT.md in the
// API repo for what is collected and why.
//
// NOTHING in this file runs unless DeviceController has been told by the server
// (GET /config/client-flags -> behavioral_analytics_enabled) that collection is
// on. It collects only coarse, non-identifying device facts plus one random
// per-install id. It deliberately NEVER reads a hardware or advertising
// identifier: no Android ID, no iOS identifierForVendor, no IDFA/GAID, no IMEI,
// no serial, no MAC. (device_info_plus's iOS/Android models carry
// identifierForVendor / id; those fields are never touched here.)
//
// The pure functions at the top (bucketing, version parsing, VPN detection,
// UUID, fingerprint assembly, request merge) are unit-tested directly; the
// platform plugins sit behind [DeviceSignalSource] / [InstallIdStore] so the
// collector can be tested with fakes.

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:safe_device/safe_device.dart';
import 'package:safe_device/safe_device_config.dart';

/// Key under which the fingerprint rides in a JSON request body.
const String kDeviceFingerprintKey = 'device_fingerprint';

/// Hard ceiling for one collection. Past it nothing is sent (never a partial
/// or late value) and the request that wanted it goes out without.
const Duration kFingerprintCollectTimeout = Duration(seconds: 2);

/// Request paths (relative to the API base, no query) whose JSON body carries
/// the fingerprint: sign-in family, token refresh, booking and payment hold.
/// Anything else never gets it.
const Set<String> kFingerprintedPaths = {
  '/auth/login',
  '/auth/social-login',
  '/otp/verify',
  '/auth/verify-device',
  '/auth/refresh',
  '/rides/create',
  '/stripe/pre-authorize',
};

/// Whether a request to [path] should carry the fingerprint (when one exists).
bool wantsDeviceFingerprint(String path) {
  var p = path;
  final q = p.indexOf('?');
  if (q >= 0) p = p.substring(0, q);
  if (!p.startsWith('/')) p = '/$p';
  return kFingerprintedPaths.contains(p);
}

// ── pure signal helpers ────────────────────────────────────────────────

/// Coarse OEM bucket. Deliberately few buckets: enough for "is this a
/// plausible device for this OS", too coarse to single a phone out.
String manufacturerBucket(String? manufacturer) {
  final m = (manufacturer ?? '').trim().toLowerCase();
  if (m.isEmpty) return 'other';
  if (m.contains('samsung')) return 'samsung';
  if (m.contains('google')) return 'google';
  if (m.contains('apple')) return 'apple';
  if (m.contains('xiaomi') || m == 'redmi' || m == 'poco') return 'xiaomi';
  if (m.contains('oneplus')) return 'oneplus';
  if (m.contains('huawei')) return 'huawei';
  return 'other';
}

/// "17.5.1" -> 17. Null when it does not start with a number.
int? iosMajorVersion(String? systemVersion) {
  final m = RegExp(r'^\s*(\d+)').firstMatch(systemVersion ?? '');
  return m == null ? null : int.tryParse(m.group(1)!);
}

/// connectivity_plus >= 6 reports a LIST of active transports (wifi + vpn is
/// normal), so the VPN test is `contains`, not `==`.
bool vpnActive(Iterable<ConnectivityResult> results) =>
    results.contains(ConnectivityResult.vpn);

/// The `vpn_active` value to send, or null (omit the key) when it cannot be
/// known. connectivity_plus reports a VPN only on Android; on iOS a VPN shows
/// up as `other` and `vpn` is never returned, so "no vpn in the list" would be
/// a made-up `false` there. iOS therefore sends the key only when a VPN was
/// actually reported.
bool? vpnSignal(String platform, Iterable<ConnectivityResult> results) {
  final active = vpnActive(results);
  if (platform == 'android') return active;
  return active ? true : null;
}

/// RFC 4122 version-4 UUID from a CSPRNG (or an injected [random] in tests).
String generateUuidV4([Random? random]) {
  final r = random ?? Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String h(int from, int to) => b
      .sublist(from, to)
      .map((x) => x.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${h(0, 4)}-${h(4, 6)}-${h(6, 8)}-${h(8, 10)}-${h(10, 16)}';
}

final RegExp _uuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

/// True for a well-formed lowercase UUID v4.
bool isUuidV4(String? value) => value != null && _uuidV4.hasMatch(value);

/// What device_info_plus tells us. Nothing identifying is carried: no
/// identifierForVendor, no Android `id`/`fingerprint`/`host`/`name`.
class DeviceFacts {
  const DeviceFacts._({
    required this.platform,
    required this.isPhysicalDevice,
    this.sdkInt,
    this.manufacturer,
    this.iosSystemVersion,
  });

  const DeviceFacts.android({
    required bool isPhysicalDevice,
    int? sdkInt,
    String? manufacturer,
  }) : this._(
          platform: 'android',
          isPhysicalDevice: isPhysicalDevice,
          sdkInt: sdkInt,
          manufacturer: manufacturer,
        );

  const DeviceFacts.ios({
    required bool isPhysicalDevice,
    String? systemVersion,
  }) : this._(
          platform: 'ios',
          isPhysicalDevice: isPhysicalDevice,
          iosSystemVersion: systemVersion,
        );

  /// Reads exactly the four fields we need from the plugin's model.
  factory DeviceFacts.fromAndroidInfo(AndroidDeviceInfo info) =>
      DeviceFacts.android(
        isPhysicalDevice: info.isPhysicalDevice,
        sdkInt: info.version.sdkInt,
        manufacturer: info.manufacturer,
      );

  factory DeviceFacts.fromIosInfo(IosDeviceInfo info) => DeviceFacts.ios(
        isPhysicalDevice: info.isPhysicalDevice,
        systemVersion: info.systemVersion,
      );

  /// 'android' | 'ios'
  final String platform;
  final bool isPhysicalDevice;
  final int? sdkInt;
  final String? manufacturer;
  final String? iosSystemVersion;
}

/// App version and build number (package_info_plus).
class AppFacts {
  const AppFacts({required this.version, required this.buildNumber});
  final String version;
  final String buildNumber;
}

/// Assembles the wire map. Unknown optional signals (null) are OMITTED rather
/// than sent as false, so the server can tell "not rooted" from "could not
/// tell". Android and iOS each send only their own OS-specific keys.
Map<String, Object> buildFingerprint({
  required String installId,
  required AppFacts app,
  required DeviceFacts device,
  bool? vpn,
  bool? mockLocation,
  bool? compromised,
}) {
  final isAndroid = device.platform == 'android';
  final out = <String, Object>{
    'install_id': installId,
    'app_version': app.version,
    'build_number': app.buildNumber,
    'platform': device.platform,
    'is_physical_device': device.isPhysicalDevice,
    'is_emulator': !device.isPhysicalDevice,
    'manufacturer_bucket':
        isAndroid ? manufacturerBucket(device.manufacturer) : 'apple',
  };
  if (vpn != null) out['vpn_active'] = vpn;
  if (mockLocation != null) out['mock_location_enabled'] = mockLocation;
  if (isAndroid) {
    final sdk = device.sdkInt;
    if (sdk != null) out['sdk_version'] = sdk;
    if (compromised != null) out['is_rooted'] = compromised;
  } else {
    final major = iosMajorVersion(device.iosSystemVersion);
    if (major != null) out['ios_version_major'] = major;
    if (compromised != null) out['is_jailbroken'] = compromised;
  }
  return out;
}

/// Adds [fingerprint] to a request body as `device_fingerprint`. With no
/// fingerprint (flag off, not collected, failed) the body is returned
/// untouched, so the key is ABSENT, never null or empty. Never mutates
/// [body] and never overwrites a key the caller already set.
Map<String, dynamic>? mergeDeviceFingerprint(
  Map<String, dynamic>? body,
  Map<String, Object?>? fingerprint,
) {
  if (fingerprint == null || fingerprint.isEmpty) return body;
  if (body != null && body.containsKey(kDeviceFingerprintKey)) return body;
  return <String, dynamic>{
    ...?body,
    kDeviceFingerprintKey: Map<String, Object?>.of(fingerprint),
  };
}

// ── platform seams ─────────────────────────────────────────────────────

/// Everything the collector reads from the platform. Real implementation:
/// [PluginDeviceSignalSource]. Tests pass fakes.
abstract class DeviceSignalSource {
  /// Required: throws on failure (and on non-mobile platforms).
  Future<DeviceFacts> deviceFacts();

  /// Required: throws on failure.
  Future<AppFacts> appFacts();

  /// Optional signal: may throw (the signal is then omitted).
  Future<List<ConnectivityResult>> connectivity();

  /// Android: rooted. iOS: jailbroken. Null = could not tell.
  Future<bool?> rootedOrJailbroken();

  /// Whether the latest location fix we already have was flagged as mock
  /// (Android: Location.isMock; iOS 15+: isSimulatedBySoftware). Null when
  /// there is no fix or no location permission. Never prompts, never starts
  /// location updates.
  Future<bool?> lastFixIsMocked();
}

/// Persistent home of the random per-install id.
abstract class InstallIdStore {
  Future<String?> read();
  Future<void> write(String id);
}

/// Keychain / Keystore-backed [InstallIdStore]. `first_unlock_this_device`
/// keeps the iOS item out of iCloud Keychain sync and device-to-device backup
/// restores; note a Keychain item can still outlive an app delete on iOS.
class SecureInstallIdStore implements InstallIdStore {
  SecureInstallIdStore([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  static const String storageKey = 'riden_install_id';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: storageKey);

  @override
  Future<void> write(String id) => _storage.write(key: storageKey, value: id);
}

/// Random per-install UUID v4: generated on first use, then stable. It is NOT
/// a hardware identifier; the server hashes it with a keyed hash.
class InstallIdProvider {
  InstallIdProvider({InstallIdStore? store, Random? random})
      : _store = store ?? SecureInstallIdStore(),
        _random = random;

  final InstallIdStore _store;
  final Random? _random;
  Future<String>? _pending;

  /// Throws if the store cannot be read or written: an id that cannot be
  /// persisted would change every launch, so the caller sends nothing.
  Future<String> getOrCreate() => _pending ??= _load().catchError((Object e) {
        _pending = null; // allow a retry on the next collection
        throw e;
      });

  Future<String> _load() async {
    String? existing;
    try {
      existing = await _store.read();
    } catch (_) {
      // Unreadable (for example restored from a backup without its Keystore
      // key): treat as missing and mint a new one below. A failure to WRITE
      // still propagates, so an id that cannot be kept is never sent.
    }
    if (isUuidV4(existing)) return existing!;
    final fresh = generateUuidV4(_random);
    await _store.write(fresh);
    return fresh;
  }
}

/// Real plugins: device_info_plus, package_info_plus, connectivity_plus,
/// safe_device (root/jailbreak) and geolocator (mock location).
class PluginDeviceSignalSource implements DeviceSignalSource {
  PluginDeviceSignalSource({DeviceInfoPlugin? deviceInfo, Connectivity? connectivity})
      : _deviceInfo = deviceInfo ?? DeviceInfoPlugin(),
        _connectivity = connectivity ?? Connectivity();

  final DeviceInfoPlugin _deviceInfo;
  final Connectivity _connectivity;

  @override
  Future<DeviceFacts> deviceFacts() async {
    if (Platform.isAndroid) {
      return DeviceFacts.fromAndroidInfo(await _deviceInfo.androidInfo);
    }
    if (Platform.isIOS) {
      return DeviceFacts.fromIosInfo(await _deviceInfo.iosInfo);
    }
    throw UnsupportedError('device signals are collected on Android and iOS only');
  }

  @override
  Future<AppFacts> appFacts() async {
    final info = await PackageInfo.fromPlatform();
    return AppFacts(version: info.version, buildNumber: info.buildNumber);
  }

  @override
  Future<List<ConnectivityResult>> connectivity() =>
      _connectivity.checkConnectivity();

  static bool _safeDeviceReady = false;

  /// Detection heuristics are the plugin's (Android: su binaries, Magisk and
  /// other root packages, writable system paths, test-keys build tags; iOS:
  /// jailbreak files, writable system paths, URL schemes, fork). They raise
  /// the bar, they do not prove anything: a determined user can hide root.
  @override
  Future<bool?> rootedOrJailbroken() async {
    if (!Platform.isAndroid && !Platform.isIOS) return null;
    if (!_safeDeviceReady) {
      // Must run before the first query: the plugin's default would also start
      // a continuous GPS listener for its own mock-location check. We read
      // mock location from geolocator's existing fixes instead.
      SafeDevice.init(const SafeDeviceConfig(mockLocationCheckEnabled: false));
      _safeDeviceReady = true;
    }
    return SafeDevice.isJailBroken;
  }

  @override
  Future<bool?> lastFixIsMocked() async {
    final permission = await Geolocator.checkPermission();
    if (permission != LocationPermission.always &&
        permission != LocationPermission.whileInUse) {
      return null;
    }
    final fix = await Geolocator.getLastKnownPosition();
    return fix?.isMocked;
  }
}

// ── collector ──────────────────────────────────────────────────────────

/// Collects one fingerprint, or nothing. Never throws, never exceeds
/// [timeout], never logs a value (only whether something was collected).
class DeviceFingerprintCollector {
  DeviceFingerprintCollector({
    DeviceSignalSource? source,
    InstallIdProvider? installId,
    this.timeout = kFingerprintCollectTimeout,
  })  : _source = source ?? PluginDeviceSignalSource(),
        _installId = installId ?? InstallIdProvider();

  final DeviceSignalSource _source;
  final InstallIdProvider _installId;
  final Duration timeout;

  /// The fingerprint, or null when anything required fails or the whole
  /// collection runs past [timeout]. An optional signal that fails is left
  /// out of the map instead (absent = unknown).
  Future<Map<String, Object>?> collect() async {
    try {
      final fp = await _collect().timeout(timeout);
      _logPresence('collected');
      return fp;
    } catch (e) {
      // The error TYPE only: messages can carry platform detail.
      _logPresence('not collected (${e.runtimeType})');
      return null;
    }
  }

  Future<Map<String, Object>> _collect() async {
    final r = await Future.wait<Object?>([
      _source.deviceFacts(),
      _source.appFacts(),
      _installId.getOrCreate(),
      _optional(_source.connectivity()),
      _optional(_source.rootedOrJailbroken()),
      _optional(_source.lastFixIsMocked()),
    ]);
    final connectivity = r[3] as List<ConnectivityResult>?;
    return buildFingerprint(
      installId: r[2]! as String,
      app: r[1]! as AppFacts,
      device: r[0]! as DeviceFacts,
      vpn: connectivity == null
          ? null
          : vpnSignal((r[0]! as DeviceFacts).platform, connectivity),
      compromised: r[4] as bool?,
      mockLocation: r[5] as bool?,
    );
  }

  Future<T?> _optional<T>(Future<T?> f) async {
    try {
      return await f;
    } catch (_) {
      return null;
    }
  }
}

/// Debug-only, and only ever the presence/absence line passed in: never a
/// fingerprint value, never the install id.
void _logPresence(String what) {
  if (kDebugMode) debugPrint('[device-fingerprint] $what');
}
