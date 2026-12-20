// Server-fed ARSB cards (gaps contract, Driver app 2): GET /drivers/me/cards
// and `driver_card` socket frames go into the ArsbCardQueue by kind, deduped
// by id and dropped when expired. Flag off or a 404: nothing.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/arsb_card_queue.dart';
import 'package:riden_driver_app/services/driver_cards_feed.dart';

Map<String, dynamic> _card(
  String id,
  String kind, {
  String title = 'Thrust is up',
  String? expires,
  Map<String, dynamic>? action,
}) => {
  'id': id,
  'kind': kind,
  'priority': 5,
  'eyebrow': 'ARSB · thrust',
  'title': title,
  'body': 'Head to Downtown',
  'badge': 'x1.8',
  'money': null,
  'expires_at': expires,
  'action': action,
};

String _in(Duration d) => DateTime.now().add(d).toUtc().toIso8601String();
String _body(List<Map<String, dynamic>> cards) => jsonEncode({'cards': cards});

class _FakeAuth extends GetxController implements AuthController {
  @override
  final RxBool isOnline = false.obs;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  late ArsbCardQueue queue;
  late List<(double?, double?)> reads;
  late String? answer;
  late DateTime now;

  setUp(() {
    FeatureFlags.arsbCardQueue = true;
    queue = ArsbCardQueue(haptic: (_) {}, timer: (d, f) => Timer(d, f));
    reads = [];
    answer = _body([]);
    now = DateTime(2026, 10, 22, 12);
    DriverCardsFeed.queue = () => queue;
    DriverCardsFeed.clock = () => now;
    DriverCardsFeed.position = () => (lat: 49.28, lng: -123.12);
    DriverCardsFeed.fetcher = (lat, lng) async {
      reads.add((lat, lng));
      return answer;
    };
  });

  tearDown(() {
    DriverCardsFeed.I.resetForTests();
    FeatureFlags.resetForTests();
    queue.dispose();
    Get.reset();
  });

  group('parsing', () {
    test('the contract shape, kinds snake_case', () {
      final cards = DriverCard.parseList(
        _body([
          _card('a', 'anomaly'),
          _card('t', 'thrust'),
          _card('b', 'brief'),
          _card('n', 'next_ride'),
        ]),
      );
      expect(cards.map((c) => c.kind), [
        ArsbCardKind.anomaly,
        ArsbCardKind.thrust,
        ArsbCardKind.brief,
        ArsbCardKind.nextRide,
      ]);
      expect(cards[1].badge, 'x1.8');
      expect(cards[1].money, isNull);
    });

    test('junk is dropped: no id, unknown kind, empty, expired, not a map', () {
      final cards = DriverCard.parseList(
        jsonEncode({
          'cards': [
            _card('', 'thrust'),
            _card('x', 'mystery'),
            {..._card('y', 'thrust', title: ''), 'body': ''},
            _card('z', 'thrust', expires: _in(const Duration(seconds: -5))),
            'nope',
            _card('ok', 'thrust'),
          ],
        }),
      );
      expect(cards.single.id, 'ok');
    });

    test('bad bodies give no cards', () {
      expect(DriverCard.parseList('not json'), isEmpty);
      expect(DriverCard.parseList('{"detail":"Not Found"}'), isEmpty);
      expect(DriverCard.parseList('{"cards": null}'), isEmpty);
    });

    test('action keeps type and label; no label, no action', () {
      final c = DriverCard.tryParse(
        _card('a', 'anomaly', action: {
          'type': 'open_sos',
          'label': 'Get help',
          'params': {'ride_id': 'r1'},
        }),
      )!;
      expect(c.action!.type, 'open_sos');
      expect(c.action!.label, 'Get help');
      expect(
        DriverCard.tryParse(_card('a', 'anomaly', action: {'type': 'x'}))!.action,
        isNull,
      );
    });
  });

