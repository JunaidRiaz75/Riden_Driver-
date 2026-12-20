import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:riden_driver_app/services/client_config.dart';
import 'package:riden_driver_app/services/country_service.dart';

/// Emergency helpline number by country, for "Call Emergency"/"Call 911"
/// buttons — detected via [CountryService] (GPS ISO country code, falling
/// back to device locale) instead of hardcoding one country's number, since
/// this app runs in many countries and "911" only works in a few of them.
///
/// Uses each listed country's widely-recognized general emergency number;
/// falls back to 112 (the GSM standard, dialable from virtually any mobile
/// network worldwide, including as a backup number in the US/Canada) for any
/// country not explicitly listed below.
class EmergencyNumber {
  EmergencyNumber._();

  static const Map<String, String> _byIso = {
    'US': '911', 'CA': '911', 'MX': '911', 'AR': '911', 'PH': '911',
    'AU': '000',
    'NZ': '111',
    'GB': '999', 'IE': '999', 'BD': '999', 'MY': '999', 'AE': '999',
    'SA': '999', 'QA': '999', 'SG': '999', 'KE': '999',
    'PK': '15',
    'LK': '119', 'JM': '119',
    'NP': '100', 'IL': '100',
    'CN': '110', 'JP': '110',
    'KR': '112', 'IN': '112', 'TR': '112', 'ID': '112', 'NG': '112',
    'ZA': '112', 'UA': '112',
    'VN': '113',
    'TH': '191', 'GH': '191',
    'CO': '123',
    'CL': '133',
    'PE': '105',
    'EG': '122',
    'MA': '19',
    'ET': '991',
    'BR': '190',
  };

  /// The country detection behind [resolve]'s fallback. Tests swap it.
  @visibleForTesting
  static Future<String> Function() detector = detect;

  /// The last number [resolve] or [detect] produced, so a label can show
  /// the right number immediately instead of a guess. Null until then.
  static String? lastKnown;

  /// Button text: "Call 000" once the number is known, "Call Emergency"
  /// before — never a number that may be wrong for this country.
  static String callLabel([String? number]) {
    final n = number ?? lastKnown;
    return (n == null || n.isEmpty) ? 'Call Emergency' : 'Call $n';
  }

  @visibleForTesting
  static void resetForTests() => lastKnown = null;

  static String forIso(String? iso) {
    if (iso == null) return '112';
    return _byIso[iso.toUpperCase()] ?? '112';
  }

  /// Detects the device's current country and returns its emergency number.
  static Future<String> detect() async {
    final country = await CountryService.detect();
    return lastKnown = forIso(country.iso);
  }

  /// The number to dial: the server's `emergency_number` for the driver's
  /// market when it sends one (read within [serverWait], so a slow server
  /// never holds up an SOS), else [detect]. Never throws.
  static Future<String> resolve({
    Duration serverWait = const Duration(seconds: 2),
  }) async {
    try {
      final config = await ClientConfigService.I.refresh().timeout(serverWait);
      final n = config?.emergencyNumber ?? '';
      if (n.isNotEmpty) return lastKnown = n;
    } catch (_) {}
    return lastKnown = await detector();
  }
}
