import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/location_controller.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

/// The airport zone the driver is inside (`GET /airport-queue/me` → zone).
class AirportZoneInfo {
  const AirportZoneInfo({required this.id, required this.name});

  final String id;
  final String name;

  static AirportZoneInfo? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = (j['id'] ?? '').toString().trim();
    if (id.isEmpty) return null;
    final name = (j['name'] ?? '').toString().trim();
    return AirportZoneInfo(id: id, name: name.isEmpty ? 'Airport' : name);
  }
}

/// The driver's own spot (`GET /airport-queue/me` → entry).
class AirportQueueSpot {
  const AirportQueueSpot({
    required this.zoneId,
    required this.zoneName,
    required this.position,
    required this.ahead,
    required this.status,
    this.checkedInAt,
  });

  final String zoneId;
  final String zoneName;
  final int position;

  /// Drivers in front of this one.
  final int ahead;

  /// `waiting` | `next`.
  final String status;
  final DateTime? checkedInAt;

  static AirportQueueSpot? fromJson(Object? j) {
    if (j is! Map) return null;
    final zoneId = (j['airport_zone_id'] ?? '').toString().trim();
    if (zoneId.isEmpty) return null;
    int asInt(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
    final at = DateTime.tryParse((j['checked_in_at'] ?? '').toString());
    final name = (j['zone_name'] ?? '').toString().trim();
    return AirportQueueSpot(
      zoneId: zoneId,
      zoneName: name.isEmpty ? 'Airport' : name,
      position: asInt(j['queue_position']),
      ahead: asInt(j['ahead']),
      status: (j['status'] ?? 'waiting').toString(),
      // The API stores UTC without an offset on some paths.
      checkedInAt: at == null ? null : (at.isUtc ? at : DateTime.utc(
          at.year, at.month, at.day, at.hour, at.minute, at.second, at.millisecond)),
    );
  }
}

/// `GET /airport-queue/me`: where the driver stands. Both null = nothing to
/// show.
class AirportQueueStatus {
  const AirportQueueStatus({this.zone, this.spot});

  final AirportZoneInfo? zone;
  final AirportQueueSpot? spot;

  /// The card shows only inside a zone, or while the driver holds a spot (so
  /// they can still leave it after driving off).
  bool get visible => zone != null || spot != null;

  static AirportQueueStatus fromJson(Object? j) {
    if (j is! Map) return const AirportQueueStatus();
    return AirportQueueStatus(
      zone: AirportZoneInfo.fromJson(j['zone']),
      spot: AirportQueueSpot.fromJson(j['entry']),
    );
  }
}

// ── wording (pure, unit-tested) ─────────────────────────────────────────────

String airportPositionLabel(AirportQueueSpot s) {
  if (s.status == 'next' || s.ahead == 0) return "You're next in line";
  if (s.ahead == 1) return '1 driver ahead of you';
  return '${s.ahead} drivers ahead of you';
}

String airportWaitLabel(AirportQueueSpot s, DateTime now) {
  final at = s.checkedInAt;
  if (at == null) return '';
  final mins = now.toUtc().difference(at).inMinutes;
  if (mins < 1) return 'Waiting less than a minute';
  if (mins < 60) return 'Waiting $mins min';
  final h = mins ~/ 60;
  final m = mins % 60;
  return m == 0 ? 'Waiting $h h' : 'Waiting $h h $m min';
}

/// The server's `detail`, else a plain line for the status code.
String airportErrorMessage(http.Response r) {
  try {
    final body = jsonDecode(r.body);
    if (body is Map && body['detail'] is String && (body['detail'] as String).isNotEmpty) {
      return body['detail'] as String;
    }
  } catch (_) {}
  return switch (r.statusCode) {
    404 => 'This airport queue is not available.',
    409 => 'This airport queue is closed right now.',
    _ => "Couldn't update the airport queue. Try again.",
  };
}

typedef AirportGet = Future<http.Response> Function(Uri url);
typedef AirportSend = Future<http.Response> Function(Uri url);
typedef AirportLocate = Future<({double lat, double lng})?> Function();

/// The driver's airport queue: check in / leave via `POST
/// /airport-queue/{zone}/check-in` and `DELETE /airport-queue/{zone}`, and
/// `GET /airport-queue/me` for the zone the driver is in and their spot.
///
/// A server without `/airport-queue/me` (404) or any failed read hides the
/// card: [status] goes back to empty and nothing is shown.
class AirportQueueService {
  AirportQueueService._();

