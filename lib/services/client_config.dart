import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/Config/arsb_remote_flags.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/Config/scheduled_reservations_flag.dart';
import 'package:riden_driver_app/utils/app_version.dart';

/// The ops-tunable parts of the public GET /config/client-flags that are not
/// on/off switches: where routes come from and which app versions still work.
///
///  * `routing_base_url`: the OSRM server (scheme + host [+ path prefix],
///    without `/route/v1/driving`). Missing or not an absolute http(s) URL →
///    null, and callers use [ClientConfigService.defaultRoutingBase].
///  * `min_supported_versions` / `latest_versions`: `{platform_key: "1.0.4"}`.
///    Only known platform keys with a parsable version name are kept; any
///    other shape is an empty map (no gate).
///  * the ARSB switches (`arsb_voice_checkin_enabled`,
///    `arsb_card_queue_enabled`, `drive_report_enabled`,
///    `arsb_ui_liveness_enabled`, `arsb_ui_ai_status_enabled`): on only when
///    the value is literally `true`; missing or anything else is off.
///  * `scheduled_reservations_enabled`: the "Scheduled rides" screen (browse
///    and reserve rides booked ahead). Same rule: only `true` is on.
///  * `shared_route_enabled`: post each newly drawn live-leg route to the
///    server so the rider sees the same line (SharedRouteSync). Only `true`.
///  * `pickup_move_enabled`: the "Ask rider to move" button while heading to
///    or waiting at the pickup (PickupMoveController). Only `true`.
///
/// Older servers send none of these, which parses to [empty]: no change.
class ClientConfig {
  const ClientConfig({
    this.routingBaseUrl,
    this.minSupportedVersions = const {},
    this.latestVersions = const {},
    this.driverAndroidApkUrl,
    this.supportPhone = '',
    this.emergencyNumber = '',
    this.arsbVoiceCheckin = false,
    this.arsbCardQueue = false,
    this.driveReport = false,
    this.arsbUiLiveness = false,
    this.arsbUiAiStatus = false,
    this.scheduledReservations = false,
    this.sharedRoute = false,
    this.pickupMove = false,
  });

  /// Normalised (no trailing slash), or null when not set / invalid.
  final String? routingBaseUrl;
  final Map<String, String> minSupportedVersions;
  final Map<String, String> latestVersions;

  /// HTTPS APK download URL for direct Android distribution.
  final String? driverAndroidApkUrl;

  /// `support_phone` (E.164): Riden support for the SOS screen's "Call Riden
  /// support" when the build has no number of its own. Empty when the server
  /// sends none or something that is not a phone number.
  final String supportPhone;

  /// `emergency_number` ("911"...): the market's emergency line. Empty means
  /// keep the per-country table.
  final String emergencyNumber;

  /// `arsb_voice_checkin_enabled`: voice safety check-ins (still only for a
  /// driver who consented).
  final bool arsbVoiceCheckin;

  /// `arsb_card_queue_enabled`: the ARSB card queue and the server cards feed.
  final bool arsbCardQueue;

  /// `drive_report_enabled`: the post-drive report.
  final bool driveReport;

  /// `arsb_ui_liveness_enabled`: voice check-in liveness feedback.
  final bool arsbUiLiveness;

  /// `arsb_ui_ai_status_enabled`: the "AI Active" / "Manual Mode" pill.
  final bool arsbUiAiStatus;

  /// `scheduled_reservations_enabled`: drivers can browse and reserve
  /// scheduled rides.
  final bool scheduledReservations;

  /// `shared_route_enabled`: the driver app posts the route it draws for a
  /// live leg (POST /driver-rides/{id}/route).
  final bool sharedRoute;

  /// `pickup_move_enabled`: the driver can ask the rider to meet at a
  /// nearby spot where a car can stop (POST /driver-rides/{id}/pickup-move).
  final bool pickupMove;

  static const ClientConfig empty = ClientConfig();

  static const Set<String> platformKeys = {
    'passenger_ios',
    'passenger_android',
    'driver_ios',
    'driver_android',
  };

  /// Pure: the config in a client-flags body. Never throws.
  static ClientConfig parse(Object? body) {
    if (body is! Map) return empty;
    return ClientConfig(
      routingBaseUrl: normalizeRoutingBase(body['routing_base_url']),
      minSupportedVersions: _versions(body['min_supported_versions']),
      latestVersions: _versions(body['latest_versions']),
      driverAndroidApkUrl: normalizeHttpsUrl(body['driver_android_apk_url']),
      supportPhone: dialable(body['support_phone']),
      emergencyNumber: dialable(body['emergency_number']),
      arsbVoiceCheckin: body['arsb_voice_checkin_enabled'] == true,
      arsbCardQueue: body['arsb_card_queue_enabled'] == true,
      driveReport: body['drive_report_enabled'] == true,
      arsbUiLiveness: body['arsb_ui_liveness_enabled'] == true,
      arsbUiAiStatus: body['arsb_ui_ai_status_enabled'] == true,
      scheduledReservations: ScheduledReservationsFlag.enabledFrom(body),
      sharedRoute: body['shared_route_enabled'] == true,
      pickupMove: body['pickup_move_enabled'] == true,
    );
  }

  /// Hands the ARSB switches to [flags] (the app-wide [ArsbRemoteFlags]).
  void applyArsbFlags([ArsbRemoteFlags? flags]) {
    (flags ?? ArsbRemoteFlags.I).apply(
      voiceCheckin: arsbVoiceCheckin,
      cardQueue: arsbCardQueue,
      driveReport: driveReport,
      livenessFeedback: arsbUiLiveness,
      aiStatusIndicator: arsbUiAiStatus,
    );
  }

