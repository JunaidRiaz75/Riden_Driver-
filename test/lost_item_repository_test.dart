import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/models/lost_item.dart';
import 'package:riden_driver_app/services/lost_item_repository.dart';

class _Call {
  final String method;
  final Uri url;
  final String? body;
  _Call(this.method, this.url, this.body);
}

/// A repository over a fake transport: records requests, answers from [reply].
({LostItemRepository repo, List<_Call> calls}) _repo(
  Future<http.Response> Function(_Call call) reply,
) {
  final calls = <_Call>[];
  final repo = LostItemRepository(
    send: (method, url, {body}) {
      final c = _Call(method, url, body);
      calls.add(c);
      return reply(c);
    },
  );
  return (repo: repo, calls: calls);
}

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

const _threadJson = {
  'case_id': 'c1',
  'case_number': 'LI-0042',
  'ride_id': 'r1',
  'status': 'open',
  'description': 'Black wallet',
  'expires_at': '2026-10-05T12:00:00Z',
  'chat': {
    'enabled': true,
    'firebase_path': 'lost_items/r1',
    'database_url': 'https://riden-default-rtdb.firebaseio.com',
  },
  'messages': [
    {
      'id': 'm1',
      'sender_role': 'passenger',
      'text': 'Hi, I think I left my wallet',
      'timestamp': '2026-10-02T12:00:00Z',
    },
    {
      'id': 'm2',
      'sender_role': 'driver',
      'text': 'Let me check',
      'timestamp': '2026-10-02T12:01:00+00:00',
    },
  ],
};

