import 'dart:async';

import 'package:flutter/foundation.dart'
    show PlatformDispatcher, debugPrint, kIsWeb;
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

class Country {
  final String name;
  final String iso;
  final String dialCode;

  const Country(this.name, this.iso, this.dialCode);

  /// Flag emoji derived from the ISO code (regional indicator symbols).
  String get flag => iso
      .toUpperCase()
      .codeUnits
      .map((c) => String.fromCharCode(c + 127397))
      .join();

  /// Combines this dial code with a locally-typed number into valid E.164
  /// (e.g. +923001234567) for Firebase phone auth and the backend's own
  /// SMS provider. Without this, a number typed the way it's dialled
  /// domestically — with spaces/dashes, or a leading trunk '0' (the norm
  /// outside North America, e.g. "0300 1234567") — produces an invalid
  /// number Firebase silently rejects, so no real SMS ever goes out even
  /// though the flow otherwise works end to end.
  String toE164(String rawInput) {
    var digits = rawInput.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('0')) digits = digits.substring(1);
    return '$dialCode$digits';
  }
}

/// Detects the user's country so phone fields default to the local dial code.
class CountryService {
  CountryService._();

  static const Country fallback = Country('Canada', 'CA', '+1');

  static const List<Country> countries = [
    Country('Canada', 'CA', '+1'),
    Country('United States', 'US', '+1'),
    Country('Mexico', 'MX', '+52'),
    Country('Jamaica', 'JM', '+1'),
    Country('Brazil', 'BR', '+55'),
    Country('Argentina', 'AR', '+54'),
    Country('Colombia', 'CO', '+57'),
    Country('Chile', 'CL', '+56'),
    Country('Peru', 'PE', '+51'),
    Country('United Kingdom', 'GB', '+44'),
    Country('Ireland', 'IE', '+353'),
    Country('France', 'FR', '+33'),
    Country('Germany', 'DE', '+49'),
    Country('Italy', 'IT', '+39'),
    Country('Spain', 'ES', '+34'),
    Country('Portugal', 'PT', '+351'),
    Country('Netherlands', 'NL', '+31'),
    Country('Belgium', 'BE', '+32'),
    Country('Switzerland', 'CH', '+41'),
    Country('Austria', 'AT', '+43'),
    Country('Poland', 'PL', '+48'),
    Country('Ukraine', 'UA', '+380'),
    Country('Romania', 'RO', '+40'),
    Country('Greece', 'GR', '+30'),
    Country('Sweden', 'SE', '+46'),
    Country('Norway', 'NO', '+47'),
    Country('Denmark', 'DK', '+45'),
    Country('Turkey', 'TR', '+90'),
    Country('India', 'IN', '+91'),
    Country('Pakistan', 'PK', '+92'),
    Country('Bangladesh', 'BD', '+880'),
    Country('Sri Lanka', 'LK', '+94'),
    Country('Nepal', 'NP', '+977'),
    Country('China', 'CN', '+86'),
    Country('Japan', 'JP', '+81'),
    Country('South Korea', 'KR', '+82'),
    Country('Philippines', 'PH', '+63'),
    Country('Vietnam', 'VN', '+84'),
    Country('Thailand', 'TH', '+66'),
    Country('Indonesia', 'ID', '+62'),
    Country('Malaysia', 'MY', '+60'),
    Country('Singapore', 'SG', '+65'),
    Country('United Arab Emirates', 'AE', '+971'),
    Country('Saudi Arabia', 'SA', '+966'),
    Country('Qatar', 'QA', '+974'),
    Country('Israel', 'IL', '+972'),
    Country('Egypt', 'EG', '+20'),
    Country('Morocco', 'MA', '+212'),
    Country('Nigeria', 'NG', '+234'),
    Country('Ghana', 'GH', '+233'),
    Country('Kenya', 'KE', '+254'),
    Country('Ethiopia', 'ET', '+251'),
    Country('South Africa', 'ZA', '+27'),
    Country('Australia', 'AU', '+61'),
    Country('New Zealand', 'NZ', '+64'),
  ];

  static Country? _detected;

  /// The country [detect] last found, or null before it has run.
  static Country? get lastDetected => _detected;

  static Country byIso(String? iso) {
    if (iso == null) return fallback;
    final upper = iso.toUpperCase();
    return countries.firstWhere((c) => c.iso == upper, orElse: () => fallback);
  }

  /// Detect the local country: GPS position (only if location permission was
  /// already granted — never prompts) → device locale/region → Canada.
  static Future<Country> detect() async {
    if (_detected != null) return _detected!;

    String? iso;
    try {
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse) {
        Position? position = kIsWeb
            ? null
            : await Geolocator.getLastKnownPosition();
        position ??= await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.low,
          ),
        ).timeout(const Duration(seconds: 5));
        if (!kIsWeb) {
          final placemarks = await placemarkFromCoordinates(
            position.latitude,
            position.longitude,
          );
          if (placemarks.isNotEmpty) {
            iso = placemarks.first.isoCountryCode;
          }
        }
      }
    } catch (e) {
      debugPrint('CountryService: location detection failed: $e');
    }

    iso ??= PlatformDispatcher.instance.locale.countryCode;
    _detected = byIso(iso);
    return _detected!;
  }
}
