// Driver airport queue (Phase K Item 9 F4): GET /airport-queue/me decides
// whether the pill shows; check-in / leave go to the existing routes.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/screens/airport_queue/airport_queue_screen.dart';
import 'package:riden_driver_app/services/airport_queue_service.dart';

http.Response _json(Object body, [int code = 200]) => http.Response(jsonEncode(body), code);

const _zone = {'id': 'z1', 'name': 'YVR', 'airport_fee': 4.0};
Map<String, dynamic> _entry({int pos = 3, int ahead = 2, String status = 'waiting'}) => {
      'id': 'e1',
      'airport_zone_id': 'z1',
      'zone_name': 'YVR',
      'queue_position': pos,
      'ahead': ahead,
      'status': status,
      'checked_in_at': '2026-10-10T12:00:00',
    };

Widget _app(Widget home) => ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (context, child) => GetMaterialApp(theme: ThemeData.dark(), home: home),
    );

void main() {
  final svc = AirportQueueService.I;
  late Map<String, dynamic>? me;
  late int meCode;
  late List<String> calls;

  setUp(() {
    me = {'zone': null, 'entry': null};
    meCode = 200;
    calls = [];
    svc.locate = () async => (lat: 49.19, lng: -123.18);
    svc.get = (u) async {
      calls.add('GET ${u.path}?${u.query}');
      return meCode == 200 ? _json(me!) : _json({'detail': 'Not Found'}, meCode);
    };
    svc.post = (u) async {
      calls.add('POST ${u.path}');
      me = {'zone': _zone, 'entry': _entry(pos: 1, ahead: 0)};
      return _json({'queue_position': 1});
    };
    svc.delete = (u) async {
      calls.add('DELETE ${u.path}');
      me = {'zone': _zone, 'entry': null};
      return _json({'status': 'removed'});
    };
  });

  tearDown(() {
    svc.resetForTest();
    Get.reset();
  });

  group('parsing & wording', () {
    test('status parses zone and entry', () {
      final s = AirportQueueStatus.fromJson({'zone': _zone, 'entry': _entry()});
      expect(s.zone!.id, 'z1');
      expect(s.spot!.position, 3);
      expect(s.spot!.ahead, 2);
      expect(s.spot!.checkedInAt!.isUtc, isTrue);
      expect(s.visible, isTrue);
      expect(AirportQueueStatus.fromJson({'zone': null, 'entry': null}).visible, isFalse);
      expect(AirportQueueStatus.fromJson('junk').visible, isFalse);
    });

    test('position and wait lines', () {
      final s = AirportQueueSpot.fromJson(_entry())!;
      expect(airportPositionLabel(s), '2 drivers ahead of you');
      expect(airportPositionLabel(AirportQueueSpot.fromJson(_entry(ahead: 1))!), '1 driver ahead of you');
      expect(airportPositionLabel(AirportQueueSpot.fromJson(_entry(ahead: 0))!), "You're next in line");
      expect(airportWaitLabel(s, DateTime.utc(2026, 10, 10, 12, 25)), 'Waiting 25 min');
      expect(airportWaitLabel(s, DateTime.utc(2026, 10, 10, 13, 5)), 'Waiting 1 h 5 min');
    });

    test('server detail wins in errors', () {
      expect(airportErrorMessage(_json({'detail': 'Driver is already in the queue.'}, 400)),
          'Driver is already in the queue.');
      expect(airportErrorMessage(http.Response('', 409)), contains('closed'));
    });
  });

  group('service', () {
    test('sends the position and hides on a 404 (older server)', () async {
      me = {'zone': _zone, 'entry': null};
      await svc.refresh();
      expect(svc.status.value.visible, isTrue);
      expect(calls.single, contains('/airport-queue/me?lat=49.190000&lng=-123.180000'));

      meCode = 404;
      await svc.refresh();
      expect(svc.status.value.visible, isFalse);
    });

    test('check-in and leave hit the existing routes, then re-read', () async {
      expect(await svc.checkIn('z1'), isNull);
      expect(calls, contains('POST /airport-queue/z1/check-in'));
      expect(svc.status.value.spot!.position, 1);

      expect(await svc.leave('z1'), isNull);
      expect(calls, contains('DELETE /airport-queue/z1'));
      expect(svc.status.value.spot, isNull);
    });

    test('a refused check-in returns the server message', () async {
      svc.post = (u) async => _json({'detail': 'This airport zone is not active.'}, 409);
      expect(await svc.checkIn('z1'), 'This airport zone is not active.');
    });
  });

  group('UI', () {
    testWidgets('pill hidden outside a zone, shown inside', (tester) async {
      await tester.pumpWidget(_app(const Scaffold(body: Center(child: AirportQueuePill()))));
      await tester.pump();
      expect(find.byKey(const ValueKey('airport_queue_pill')), findsNothing);

      me = {'zone': _zone, 'entry': null};
      await svc.refresh();
      await tester.pump();
      expect(find.text('YVR · Join the queue'), findsOneWidget);

      await tester.pumpWidget(const SizedBox()); // stop the poll timer
    });

    testWidgets('screen: join, see the position, leave', (tester) async {
      me = {'zone': _zone, 'entry': null};
      await tester.pumpWidget(_app(const AirportQueueScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('airport_queue_join')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('airport_queue_position')), findsOneWidget);
      expect(find.text('#1'), findsOneWidget);
      expect(find.text("You're next in line"), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('airport_queue_leave')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('airport_queue_join')), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });
  });
}