  group('refresh', () {
    test('queues each card by kind and sends the position', () async {
      answer = _body([_card('t1', 'thrust'), _card('a1', 'anomaly')]);
      await DriverCardsFeed.I.refresh();
      expect(reads, [(49.28, -123.12)]);
      expect(queue.all.map((c) => c.kind), [
        ArsbCardKind.anomaly,
        ArsbCardKind.thrust,
      ]);
      expect(queue.front!.kind, ArsbCardKind.anomaly);
    });

    test('no position: no query', () async {
      DriverCardsFeed.position = () => null;
      await DriverCardsFeed.I.refresh();
      expect(reads, [(null, null)]);
    });

    test('ttl: a second read inside 60 s is skipped; force and later reads go',
        () async {
      await DriverCardsFeed.I.refresh();
      await DriverCardsFeed.I.refresh();
      expect(reads, hasLength(1));
      await DriverCardsFeed.I.refresh(force: true);
      expect(reads, hasLength(2));
      now = now.add(const Duration(seconds: 61));
      await DriverCardsFeed.I.refresh();
      expect(reads, hasLength(3));
    });

    test('dedupe by id: the same card is not queued again, even after swipe',
        () async {
      answer = _body([_card('t1', 'thrust')]);
      await DriverCardsFeed.I.refresh();
      queue.dismissFront();
      expect(queue.all, isEmpty);
      await DriverCardsFeed.I.refresh(force: true);
      expect(queue.all, isEmpty);
    });

    test('a 404 / failure queues nothing', () async {
      answer = null;
      await DriverCardsFeed.I.refresh();
      expect(queue.all, isEmpty);
      DriverCardsFeed.fetcher = (_, _) async => throw StateError('boom');
      await DriverCardsFeed.I.refresh(force: true);
      expect(queue.all, isEmpty);
    });

    test('flag off: no read at all', () async {
      FeatureFlags.arsbCardQueue = false;
      await DriverCardsFeed.I.refresh();
      expect(reads, isEmpty);
    });
  });

  group('driver_card frames', () {
    test('queued by kind, once per id', () {
      DriverCardsFeed.I.onFrame({..._card('b1', 'brief'), 'event': 'driver_card'});
      DriverCardsFeed.I.onFrame({..._card('b1', 'brief'), 'event': 'driver_card'});
      expect(queue.all, hasLength(1));
      expect(queue.all.single.kind, ArsbCardKind.brief);
    });

    test('expired and unknown frames are ignored; flag off too', () {
      DriverCardsFeed.I.onFrame(
        _card('e', 'thrust', expires: _in(const Duration(seconds: -1))),
      );
      DriverCardsFeed.I.onFrame(_card('u', 'whatever'));
      expect(queue.all, isEmpty);
      FeatureFlags.arsbCardQueue = false;
      DriverCardsFeed.I.onFrame(_card('t', 'thrust'));
      expect(queue.all, isEmpty);
    });

    test('a queued card leaves by itself once it expires', () {
      DriverCardsFeed.I.onFrame(
        _card('s', 'thrust', expires: _in(const Duration(seconds: 30))),
      );
      expect(queue.contains('driver-card-s'), isTrue);
    });
  });

  group('actions', () {
    test('open_sos, open_documents run their hook and close the card', () {
      final ran = <String>[];
      DriverCardsFeed.openSos = () => ran.add('sos');
      DriverCardsFeed.openDocuments = () => ran.add('docs');
      DriverCardsFeed.I.onFrame(_card('a', 'anomaly', action: {
        'type': 'open_sos',
        'label': 'Get help',
        'params': {'ride_id': 'r1'},
      }));
      DriverCardsFeed.I.onFrame(_card('d', 'brief', action: {
        'type': 'open_documents',
        'label': 'Open documents',
      }));
      queue.front!.actions.single.onPressed();
      expect(ran, ['sos']);
      expect(queue.contains('driver-card-a'), isFalse);
      queue.front!.actions.single.onPressed();
      expect(ran, ['sos', 'docs']);
    });

    test('open_map and unknown types only close the card', () {
      final ran = <String>[];
      DriverCardsFeed.openSos = () => ran.add('sos');
      DriverCardsFeed.openDocuments = () => ran.add('docs');
      DriverCardsFeed.I.onFrame(_card('m', 'thrust', action: {
        'type': 'open_map',
        'label': 'Show map',
      }));
      queue.front!.actions.single.onPressed();
      expect(ran, isEmpty);
      expect(queue.all, isEmpty);
    });

    test('no action: no button', () {
      DriverCardsFeed.I.onFrame(_card('p', 'brief'));
      expect(queue.front!.actions, isEmpty);
    });
  });

  group('go-online and resume', () {
    test('going online reads the feed; resume reads again after the ttl', () async {
      final auth = Get.put<AuthController>(_FakeAuth());
      DriverCardsFeed.I.attach();
      expect(reads, isEmpty);
      auth.isOnline.value = true;
      await pumpEventQueue();
      expect(reads, hasLength(1));
      DriverCardsFeed.I.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(reads, hasLength(1)); // inside the ttl
      now = now.add(const Duration(seconds: 90));
      DriverCardsFeed.I.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(reads, hasLength(2));
    });

    test('resume while offline reads nothing; flag off never attaches',
        () async {
      Get.put<AuthController>(_FakeAuth());
      DriverCardsFeed.I.attach();
      DriverCardsFeed.I.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(reads, isEmpty);
      DriverCardsFeed.I.resetForTests();
      FeatureFlags.arsbCardQueue = false;
      DriverCardsFeed.I.attach();
      (Get.find<AuthController>() as _FakeAuth).isOnline.value = true;
      await pumpEventQueue();
      expect(reads, isEmpty);
    });
  });
}
