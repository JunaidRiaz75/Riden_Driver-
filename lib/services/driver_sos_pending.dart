import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// An SOS whose countdown finished but that Riden has not confirmed yet.
///
/// Kept on disk so an app kill (or an iOS suspend that never comes back)
/// does not lose it: the next start resumes delivery. Ids and coordinates
/// only — no names, numbers or other personal data.
class PendingSos {
  const PendingSos({
    required this.id,
    required this.createdAt,
    this.rideId,
    this.source = 'app_button',
    this.latitude,
    this.longitude,
  });

  /// A local id for this press (not the server's incident id).
  final String id;
  final DateTime createdAt;
  final String? rideId;

  /// `SosSource.wire` of the press.
  final String source;
  final double? latitude;
  final double? longitude;

  /// How long after the press a resume still makes sense.
  static const Duration maxAge = Duration(minutes: 15);

  bool isFresh(DateTime now) {
    final age = now.difference(createdAt);
    return !age.isNegative && age < maxAge;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'created_at': createdAt.toUtc().toIso8601String(),
        'ride_id': ?rideId,
        'source': source,
        'latitude': ?latitude,
        'longitude': ?longitude,
      };

  static PendingSos? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    final at = DateTime.tryParse(raw['created_at']?.toString() ?? '');
    if (id.isEmpty || at == null) return null;
    final ride = raw['ride_id']?.toString();
    double? num_(Object? v) => v is num && v.isFinite ? v.toDouble() : null;
    return PendingSos(
      id: id,
      createdAt: at.toUtc(),
      rideId: (ride == null || ride.isEmpty) ? null : ride,
      source: raw['source']?.toString() ?? 'app_button',
      latitude: num_(raw['latitude']),
      longitude: num_(raw['longitude']),
    );
  }
}

/// Where the pending SOS lives between app runs.
abstract class SosPendingStore {
  Future<PendingSos?> load();
  Future<void> save(PendingSos pending);
  Future<void> clear();
}

/// SharedPreferences, one key. Never throws: a store that cannot be read or
/// written simply behaves as empty.
class PrefsSosPendingStore implements SosPendingStore {
  static const String key = 'driver_sos_pending_v1';

  @override
  Future<PendingSos?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) return null;
      return PendingSos.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(PendingSos pending) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(pending.toJson()));
    } catch (_) {}
  }

  @override
  Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
    } catch (_) {}
  }
}

/// For tests (and a second controller in the same process).
class MemorySosPendingStore implements SosPendingStore {
  PendingSos? value;

  @override
  Future<PendingSos?> load() async => value;

  @override
  Future<void> save(PendingSos pending) async => value = pending;

  @override
  Future<void> clear() async => value = null;
}
