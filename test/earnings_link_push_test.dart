// monthly_statement / cancellation_comp pushes (gaps contract, Driver app 5):
// the `deep_link` (riden-driver://earnings/statement/{id} | .../records)
// routes to the statement / the trip records list.

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/earnings_record_push.dart';
import 'package:riden_driver_app/services/earnings_records_repository.dart';
import 'package:riden_driver_app/services/notification_router.dart';

Map<String, dynamic> _statement({String id = '2026-09', Object? link = _use}) => {
  'type': 'monthly_statement',
  if (!identical(link, _gone))
    'deep_link': identical(link, _use) ? 'riden-driver://earnings/statement/$id' : link,
};

Map<String, dynamic> _comp({Object? link = _use}) => {
  'type': 'cancellation_comp',
  'ride_id': 'r1',
  if (!identical(link, _gone))
    'deep_link': identical(link, _use) ? 'riden-driver://earnings/records' : link,
};

class _Marker {
  const _Marker(this.name);
  final String name;
}

const Object _use = _Marker('use');
const Object _gone = _Marker('gone');

void main() {
  late List<DateTime> statements;
  late int records;
  late int refreshed;
  late List<(String, String)> notices;

  setUp(() {
    EarningsRecordPush.resetForTests();
    statements = [];
    records = 0;
    refreshed = 0;
    notices = [];
    EarningsRecordPush.openStatement = statements.add;
    EarningsRecordPush.openRecords = () => records++;
    EarningsRecordPush.refreshEarnings = () => refreshed++;
    EarningsRecordPush.notice = (t, m) => notices.add((t, m));
  });
  tearDown(EarningsRecordPush.resetForTests);

  RemoteMessage msg(Map<String, dynamic> d, {String? title, String? body, String? id}) =>
      RemoteMessage(
        messageId: id,
        data: d,
        notification: title == null && body == null
            ? null
            : RemoteNotification(title: title, body: body),
      );

  group('linkOf', () {
    test('statement link carries its id', () {
      final l = EarningsRecordPush.linkOf(_statement(id: 'st-77'))!;
      expect(l.isStatement, isTrue);
      expect(l.id, 'st-77');
    });

    test('records link', () {
      expect(EarningsRecordPush.linkOf(_comp())!.isStatement, isFalse);
    });

    test('no / foreign deep link: the type decides', () {
      expect(EarningsRecordPush.linkOf(_statement(link: _gone))!.isStatement, isTrue);
      expect(EarningsRecordPush.linkOf(_comp(link: _gone))!.isStatement, isFalse);
      expect(
        EarningsRecordPush.linkOf(_statement(link: 'https://evil.example/x'))!.isStatement,
        isTrue,
      );
      expect(EarningsRecordPush.linkOf(_comp(link: 'riden-driver://other/x'))!.isStatement,
          isFalse);
    });

    test('other pushes are not link pushes', () {
      expect(EarningsRecordPush.isLinkKind({'type': 'earnings_adjusted'}), isFalse);
      expect(EarningsRecordPush.linkOf({'type': 'tip_received'}), isNull);
    });
  });

  group('statementMonth', () {
    final now = DateTime(2026, 10, 3);
    test('id yyyy-MM, a date, or a month key', () {
      expect(EarningsRecordPush.statementMonth({}, '2026-09', now: now), DateTime(2026, 9, 1));
      expect(EarningsRecordPush.statementMonth({}, '2026-08-31', now: now), DateTime(2026, 8, 1));
      expect(EarningsRecordPush.statementMonth({'month': '2026-07'}, 'x', now: now),
          DateTime(2026, 7, 1));
    });

    test('an id that is not a date: last month (January wraps to December)', () {
      expect(EarningsRecordPush.statementMonth({}, 'st-77', now: now), DateTime(2026, 9, 1));
      expect(EarningsRecordPush.statementMonth({}, null, now: DateTime(2027, 1, 2)),
          DateTime(2026, 12, 1));
    });
  });

  group('through the router', () {
    test('tap on a statement push opens the statement and refreshes', () {
      expect(NotificationRouter.handle(msg(_statement()), opened: true), isTrue);
      expect(statements, [DateTime(2026, 9, 1)]);
      expect(records, 0);
      expect(refreshed, 1);
      expect(notices, isEmpty);
    });

    test('cold start opens it too', () {
      NotificationRouter.handle(msg(_comp()), coldStart: true);
      expect(records, 1);
      expect(statements, isEmpty);
    });

    test('foreground: a notice with the push words, nothing opened', () {
      NotificationRouter.handle(
        msg(_statement(), title: 'September statement', body: 'Ready to view'),
      );
      expect(notices, [('September statement', 'Ready to view')]);
      expect(statements, isEmpty);
      expect(refreshed, 1);
    });

    test('foreground without words: a plain notice per kind', () {
      NotificationRouter.handle(msg(_statement()));
      NotificationRouter.handle(msg(_comp()));
      expect(notices.map((n) => n.$1), [
        'Your statement is ready',
        'Cancellation compensation',
      ]);
    });

    test('the notice and the tap of one push are both handled once each', () {
      NotificationRouter.handle(msg(_comp(), id: 'm1'));
      NotificationRouter.handle(msg(_comp(), id: 'm1'));
      NotificationRouter.handle(msg(_comp(), id: 'm1'), opened: true);
      NotificationRouter.handle(msg(_comp(), id: 'm1'), opened: true);
      expect(notices, hasLength(1));
      expect(records, 1);
    });

    test('a bell row opens it', () {
      expect(NotificationRouter.openFromData(_statement(id: '2026-06')), isTrue);
      expect(statements, [DateTime(2026, 6, 1)]);
      expect(NotificationRouter.openFromData(_comp()), isTrue);
      expect(records, 1);
    });

    test('the records list re-reads', () {
      final before = EarningsRecordsRepository.changes.value;
      NotificationRouter.handle(msg(_comp()), opened: true);
      expect(EarningsRecordsRepository.changes.value, before + 1);
    });
  });
}
