// Deadhead Shield ("long drive back") advice: parsing the server's answer and
// the service's fetch rules (one read per offer, 2.5 s cap, late answers
// dropped; trip read once + at most one refresh; every failure = nothing).

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/models/deadhead_advice.dart';
import 'package:riden_driver_app/services/deadhead_advice_service.dart';

Map<String, dynamic> shown({
  String verdict = 'caution',
  List<Map<String, dynamic>>? strategy,
}) => {
  'shown': true,
  'verdict': verdict,
  'headline': 'Quiet drop-off · ~38 km back empty',
  'detail': r'C$52/h for the trip → about C$21/h with the drive back.',
  'disclaimer': 'Estimate only · you decide',
  'numbers': {
    'return_km': 38.2,
    'return_min': 34,
    'net_hourly_trip': 52.1,
    'net_hourly_with_return': 21.4,
    'backhaul_pct': 32,
    'demand_score': 0.32,
    'currency': 'CAD',
  },
  'strategy':
      strategy ??
      [
        {
          'kind': 'airport_queue',
          'name': 'Winnipeg airport queue',
          'distance_km': 27,
          'note': '3 drivers waiting',
          'thrust': null,
        },
      ],
  'source': 'template',
};

/// A fake GET that records each URL and answers from [answer].
class FakeGet {
  FakeGet(this.answer);
  Future<http.Response> Function(Uri url) answer;
  final urls = <Uri>[];
  Future<http.Response> call(Uri url, Duration timeout) {
    urls.add(url);
    return answer(url);
  }
}

/// UTF-8 bytes with no charset header, as a strict server might send.
http.Response ok(Object body) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

