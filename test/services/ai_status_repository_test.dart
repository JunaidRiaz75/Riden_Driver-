import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/models/ai_supervision_status.dart';
import 'package:riden_driver_app/services/ai_status_repository.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  HttpAiStatusRepository repo(Future<http.Response> Function(Uri) send) =>
      HttpAiStatusRepository(send: send);

  test('the endpoint is the driver-readable /status/ai, not the admin-only /ops/ai-status', () {
    expect(kAiStatusPath, '/status/ai');
    final path = HttpAiStatusRepository().endpoint.path;
    expect(path, endsWith('/status/ai'));
    expect(path, isNot(contains('/ops/ai-status')));
  });

  test('the request goes to /status/ai and reads {ai_enabled, message}', () async {
    final asked = <Uri>[];
    final r = repo((u) async {
      asked.add(u);
      return _json({'ai_enabled': false, 'message': 'AI ride supervision is paused.'});
    });
    expect((await r.fetch())!.state, AiSupervisionState.manual);
    expect(asked, hasLength(1));
    expect(asked.single.path, endsWith('/status/ai'));
    expect(asked.single.path, isNot(contains('/ops/ai-status')));

    final active = repo((u) async => _json({'ai_enabled': true, 'message': null}));
    expect((await active.fetch())!.state, AiSupervisionState.active);
  });

  test('200 with the real shape', () async {
    Uri? asked;
    final r = repo((u) async {
      asked = u;
      return _json({'enabled': true, 'effective': false});
    });
    expect((await r.fetch())!.state, AiSupervisionState.manual);
    expect(asked, r.endpoint);
  });

  test('200 with the brief shape', () async {
    final r = repo((_) async => _json({'ai_enabled': true}));
    expect((await r.fetch())!.state, AiSupervisionState.active);
  });

  for (final status in [401, 403, 404, 500, 503]) {
    test('HTTP $status is unknown (null), never an error', () async {
      final r = repo((_) async => _json({'detail': 'x'}, status));
      expect(await r.fetch(), isNull);
    });
  }

  test('an unreadable 200 body is unknown', () async {
    expect(await repo((_) async => http.Response('<html>', 200)).fetch(), isNull);
    expect(await repo((_) async => _json({'hello': 'world'})).fetch(), isNull);
  });

  test('a thrown error or a timeout is unknown', () async {
    expect(await repo((_) async => throw const FormatException('x')).fetch(), isNull);
    expect(
      await repo((_) => Future<http.Response>.error(TimeoutException('slow'))).fetch(),
      isNull,
    );
  });
}
