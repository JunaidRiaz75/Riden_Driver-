import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/services/document_status_repository.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

final _now = DateTime(2026, 10, 4, 12);

void main() {
  final driverUrl = ApiConstants.driverDocumentsChecklistEndpoint;
  final vehiclesUrl = ApiConstants.myVehiclesAllEndpoint;
  String vehicleUrl(String id) => ApiConstants.vehicleDocumentsChecklistEndpoint(id);

  HttpDocumentStatusRepository repo(Map<String, http.Response Function()> routes, {List<String>? log, int maxVehicles = 8}) {
    return HttpDocumentStatusRepository(
      maxVehicles: maxVehicles,
      get: (uri) async {
        log?.add(uri.toString());
        final r = routes[uri.toString()];
        if (r == null) return _json({'detail': 'nope'}, 404);
        return r();
      },
    );
  }

  test('reads the driver checklist and every vehicle checklist', () async {
    final log = <String>[];
    final r = repo({
      driverUrl: () => _json({
        'documents': [
          {'key': 'drivers_license', 'label': "Driver's licence", 'expiry_date': '2026-10-16T23:59:59'},
          {'key': 'police_check', 'label': 'Police check', 'expiry_date': null},
        ],
      }),
      vehiclesUrl: () => _json({
        'items': [
          {'id': 'v1'},
          {'id': 'v2'},
        ],
      }),
      vehicleUrl('v1'): () => _json({
        'documents': [
          {'key': 'insurance', 'label': 'Insurance', 'expiry_date': '2026-10-20'},
        ],
      }),
      vehicleUrl('v2'): () => _json({
        'documents': [
          {'key': 'registration', 'label': 'Registration', 'expiry_date': '2027-01-01'},
        ],
      }),
    }, log: log);
    final out = (await r.fetch(now: _now))!;
    expect(out.map((s) => '${s.vehicleId ?? '-'}:${s.type}'), ['-:drivers_license', 'v1:insurance', 'v2:registration']);
    expect(out.first.daysRemaining, 12);
    expect(log, [driverUrl, vehiclesUrl, vehicleUrl('v1'), vehicleUrl('v2')]);
  });

  test('it asks the real endpoints, not the brief\'s /drivers/me/documents/status', () async {
    final log = <String>[];
    await repo({driverUrl: () => _json({'documents': []})}, log: log).fetch(now: _now);
    expect(log.any((u) => u.contains('/drivers/me/documents/status')), isFalse);
    expect(log.first, endsWith('/drivers/documents/checklist'));
  });

  test('a failed driver checklist fails the read (the caller keeps what it had)', () async {
    expect(await repo({driverUrl: () => _json({}, 500)}).fetch(now: _now), isNull);
    expect(await repo({driverUrl: () => http.Response('<html>', 200)}).fetch(now: _now), isNull);
    expect(await repo({}).fetch(now: _now), isNull);
  });

  test('a failing garage lookup still returns the driver documents', () async {
    final out = await repo({
      driverUrl: () => _json({
        'documents': [
          {'key': 'a', 'expiry_date': '2026-10-10'},
        ],
      }),
      vehiclesUrl: () => _json({}, 500),
    }).fetch(now: _now);
    expect(out!.single.type, 'a');
  });

  test('a vehicle that cannot be read is skipped, the others count', () async {
    final out = await repo({
      driverUrl: () => _json({'documents': []}),
      vehiclesUrl: () => _json({
        'items': [
          {'id': 'v1'},
          {'id': 'v2'},
        ],
      }),
      vehicleUrl('v1'): () => _json({}, 500),
      vehicleUrl('v2'): () => _json({
        'documents': [
          {'key': 'insurance', 'expiry_date': '2026-10-09'},
        ],
      }),
    }).fetch(now: _now);
    expect(out!.single.vehicleId, 'v2');
  });

  test('a long garage is capped', () async {
    final log = <String>[];
    await repo(
      {
        driverUrl: () => _json({'documents': []}),
        vehiclesUrl: () => _json({
          'items': [for (var i = 0; i < 20; i++) {'id': 'v$i'}],
        }),
      },
      log: log,
      maxVehicles: 3,
    ).fetch(now: _now);
    expect(log.length, 2 + 3);
  });

  test('odd bodies yield nothing rather than errors', () async {
    final out = await repo({
      driverUrl: () => _json({'documents': 'nope'}),
      vehiclesUrl: () => _json(['x']),
    }).fetch(now: _now);
    expect(out, isEmpty);
  });
}
