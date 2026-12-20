import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PredictiveBackEvent;
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:riden_driver_app/services/app_share_service.dart';
import 'package:riden_driver_app/services/client_config.dart';
import 'package:riden_driver_app/utils/app_version.dart';
import 'package:url_launcher/url_launcher.dart';

/// What the update gate shows.
enum UpdateGateState {
  /// Nothing (also every "can't tell" case).
  none,

  /// A newer build exists: a dismissible banner.
  available,

  /// This build is below the server's minimum: a blocking screen.
  required,
}

/// Store links for the update screen.
class AppStoreLinks {
  AppStoreLinks._();

  /// Used on iOS while [AppShareService.iosAppStoreId] is unset.
  /// TODO(store): set AppShareService.iosAppStoreId (App Store Connect ->
  /// App Information -> Apple ID) so "Update" opens the Riden Driver listing
  /// instead of an App Store search.
  static const String iosAppStoreSearchFallbackUrl =
      'https://apps.apple.com/ca/search?term=Riden%20Driver';

  /// Where Android drivers download the app while it is not on Google Play.
  /// The page picks the right APK for the phone and explains the install.
  static const String androidDirectDownloadUrl = 'https://riden.ca/driver-app';

  /// Google Play's installer package name, as PackageInfo.installerStore
  /// reports it for an app installed from Play.
  static const String playStoreInstaller = 'com.android.vending';

  /// The Android page for this install: Google Play only when the app came
  /// from Play, otherwise riden.ca (a downloaded APK has no Play listing to
  /// update from).
  static String androidUrl({required String packageName, String? installerStore}) =>
      installerStore == playStoreInstaller
          ? 'https://play.google.com/store/apps/details?id=$packageName'
          : androidDirectDownloadUrl;

  /// The store page for [platformKey]; null for platforms without one.
  static String? storeUrl({
    required String platformKey,
    required String packageName,
    String? installerStore,
    String? iosAppStoreId = AppShareService.iosAppStoreId,
    String? androidApkUrl,
  }) {
    switch (platformKey) {
      case 'driver_android':
        return androidApkUrl ??
            androidUrl(packageName: packageName, installerStore: installerStore);
      case 'driver_ios':
        return iosAppStoreId != null && iosAppStoreId.isNotEmpty
            ? 'https://apps.apple.com/app/id$iosAppStoreId'
            : iosAppStoreSearchFallbackUrl;
    }
    return null;
  }
}

/// Pure gate decisions.
class UpdateGateDecider {
  UpdateGateDecider._();

  /// The client-flags key for this build; null (no gate) off iOS/Android.
  static String? platformKey({required bool isWeb, required TargetPlatform platform}) {
    if (isWeb) return null;
    switch (platform) {
      case TargetPlatform.iOS:
        return 'driver_ios';
      case TargetPlatform.android:
        return 'driver_android';
      default:
        return null;
    }
  }

  /// Required only when [currentVersion] is strictly below the configured
  /// minimum; available only when below the configured latest. No config
  /// (endpoint unreachable), no key, no platform or an unparsable version on
  /// either side all mean [UpdateGateState.none].
  static UpdateGateState decide({
    required ClientConfig? config,
    required String? platformKey,
    required String? currentVersion,
  }) {
    if (config == null || platformKey == null || currentVersion == null) {
      return UpdateGateState.none;
    }
    if (AppVersion.isOlder(currentVersion, config.minSupportedVersions[platformKey])) {
      return UpdateGateState.required;
    }
    if (AppVersion.isOlder(currentVersion, config.latestVersions[platformKey])) {
      return UpdateGateState.available;
    }
    return UpdateGateState.none;
  }
}

/// Checks the build against client-flags at launch and on every resume, and
/// tells the [AppUpdateGateLayer] what to show.
///
/// It never blocks on doubt: an unreachable endpoint (before any answer this
/// session), a missing key or a malformed body leave it at none. Started from
/// main() before runApp so its [didPopRoute] runs before the navigator's and
/// can swallow Android back while the blocking screen is up.
class AppUpdateGate extends ChangeNotifier with WidgetsBindingObserver {
  AppUpdateGate({
    ClientConfigService? config,
    Future<PackageInfo> Function()? packageInfo,
    String? Function()? platformKey,
    Future<bool> Function(Uri url)? launcher,
  })  : _config = config ?? ClientConfigService.I,
        _packageInfo = packageInfo ?? PackageInfo.fromPlatform,
        _platformKey = platformKey ??
            (() => UpdateGateDecider.platformKey(
                isWeb: kIsWeb, platform: defaultTargetPlatform)),
        _launch = launcher ??
            ((url) => launchUrl(url, mode: LaunchMode.externalApplication));

  static final AppUpdateGate I = AppUpdateGate();

  final ClientConfigService _config;
  final Future<PackageInfo> Function() _packageInfo;
  final String? Function() _platformKey;
  final Future<bool> Function(Uri url) _launch;

  UpdateGateState _state = UpdateGateState.none;
  String? _dismissedLatest;
  String? _latest;
  String? _storeUrl;
  bool _started = false;
  Future<void>? _inFlight;

  UpdateGateState get state => _state;

  /// The blocking screen is up.
  bool get blocking => _state == UpdateGateState.required;

  /// The "Update available" banner is up (not dismissed for this version).
  bool get showBanner =>
      _state == UpdateGateState.available && _dismissedLatest != _latest;

  /// Registers for resume and runs the first check. Idempotent.
  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    unawaited(check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(check());
  }

  /// Android back does nothing while the update is required.
  @override
  Future<bool> didPopRoute() async => blocking;

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) => blocking;

  /// Re-reads the config and the build version. Never throws.
  Future<void> check() => _inFlight ??= _check().whenComplete(() => _inFlight = null);

  Future<void> _check() async {
    var next = UpdateGateState.none;
    try {
      final key = _platformKey();
      final config = await _config.refresh();
      if (key != null && config != null) {
        final info = await _packageInfo();
        next = UpdateGateDecider.decide(
          config: config,
          platformKey: key,
          currentVersion: info.version,
        );
        _latest = config.latestVersions[key];
        _storeUrl = AppStoreLinks.storeUrl(
          platformKey: key,
          packageName: info.packageName,
          androidApkUrl: config.driverAndroidApkUrl,
          installerStore: info.installerStore,
        );
      }
    } catch (e) {
      debugPrint('[AppUpdateGate] check failed, not gating: $e');
      next = UpdateGateState.none;
    }
    if (next != _state) {
      _state = next;
      notifyListeners();
    }
  }

  /// Hides the banner until a newer latest version is announced.
  void dismissBanner() {
    _dismissedLatest = _latest;
    notifyListeners();
  }

  /// Opens the store page. Never throws.
  Future<void> openStore() async {
    final url = _storeUrl;
    if (url == null) return;
    try {
      await _launch(Uri.parse(url));
    } catch (e) {
      debugPrint('[AppUpdateGate] could not open $url: $e');
    }
  }

  @visibleForTesting
  void stopForTests() {
    if (_started) WidgetsBinding.instance.removeObserver(this);
    _started = false;
  }
}