  static final AirportQueueService I = AirportQueueService._();

  static const Duration pollEvery = Duration(seconds: 30);

  final Rx<AirportQueueStatus> status = const AirportQueueStatus().obs;
  final RxBool busy = false.obs;

  Timer? _timer;
  int _watchers = 0;

  @visibleForTesting
  AirportGet get = (u) => authedGet(u);
  @visibleForTesting
  AirportSend post = (u) => authedPost(u);
  @visibleForTesting
  AirportSend delete = (u) => authedDelete(u);
  @visibleForTesting
  AirportLocate locate = _defaultLocate;

  static String get _base => ApiConstants.baseUrl.replaceAll('/auth', '');

  Uri meUri(({double lat, double lng})? at) => Uri.parse('$_base/airport-queue/me').replace(
        queryParameters: at == null
            ? null
            : {'lat': at.lat.toStringAsFixed(6), 'lng': at.lng.toStringAsFixed(6)},
      );

  /// Start polling while a widget shows the card; [unwatch] when it goes.
  void watch() {
    _watchers++;
    if (_timer != null) return;
    refresh();
    _timer = Timer.periodic(pollEvery, (_) => refresh());
  }

  void unwatch() {
    if (_watchers > 0) _watchers--;
    if (_watchers == 0) {
      _timer?.cancel();
      _timer = null;
    }
  }

  /// Re-reads the status. Never throws; a 404 or failure hides the card.
  Future<void> refresh() async {
    try {
      final at = await locate();
      final r = await get(meUri(at));
      if (r.statusCode != 200) {
        status.value = const AirportQueueStatus();
        return;
      }
      status.value = AirportQueueStatus.fromJson(jsonDecode(r.body));
    } catch (_) {
      status.value = const AirportQueueStatus();
    }
  }

  /// Joins the queue of [zoneId]. Returns null on success, else the message.
  Future<String?> checkIn(String zoneId) =>
      _act(() => post(Uri.parse('$_base/airport-queue/${Uri.encodeComponent(zoneId)}/check-in')));

  /// Leaves the queue of [zoneId]. Returns null on success, else the message.
  Future<String?> leave(String zoneId) =>
      _act(() => delete(Uri.parse('$_base/airport-queue/${Uri.encodeComponent(zoneId)}')));

  Future<String?> _act(Future<http.Response> Function() call) async {
    if (busy.value) return null;
    busy.value = true;
    try {
      final r = await call();
      if (r.statusCode >= 200 && r.statusCode < 300) {
        await refresh();
        return null;
      }
      await refresh();
      return airportErrorMessage(r);
    } catch (_) {
      return "Couldn't reach Riden. Check your connection and try again.";
    } finally {
      busy.value = false;
    }
  }

  static Future<({double lat, double lng})?> _defaultLocate() async {
    try {
      if (Get.isRegistered<LocationController>()) {
        final p = Get.find<LocationController>().currentPosition;
        if (p != null) return (lat: p.latitude, lng: p.longitude);
      }
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) return (lat: last.latitude, lng: last.longitude);
    } catch (_) {}
    return null;
  }

  @visibleForTesting
  void resetForTest() {
    _timer?.cancel();
    _timer = null;
    _watchers = 0;
    status.value = const AirportQueueStatus();
    busy.value = false;
    get = (u) => authedGet(u);
    post = (u) => authedPost(u);
    delete = (u) => authedDelete(u);
    locate = _defaultLocate;
  }
}
