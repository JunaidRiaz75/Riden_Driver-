import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/services/matching_hints_repository.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status);

void main() {
  test('the endpoint is GET /drivers/me/matching-hints', () {
    expect(HttpMatchingHintsRepository.endpoint.path, endsWith('/drivers/me/matching-hints'));
  });

  test('200 with hints', () async {
    Uri? asked;
    final r = HttpMatchingHintsRepository(
      get: (u) async {
        asked = u;
        return _json({
          'hints': [
            {'id': 'a', 'message': 'Busy near Kitsilano', 'zone_label': 'Kitsilano'},
          ],
        });
      },
    );
    final hints = (await r.fetch())!;
    expect(hints.single.zoneLabel, 'Kitsilano');
    expect(asked, HttpMatchingHintsRepository.endpoint);
  });

  test('404 (the endpoint is not live yet) is "no hints", not a failure', () async {
    expect(await HttpMatchingHintsRepository(get: (_) async => _json({}, 404)).fetch(), isEmpty);
  });

  test('an odd 200 body is "no hints"', () async {
    expect(await HttpMatchingHintsRepository(get: (_) async => _json({'x': 1})).fetch(), isEmpty);
  });

  for (final status in [401, 403, 500, 503]) {
    test('HTTP $status is a failed read (null): the screen keeps what it has', () async {
      expect(await HttpMatchingHintsRepository(get: (_) async => _json({}, status)).fetch(), isNull);
    });
  }

  test('invalid JSON and thrown errors are failed reads', () async {
    expect(await HttpMatchingHintsRepository(get: (_) async => http.Response('<html>', 200)).fetch(), isNull);
    expect(await HttpMatchingHintsRepository(get: (_) async => throw const FormatException('x')).fetch(), isNull);
  });
}