  /// [raw] as a number to dial: an optional leading `+` and 2 to 15 digits
  /// (spaces, dashes, dots and brackets are dropped). Anything else is ''.
  static String dialable(Object? raw) {
    if (raw is! String) return '';
    final s = raw.replaceAll(RegExp(r'[\s\-.()]'), '');
    return RegExp(r'^\+?[0-9]{2,15}$').hasMatch(s) ? s : '';
  }

  /// [raw] as a routing base, or null unless it is an absolute http/https
  /// URL with a host (no query or fragment). Trailing slashes are stripped so
  /// `$base/route/v1/driving/` never doubles them.
  static String? normalizeRoutingBase(Object? raw) {
    if (raw is! String) return null;
    var s = raw.trim();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    if (s.isEmpty) return null;
    final uri = Uri.tryParse(s);
    if (uri == null) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    if (uri.host.isEmpty || uri.hasQuery || uri.hasFragment) return null;
    return s;
  }

  /// Accepts only absolute HTTPS URLs; APK downloads must not downgrade to
  /// cleartext HTTP.
  static String? normalizeHttpsUrl(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    return uri.toString();
  }

  static Map<String, String> _versions(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, String>{};
    raw.forEach((key, value) {
      if (key is String &&
          platformKeys.contains(key) &&
          value is String &&
          AppVersion.parse(value) != null) {
        out[key] = value.trim();
      }
    });
    return Map.unmodifiable(out);
  }
}

/// The one cached reader of [ClientConfig].
///
/// A successful answer is trusted for [ttl] (the server sends max-age=300).
/// A failed fetch — unreachable, non-200, timeout, a body that is not a JSON
/// object — never replaces the last good answer: routing keeps the server it
/// was told about, and before any answer it uses the compiled default. So
/// nothing changes until ops sets the keys. The same holds for the ARSB
/// switches: each good answer is handed to [ArsbRemoteFlags]; a failed fetch
/// leaves them as they were.
class ClientConfigService {
  ClientConfigService._();
  static final ClientConfigService I = ClientConfigService._();

  /// The public OSRM demo server, used until ops points the app elsewhere.
  static const String defaultRoutingBase = 'https://router.project-osrm.org';

  static const Duration ttl = Duration(minutes: 5);

  /// Reads the raw client-flags body. Tests swap it.
  @visibleForTesting
  static Future<Object?> Function() fetcher = _httpFetch;

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  ClientConfig? _last;
  DateTime? _freshUntil;
  String _lastMarket = '';
  Future<ClientConfig?>? _inFlight;

  /// The driver's market id for `?market_id=` (support / emergency numbers
  /// are per market); '' sends none. Tests swap it.
  @visibleForTesting
  static String Function() marketId = _authMarketId;

  static String _authMarketId() {
    try {
      return Get.find<AuthController>().driverMarketId.value.trim();
    } catch (_) {
      return '';
    }
  }

  static Uri _flagsUri(String market) {
    final base = Uri.parse(ApiConstants.clientFlagsEndpoint);
    return market.isEmpty
        ? base
        : base.replace(queryParameters: {'market_id': market});
  }

  static Future<Object?> _httpFetch() async {
    final res = await http
        .get(
          _flagsUri(marketId()),
          headers: const {'Accept': 'application/json'},
        )
        .timeout(const Duration(seconds: 5));
    if (res.statusCode != 200) {
      throw StateError('client-flags answered ${res.statusCode}');
    }
    return jsonDecode(res.body);
  }

  /// The last good answer this session, or null before one arrived.
  ClientConfig? get lastGood => _last;

  /// The OSRM base in force: the server's `routing_base_url`, else the
  /// compiled default. Synchronous, so a route request never waits on it.
  String get routingBase => _last?.routingBaseUrl ?? defaultRoutingBase;

  /// `<routingBase>/route/v1/driving/` — append `lng,lat;lng,lat?...`.
  String get osrmDrivingPrefix => '$routingBase/route/v1/driving/';

  /// The current config: cached while fresh, otherwise fetched. Never throws;
  /// on failure returns the last good answer (null if there never was one).
  Future<ClientConfig?> refresh() {
    final until = _freshUntil;
    if (_last != null &&
        until != null &&
        _lastMarket == marketId() &&
        clock().isBefore(until)) {
      return Future.value(_last);
    }
    return _inFlight ??= _load().whenComplete(() => _inFlight = null);
  }

  Future<ClientConfig?> _load() async {
    try {
      final market = marketId();
      final body = await fetcher();
      if (body is! Map) return _last; // malformed: keep what we had
      final config = ClientConfig.parse(body);
      _last = config;
      _lastMarket = market;
      _freshUntil = clock().add(ttl);
      // Listeners (Home) attach / detach here; one of them failing must not
      // cost the caller its config.
      try {
        config.applyArsbFlags();
      } catch (_) {}
      try {
        ScheduledReservationsFlag.I.apply(config.scheduledReservations);
      } catch (_) {}
      return config;
    } catch (_) {
      return _last;
    }
  }

  @visibleForTesting
  void resetForTests() {
    _last = null;
    _freshUntil = null;
    _inFlight = null;
    _lastMarket = '';
    marketId = _authMarketId;
    fetcher = _httpFetch;
    clock = DateTime.now;
  }
}
