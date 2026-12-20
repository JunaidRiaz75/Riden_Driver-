import 'package:in_app_review/in_app_review.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';

import 'app_update_gate.dart' show AppStoreLinks;

/// Lets the driver share the app with others and rate it on the Play Store /
/// App Store, from the Settings sheet's "Share The App" / "Rate The App".
class AppShareService {
  AppShareService._();

  /// Fill in once the app is live on the App Store (Store Connect ->
  /// App Information -> Apple ID) so rating/sharing resolve correctly on iOS
  /// too. Android needs no equivalent — the Play Store link is built from
  /// the app's own real package name below.
  static const String? iosAppStoreId = null;

  /// Shares a friendly message + the app's store link so the driver can send
  /// it to other drivers. Uses the *real* runtime package name, so once this
  /// build ships under its final package id the Play Store link is already
  /// correct with no further code changes.
  static Future<void> shareApp() async {
    final info = await PackageInfo.fromPlatform();
    final appStoreUrl = iosAppStoreId != null
        ? 'https://apps.apple.com/app/id$iosAppStoreId'
        : null;
    // Android: Google Play only when this copy came from Play; a copy
    // downloaded from riden.ca shares riden.ca, where the APK is.
    final link = appStoreUrl ??
        AppStoreLinks.androidUrl(
          packageName: info.packageName,
          installerStore: info.installerStore,
        );
    await SharePlus.instance.share(
        ShareParams(text: 'Drive with Riden! Download the app here: $link'));
  }

  /// Prompts the native in-app rating dialog (Play Core on Android, StoreKit
  /// on iOS) when the platform supports it; otherwise opens the store
  /// listing page directly so the driver can still leave a rating there.
  static Future<void> rateApp() async {
    final review = InAppReview.instance;
    if (await review.isAvailable()) {
      await review.requestReview();
    } else {
      await review.openStoreListing(appStoreId: iosAppStoreId);
    }
  }
}
