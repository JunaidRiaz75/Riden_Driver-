import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:location/location.dart' as location_plugin;
import 'package:permission_handler/permission_handler.dart' show openAppSettings;
import 'package:riden_driver_app/theme/app_typography.dart';

/// Finds the user's province for ordering signup markets. Coordinates are
/// reverse-geocoded only to a province and are not sent to Riden APIs.
class SignupLocation {
  SignupLocation._();

  static Future<String?>? _provinceFuture;
  static String? _detectedProvince;

  static Future<String?> detectProvince() {
    if (_detectedProvince != null) {
      return Future.value(_detectedProvince);
    }
    return _provinceFuture ??= _detectProvince().then((province) {
      _provinceFuture = null;
      _detectedProvince = province;
      return province;
    });
  }

  static Future<String?> _detectProvince() async {
    if (kIsWeb) return null;

    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return null;
      }

      if (!await Geolocator.isLocationServiceEnabled()) {
        final enabled = await location_plugin.Location().requestService();
        if (!enabled || !await Geolocator.isLocationServiceEnabled()) {
          return null;
        }
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
        ),
      ).timeout(const Duration(seconds: 12));
      final placemarks = await placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      ).timeout(const Duration(seconds: 8));
      if (placemarks.isEmpty) return null;

      final province = placemarks.first.administrativeArea?.trim();
      return province == null || province.isEmpty ? null : province;
    } catch (error) {
      debugPrint('Signup location detection failed: $error');
      return null;
    }
  }
}

/// One GPS fix for Sign Up / Driver Enrollment's city picker, so it can show
/// nearby markets first — never blocks signup: any failure just leaves the
/// picker in its usual alphabetical order. Mirrors the same
/// check→request→fallback sequence [MapCacheService] already uses
/// (`lib/services/map_cache_service.dart`), not `LocationController`'s
/// streaming API, which is tied to the on-duty lifecycle and wrong for a
/// one-off signup fetch. iOS "When In Use" only — never requests the
/// background/"Always" permission.
///
/// [onDeniedForever] is set when the driver has already said no once: iOS
/// won't show its own prompt again after that, so "Open Settings" (via
/// [SignupLocationHint]) is the only way back in.
Future<({double lat, double lng})?> trySignupLocation({
  required ValueChanged<bool> onDeniedForever,
}) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      onDeniedForever(false);
      return null;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      onDeniedForever(true);
      return null;
    }
    // Granted, or a plain (not "forever") no: either way the driver hasn't
    // been locked out of Settings as the fix, so the hint clears.
    onDeniedForever(false);
    if (permission == LocationPermission.denied) return null;
    final position = await Geolocator.getCurrentPosition();
    return (lat: position.latitude, lng: position.longitude);
  } catch (_) {
    return null;
  }
}

/// The short line under the City field: why location is asked for, or —
/// once it's been permanently denied — a tappable way to fix it in Settings
/// (the same short-text-plus-"Open Settings" pattern already used for the
/// mic permission in `lib/widgets/arsb_checkin_overlay.dart`).
class SignupLocationHint extends StatelessWidget {
  const SignupLocationHint({super.key, required this.deniedForever});

  final bool deniedForever;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? Colors.white70 : Colors.black54;
    if (!deniedForever) {
      return Text(
        'We use your location to show nearby cities first.',
        style: AppTypography.bodySmall(muted),
      );
    }
    return GestureDetector(
      onTap: openAppSettings,
      child: Text(
        'Location is off for Riden — tap to open Settings and allow it.',
        style: AppTypography.bodySmall(muted)
            .copyWith(decoration: TextDecoration.underline),
      ),
    );
  }
}