void main() {
  group('GET /rides/{id}/lost-item parsing', () {
    test('parses the whole thread', () async {
      final t = _repo((_) async => _json(_threadJson));
      final c = await t.repo.fetch('r1');

      expect(t.calls.single.method, 'GET');
      expect(t.calls.single.url.path, endsWith('/rides/r1/lost-item'));
      expect(c.caseId, 'c1');
      expect(c.caseNumber, 'LI-0042');
      expect(c.rideId, 'r1');
      expect(c.status, 'open');
      expect(c.description, 'Black wallet');
      expect(c.expiresAt, DateTime.utc(2026, 10, 5, 12));
      expect(c.chat.enabled, isTrue);
      expect(c.chat.firebasePath, 'lost_items/r1');
      expect(c.chat.databaseUrl, 'https://riden-default-rtdb.firebaseio.com');
      expect(c.messages.map((m) => m.id), ['m1', 'm2']);
      expect(c.messages[0].isDriver, isFalse);
      expect(c.messages[1].isDriver, isTrue);
      expect(c.messages[1].timestamp, DateTime.utc(2026, 10, 2, 12, 1));
    });

    test(
      'a thread without a chat block is REST-only (chat disabled)',
      () async {
        final t = _repo((_) async => _json({..._threadJson, 'chat': null}));
        final c = await t.repo.fetch('r1');
        expect(c.chat.enabled, isFalse);
        expect(c.chat.databaseUrl, isNull);
      },
    );

    test('a null database_url stays null', () async {
      final t = _repo(
        (_) async => _json({
          ..._threadJson,
          'chat': {'enabled': true, 'database_url': null},
        }),
      );
      expect((await t.repo.fetch('r1')).chat.databaseUrl, isNull);
    });

    test('skips unusable messages instead of failing the thread', () async {
      final t = _repo(
        (_) async => _json({
          ..._threadJson,
          'messages': [
            'not a map',
            {'id': 'x', 'text': '', 'timestamp': '2026-10-02T12:00:00Z'},
            {'id': 'y', 'text': 'no time'},
            {
              'id': 'z',
              'sender_role': 'passenger',
              'text': 'ok',
              'timestamp': '2026-10-02T12:00:00Z',
            },
          ],
        }),
      );
      final c = await t.repo.fetch('r1');
      expect(c.messages.map((m) => m.id), ['z']);
    });

    test(
      'a status other than open is closed; unknown roles are the passenger',
      () async {
        final t = _repo(
          (_) async => _json({..._threadJson, 'status': 'resolved'}),
        );
        final c = await t.repo.fetch('r1');
        expect(c.isClosedAt(DateTime.utc(2026, 10, 2)), isTrue);
        expect(
          LostItemMessage.tryParse({
            'id': 'a',
            'sender_role': 'support',
            'text': 't',
            'timestamp': '2026-10-02T12:00:00Z',
          })!.isDriver,
          isFalse,
        );
      },
    );

    test('an open case past its expires_at is closed', () async {
      final t = _repo((_) async => _json(_threadJson));
      final c = await t.repo.fetch('r1');
      expect(c.isClosedAt(DateTime.utc(2026, 10, 4)), isFalse);
      expect(c.isClosedAt(DateTime.utc(2026, 10, 5, 12)), isTrue);
    });
  });

  group('timestamps', () {
    test('ISO with and without a zone designator', () {
      expect(
        parseLostItemTime('2026-10-02T12:00:00Z'),
        DateTime.utc(2026, 10, 2, 12),
      );
      expect(
        parseLostItemTime('2026-10-02T14:00:00+02:00'),
        DateTime.utc(2026, 10, 2, 12),
      );
      // The backend stores UTC and may omit the "Z": read it as UTC, not as
      // the phone's local time.
      expect(
        parseLostItemTime('2026-10-02T12:00:00'),
        DateTime.utc(2026, 10, 2, 12),
      );
      expect(
        parseLostItemTime('2026-10-02T12:00:00.250'),
        DateTime.utc(2026, 10, 2, 12, 0, 0, 250),
      );
    });

    test('epoch milliseconds and seconds, as numbers or strings', () {
      final ms = DateTime.utc(2026, 10, 2, 12).millisecondsSinceEpoch;
      expect(parseLostItemTime(ms), DateTime.utc(2026, 10, 2, 12));
      expect(parseLostItemTime(ms ~/ 1000), DateTime.utc(2026, 10, 2, 12));
      expect(parseLostItemTime('$ms'), DateTime.utc(2026, 10, 2, 12));
    });

    test('garbage is null', () {
      expect(parseLostItemTime(null), isNull);
      expect(parseLostItemTime(''), isNull);
      expect(parseLostItemTime('yesterday'), isNull);
    });

    test('a Realtime Database message parses with its push key as the id', () {
      final m = LostItemMessage.tryParse({
        'sender_role': 'driver',
        'text': 'on my way',
        'timestamp': 1790942400000,
      }, fallbackId: '-NpushKey');
      expect(m!.id, '-NpushKey');
      expect(m.isDriver, isTrue);
      expect(m.timestamp, DateTime.utc(2026, 10, 2, 12));
    });
  });

  group('error mapping', () {
    Future<LostItemFailure> thrown(
      LostItemRepository repo,
      Future<Object?> Function(LostItemRepository) call,
    ) async {
      try {
        await call(repo);
      } on LostItemFailure catch (f) {
        return f;
      }
      fail('expected a LostItemFailure');
    }

    test('404 -> notFound (no thread on this ride)', () async {
      final t = _repo((_) async => _json({'detail': 'No lost item case'}, 404));
      final f = await thrown(t.repo, (r) => r.fetch('r1'));
      expect(f.kind, LostItemFailureKind.notFound);
      expect(f.statusCode, 404);
    });

    test(
      '403 -> forbidden, using the app\'s wording not the API phrase',
      () async {
        final t = _repo(
          (_) async => _json({'detail': 'not a participant'}, 403),
        );
        final f = await thrown(t.repo, (r) => r.fetch('r1'));
        expect(f.kind, LostItemFailureKind.forbidden);
        expect(f.message, isNot(contains('participant')));
      },
    );

    test('401 -> unauthorized', () async {
      final t = _repo((_) async => _json({'detail': 'Invalid token'}, 401));
      final f = await thrown(t.repo, (r) => r.fetch('r1'));
      expect(f.kind, LostItemFailureKind.unauthorized);
    });

    test('409 -> closed, and the server\'s explanation is kept', () async {
      final t = _repo(
        (_) async => _json({'detail': 'This case is resolved'}, 409),
      );
      final f = await thrown(t.repo, (r) => r.sendMessage('r1', 'hi'));
      expect(f.kind, LostItemFailureKind.closed);
      expect(f.message, 'This case is resolved');
    });

    test('409 without a detail still says it is closed', () async {
      final t = _repo((_) async => http.Response('', 409));
      final f = await thrown(t.repo, (r) => r.sendMessage('r1', 'hi'));
      expect(f.kind, LostItemFailureKind.closed);
      expect(f.message, 'This chat is closed.');
    });

    test('429 -> rateLimited', () async {
      final t = _repo((_) async => _json({'detail': 'Slow down'}, 429));
      final f = await thrown(t.repo, (r) => r.sendMessage('r1', 'hi'));
      expect(f.kind, LostItemFailureKind.rateLimited);
      expect(f.message, 'Slow down');
    });

    test(
      '422 with a validation list (non-string detail) -> invalid, own wording',
      () async {
        final t = _repo(
          (_) async => _json({
            'detail': [
              {
                'loc': ['body', 'text'],
                'msg': 'too long',
              },
            ],
          }, 422),
        );
        final f = await thrown(t.repo, (r) => r.sendMessage('r1', 'hi'));
        expect(f.kind, LostItemFailureKind.invalid);
        expect(f.message, contains('500'));
      },
    );

    test('503 -> unavailable; other 5xx -> server', () async {
      var status = 503;
      final t = _repo((_) async => _json({'detail': 'firebase off'}, status));
      expect(
        (await thrown(t.repo, (r) => r.firebaseToken())).kind,
        LostItemFailureKind.unavailable,
      );
      status = 502;
      expect(
        (await thrown(t.repo, (r) => r.fetch('r1'))).kind,
        LostItemFailureKind.server,
      );
    });

    test('an HTML error page does not break the mapping', () async {
      final t = _repo(
        (_) async => http.Response('<html>Bad gateway</html>', 502),
      );
      final f = await thrown(t.repo, (r) => r.fetch('r1'));
      expect(f.kind, LostItemFailureKind.server);
    });

    test('a 200 that is not a JSON object -> server failure', () async {
      final t = _repo((_) async => http.Response('[]', 200));
      expect(
        (await thrown(t.repo, (r) => r.fetch('r1'))).kind,
        LostItemFailureKind.server,
      );
      final t2 = _repo((_) async => http.Response('oops', 200));
      expect(
        (await thrown(t2.repo, (r) => r.fetch('r1'))).kind,
        LostItemFailureKind.server,
      );
    });

    test(
      'timeouts, socket errors and dropped connections -> network',
      () async {
        for (final error in <Object>[
          TimeoutException('slow'),
          const SocketException('offline'),
          http.ClientException('reset'),
        ]) {
          final t = _repo((_) async => throw error);
          final f = await thrown(t.repo, (r) => r.fetch('r1'));
          expect(f.kind, LostItemFailureKind.network, reason: '$error');
        }
      },
    );

    test('fetchIfExists is null for 404, 403 and network failures', () async {
      for (final reply in <Future<http.Response> Function()>[
        () async => _json({'detail': 'none'}, 404),
        () async => _json({'detail': 'no'}, 403),
        () async => throw const SocketException('offline'),
      ]) {
        final t = _repo((_) => reply());
        expect(await t.repo.fetchIfExists('r1'), isNull);
      }
      final ok = _repo((_) async => _json(_threadJson));
      expect(await ok.repo.fetchIfExists('r1'), isNotNull);
    });
  });

  group('requests', () {
    test(
      'sendMessage POSTs {text} to /lost-item/message and returns the id',
      () async {
        final t = _repo((_) async => _json({'ok': true, 'id': 'msg-9'}));
        final id = await t.repo.sendMessage('r1', 'I have it');
        expect(id, 'msg-9');
        final c = t.calls.single;
        expect(c.method, 'POST');
        expect(c.url.path, endsWith('/rides/r1/lost-item/message'));
        expect(jsonDecode(c.body!), {'text': 'I have it'});
      },
    );

    test('resolve POSTs to /lost-item/resolve', () async {
      final t = _repo((_) async => _json({'ok': true, 'status': 'resolved'}));
      await t.repo.resolve('r1');
      expect(t.calls.single.method, 'POST');
      expect(t.calls.single.url.path, endsWith('/rides/r1/lost-item/resolve'));
      expect(t.calls.single.body, isNull);
    });

    test(
      'firebaseToken POSTs to /lost-item/firebase-token and parses it',
      () async {
        final t = _repo(
          (_) async => _json({
            'token': 'custom.jwt',
            'uid': 'driver-7',
            'expires_in': 3600,
            'database_url': 'https://x.firebaseio.com',
          }),
        );
        final tok = await t.repo.firebaseToken();
        expect(t.calls.single.method, 'POST');
        expect(t.calls.single.url.path, endsWith('/lost-item/firebase-token'));
        expect(tok.token, 'custom.jwt');
        expect(tok.uid, 'driver-7');
        expect(tok.expiresInSeconds, 3600);
        expect(tok.databaseUrl, 'https://x.firebaseio.com');
      },
    );

    test(
      'a token response with no token is a failure, not a silent null',
      () async {
        final t = _repo((_) async => _json({'uid': 'u', 'expires_in': 3600}));
        expect(t.repo.firebaseToken(), throwsA(isA<LostItemFailure>()));
      },
    );

    test('firebaseToken null database_url', () async {
      final t = _repo(
        (_) async => _json({
          'token': 't',
          'uid': 'u',
          'expires_in': 3600,
          'database_url': null,
        }),
      );
      expect((await t.repo.firebaseToken()).databaseUrl, isNull);
    });
  });
}