void main() {
  tearDown(() {
    ArsbUiFlags.resetForTests();
    DeadheadAdviceService.resetForTests();
  });

  group('DeadheadAdvice.tryParse', () {
    test('shown:false and non-objects show nothing', () {
      expect(DeadheadAdvice.tryParse({'shown': false}), isNull);
      expect(DeadheadAdvice.tryParse({}), isNull);
      expect(DeadheadAdvice.tryParse(null), isNull);
      expect(DeadheadAdvice.tryParse('shown'), isNull);
      expect(DeadheadAdvice.tryParse([shown()]), isNull);
      expect(DeadheadAdvice.tryParse({...shown(), 'shown': 'true'}), isNull);
    });

    test('a full caution answer', () {
      final a = DeadheadAdvice.tryParse(shown())!;
      expect(a.verdict, DeadheadVerdict.caution);
      expect(a.headline, 'Quiet drop-off · ~38 km back empty');
      expect(a.detail, contains(r'C$21/h'));
      expect(a.disclaimer, 'Estimate only · you decide');
      expect(a.source, 'template');
      expect(a.numbers.returnKm, 38.2);
      expect(a.numbers.returnMin, 34);
      expect(a.numbers.netHourlyTrip, 52.1);
      expect(a.numbers.netHourlyWithReturn, 21.4);
      expect(a.numbers.backhaulPct, 32);
      expect(a.numbers.demandScore, 0.32);
      expect(a.numbers.currency, 'CAD');
      expect(a.strategy, hasLength(1));
      final o = a.strategy.single;
      expect(o.isAirportQueue, isTrue);
      expect(o.name, 'Winnipeg airport queue');
      expect(o.distanceKm, 27);
      expect(o.note, '3 drivers waiting');
      expect(o.thrust, isNull);
    });

    test('strong_caution', () {
      expect(
        DeadheadAdvice.tryParse(shown(verdict: 'strong_caution'))!.verdict,
        DeadheadVerdict.strongCaution,
      );
    });

    test('an unknown or missing verdict shows nothing', () {
      expect(DeadheadAdvice.tryParse(shown(verdict: 'danger')), isNull);
      expect(DeadheadAdvice.tryParse(shown(verdict: 'CAUTION')), isNull);
      expect(DeadheadAdvice.tryParse({...shown()}..remove('verdict')), isNull);
    });

    test('no headline shows nothing', () {
      expect(DeadheadAdvice.tryParse({...shown()}..remove('headline')), isNull);
      expect(DeadheadAdvice.tryParse({...shown(), 'headline': '  '}), isNull);
    });

    test('missing optional fields fall back, never throw', () {
      final a = DeadheadAdvice.tryParse({
        'shown': true,
        'verdict': 'caution',
        'headline': 'Long drive back',
        'numbers': 'garbage',
        'strategy': {'not': 'a list'},
      })!;
      expect(a.detail, '');
      expect(a.disclaimer, '');
      expect(a.source, 'template');
      expect(a.numbers.returnKm, isNull);
      expect(a.numbers.currency, isNull);
      expect(a.strategy, isEmpty);
    });

    test('strategy entries: bad ones skipped, thrust only when set', () {
      final a = DeadheadAdvice.tryParse(
        shown(
          strategy: [
            {
              'kind': 'zone',
              'name': 'North End',
              'distance_km': 22.4,
              'thrust': 1.3,
            },
            {'kind': 'zone', 'name': ''},
            {'kind': 'area'},
            {
              'kind': 'mystery',
              'name': 'Kildonan',
              'distance_km': 'far',
              'thrust': 0,
            },
          ],
        ),
      )!;
      expect(a.strategy.map((o) => o.name), ['North End', 'Kildonan']);
      expect(a.strategy[0].thrust, 1.3);
      expect(a.strategy[0].distanceKm, 22.4);
      expect(a.strategy[1].thrust, isNull);
      expect(a.strategy[1].distanceKm, isNull);
      expect(a.strategy[1].isAirportQueue, isFalse);
      expect(a.strategy[1].note, '');
    });
  });

  group('offer reads', () {
    testWidgets('template wording, the ride id, one read per offer', (
      tester,
    ) async {
      final get = FakeGet((_) async => ok(shown()));
      final s = DeadheadAdviceService(get: get.call);
      s.requestForOffer('r1', isLive: () => true);
      s.requestForOffer('r1', isLive: () => true);
      await tester.pump();
      s.requestForOffer('r1', isLive: () => true);
      await tester.pump();
      expect(get.urls, hasLength(1));
      final u = get.urls.single;
      expect(u.path, endsWith('/ai/skills/deadhead-shield/advice'));
      expect(u.queryParameters, {'ride_id': 'r1', 'wording': 'template'});
      expect(s.offerAdvice('r1').value?.verdict, DeadheadVerdict.caution);
      s.requestForOffer('r2', isLive: () => true);
      await tester.pump();
      expect(get.urls, hasLength(2));
    });

    testWidgets('errors, 403/404/5xx, bad JSON and shown:false leave nothing', (
      tester,
    ) async {
      final answers = <Future<http.Response> Function()>[
        () async => throw Exception('offline'),
        () async => http.Response('{}', 403),
        () async => http.Response('{}', 404),
        () async => http.Response('{}', 503),
        () async => http.Response('<html>', 200),
        () async => ok({'shown': false}),
        () async => ok(shown(verdict: 'whatever')),
      ];
      var i = 0;
      final s = DeadheadAdviceService(get: (_, _) => answers[i++]());
      for (var k = 0; k < answers.length; k++) {
        s.requestForOffer('r$k', isLive: () => true);
      }
      await tester.pump();
      for (var k = 0; k < answers.length; k++) {
        expect(s.offerAdvice('r$k').value, isNull, reason: 'answer $k');
      }
    });

    testWidgets('no answer within 2.5 s: nothing, even if it lands later', (
      tester,
    ) async {
      final late = Completer<http.Response>();
      final s = DeadheadAdviceService(get: (_, _) => late.future);
      s.requestForOffer('r1', isLive: () => true);
      await tester.pump(const Duration(milliseconds: 2400));
      expect(s.offerAdvice('r1').value, isNull);
      await tester.pump(const Duration(milliseconds: 200));
      late.complete(ok(shown()));
      await tester.pump();
      expect(s.offerAdvice('r1').value, isNull);
    });

    testWidgets('an answer after the offer ended is dropped', (tester) async {
      final answer = Completer<http.Response>();
      final get = FakeGet((_) => answer.future);
      final s = DeadheadAdviceService(get: get.call);
      var live = true;
      s.requestForOffer('r1', isLive: () => live);
      live = false; // declined / accepted / expired
      answer.complete(ok(shown()));
      await tester.pump();
      expect(s.offerAdvice('r1').value, isNull);
      // The same offer ringing again doesn't read again.
      live = true;
      s.requestForOffer('r1', isLive: () => live);
      await tester.pump();
      expect(get.urls, hasLength(1));
      expect(s.offerAdvice('r1').value, isNull);
    });

    testWidgets('client switch off: no request at all', (tester) async {
      ArsbUiFlags.deadheadShield = false;
      final get = FakeGet((_) async => ok(shown()));
      final s = DeadheadAdviceService(get: get.call);
      s.requestForOffer('r1', isLive: () => true);
      s.tripAssigned('r1');
      s.tripStarted('r1');
      await tester.pump();
      expect(get.urls, isEmpty);
    });

    test('flag defaults on', () {
      expect(ArsbUiFlags.deadheadShield, isTrue);
    });
  });

  group('trip reads', () {
    testWidgets('assigned reads once (ai wording), started refreshes once', (
      tester,
    ) async {
      final get = FakeGet((_) async => ok(shown()));
      final s = DeadheadAdviceService(get: get.call);
      s.tripAssigned('t1');
      s.tripAssigned('t1');
      await tester.pump();
      expect(get.urls, hasLength(1));
      expect(get.urls.single.queryParameters['wording'], 'ai');
      s.tripStarted('t1');
      s.tripStarted('t1');
      await tester.pump();
      expect(get.urls, hasLength(2));
      s.tripAssigned('t1');
      s.tripStarted('t1');
      await tester.pump();
      expect(get.urls, hasLength(2));
      expect(s.tripAdvice('t1').value, isNotNull);
    });

    testWidgets('started without an earlier read: one read, no refresh after', (
      tester,
    ) async {
      final get = FakeGet((_) async => ok(shown()));
      final s = DeadheadAdviceService(get: get.call);
      s.tripStarted('t1');
      s.tripStarted('t1');
      await tester.pump();
      expect(get.urls, hasLength(1));
    });

    testWidgets('a failed refresh hides the card; 8 s cap', (tester) async {
      final answers = <Future<http.Response>>[
        Future.value(ok(shown())),
        Completer<http.Response>().future, // never answers
      ];
      var i = 0;
      final s = DeadheadAdviceService(get: (_, _) => answers[i++]);
      s.tripAssigned('t1');
      await tester.pump();
      expect(s.tripAdvice('t1').value, isNotNull);
      s.tripStarted('t1');
      await tester.pump(const Duration(seconds: 7));
      expect(s.tripAdvice('t1').value, isNotNull);
      await tester.pump(const Duration(seconds: 2));
      expect(s.tripAdvice('t1').value, isNull);
    });

    testWidgets('a slow first read cannot overwrite the refresh', (
      tester,
    ) async {
      final first = Completer<http.Response>();
      final answers = <Future<http.Response>>[
        first.future,
        Future.value(ok(shown(verdict: 'strong_caution'))),
      ];
      var i = 0;
      final s = DeadheadAdviceService(get: (_, _) => answers[i++]);
      s.tripAssigned('t1');
      s.tripStarted('t1');
      await tester.pump();
      first.complete(ok(shown()));
      await tester.pump();
      expect(s.tripAdvice('t1').value?.verdict, DeadheadVerdict.strongCaution);
    });
  });
}
