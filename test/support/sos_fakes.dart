// A DriverSos wired to an in-memory server, for widget / router / car tests
// that need the SOS in a given state without the HTTP client zone.

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/driver_sos.dart';
import 'package:riden_driver_app/services/driver_sos.dart';
import 'package:riden_driver_app/services/driver_sos_api.dart';

import 'fake_timers.dart';

class FakeSosServer {
  FakeSosServer(this.clock);

  final FakeClock clock;

  /// "METHOD /path" -> status + body. Unknown routes answer 404 Not Found.
  final Map<String, (int, Object?)> routes = {};
  final List<String> calls = [];

  /// JSON bodies of the POSTs, keyed like [calls].
  final List<(String, Map<String, dynamic>)> posted = [];

  static String path(String url) => Uri.parse(url).path;

  Map<String, dynamic> incident({
    String status = 'open',
    bool acknowledged = false,
    bool canCancel = true,
    int cancelSeconds = 60,
  }) =>
      {
        'id': 'inc-1',
        'status': status,
        'acknowledged': acknowledged,
        'assigned': acknowledged,
        'can_cancel': canCancel,
        'cancel_until':
            clock.now.add(Duration(seconds: cancelSeconds)).toIso8601String(),
        'location_interval_s': 5,
        'message': "Riden safety team alerted. Stay where it's safe.",
      };

  /// POST /driver/sos answers a new open incident.
  void acceptAlerts({bool acknowledged = false, bool canCancel = true}) {
    routes['POST ${path(ApiConstants.driverSosEndpoint)}'] = (
      201,
      {
        'success': true,
        'incident_id': 'inc-1',
        'incident': incident(acknowledged: acknowledged, canCancel: canCancel),
        'cancel_window_s': 60,
      }
    );
  }

  Future<http.Response> _answer(String method, Uri url) async {
    final key = '$method ${url.path}';
    calls.add(key);
    final r = routes[key];
    if (r == null) return http.Response(jsonEncode({'detail': 'Not Found'}), 404);
    return http.Response(jsonEncode(r.$2), r.$1);
  }

  DriverSosApi api() => DriverSosApi(
        post: (url, {body, timeout = DriverSosApi.callTimeout}) {
          if (body is String) {
            posted.add(('POST ${url.path}', jsonDecode(body) as Map<String, dynamic>));
          }
          return _answer('POST', url);
        },
        get: (url, {timeout = DriverSosApi.callTimeout}) => _answer('GET', url),
      );
}

/// A controller on [server]: timers fire only by hand, nothing dials.
DriverSos fakeSos(
  FakeSosServer server,
  FakeTimers timers, {
  List<String>? dialed,
}) =>
    DriverSos(
      api: server.api(),
      timers: timers.create,
      clock: server.clock.call,
      locate: ({required bool fresh}) async =>
          const SosFix(latitude: 49.28, longitude: -123.12, accuracyM: 10),
      emergencyNumber: () async => '911',
      dialer: (n) async {
        dialed?.add(n);
        return true;
      },
      currentRideId: () => null,
      signedIn: () => true,
      observeLifecycle: false,
    );
