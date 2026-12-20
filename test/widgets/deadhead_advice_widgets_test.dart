// The "long drive back" strip on the ride offer card and the "Plan your way
// back" card on the trip panel. The strip shows only the server's text, never
// holds up the card, the timer or Accept / Decline, and is absent on
// shown:false, an error or a timeout.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/deadhead_advice.dart';
import 'package:riden_driver_app/services/deadhead_advice_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/deadhead_advice_cards.dart';
import 'package:riden_driver_app/widgets/request_card.dart';
import 'package:riden_driver_app/widgets/state_overlays.dart';

import '../support/arsb_test_app.dart';

const _rideId = '66f0c0ffee0000000000abcd';

Map<String, dynamic> _advice({
  String verdict = 'caution',
  List<Map<String, dynamic>> strategy = const [],
  String detail = r'C$52/h for the trip → about C$21/h with the drive back.',
}) => {
  'shown': true,
  'verdict': verdict,
  'headline': 'Quiet drop-off · ~38 km back empty',
  'detail': detail,
  'disclaimer': 'Estimate only · you decide',
  'numbers': {'return_km': 38, 'currency': 'CAD'},
  'strategy': strategy,
  'source': 'template',
};

http.Response _ok(Object body) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

final _booking = BookingModel.fromJson({
  'id': _rideId,
  'status': 'requested',
  'currency': 'CAD',
  'pickup_address': 'Polo Park Shopping Centre',
  'dropoff_address': 'Selkirk, MB',
  'estimated_fare': 48.2,
  'estimated_distance_km': 43.1,
  'estimated_duration_min': 43,
});

Widget _app(Widget child, {bool dark = false}) => ScreenUtilInit(
  designSize: const Size(390, 844),
  builder: (_, _) => arsbTestApp(child, dark: dark),
);

Widget _card() => SingleChildScrollView(
  child: RequestCard(remainingSeconds: 7, progress: 0.7, booking: _booking),
);

/// A service whose GETs are counted and answered by [answer].
({DeadheadAdviceService service, List<Uri> urls}) _install(
  Future<http.Response> Function() answer,
) {
  final urls = <Uri>[];
  final s = DeadheadAdviceService(
    get: (url, _) {
      urls.add(url);
      return answer();
    },
  );
  DeadheadAdviceService.resetForTests(s);
  return (service: s, urls: urls);
}

final _options = find.byWidgetPredicate(
  (w) =>
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith('deadhead-plan-option-'),
);

Color _stripColor(WidgetTester tester) {
  final box = tester.widget<Container>(find.byKey(DeadheadOfferStrip.stripKey));
  return (box.decoration! as BoxDecoration).color!;
}

void main() {
  arsbTestSetUp();
  tearDown(() => DeadheadAdviceService.resetForTests());

  group('offer strip', () {
    testWidgets('caution: yellow strip with the server text', (tester) async {
      useSurface(tester);
      final s = _install(() async => _ok(_advice()));
      s.service.requestForOffer(_rideId, isLive: () => true);
      await tester.pumpWidget(_app(_card(), dark: true));
      await tester.pump();
      expect(find.byKey(DeadheadOfferStrip.stripKey), findsOneWidget);
      expect(find.text('Quiet drop-off · ~38 km back empty'), findsOneWidget);
      expect(
        find.text(r'C$52/h for the trip → about C$21/h with the drive back.'),
        findsOneWidget,
      );
      expect(find.text('Estimate only · you decide'), findsOneWidget);
      final tone = DeadheadStripTone.of(DeadheadVerdict.caution, dark: true);
      expect(_stripColor(tester), tone.background);
      expect(tone.accent, RidenColors.warningYellow);
      expect(find.byIcon(Icons.u_turn_left_rounded), findsOneWidget);
    });

    testWidgets('strong caution: orange (money) strip, light mode too', (
      tester,
    ) async {
      useSurface(tester);
      final s = _install(() async => _ok(_advice(verdict: 'strong_caution')));
      s.service.requestForOffer(_rideId, isLive: () => true);
      await tester.pumpWidget(_app(_card()));
      await tester.pump();
      expect(find.byKey(DeadheadOfferStrip.stripKey), findsOneWidget);
      final tone = DeadheadStripTone.of(
        DeadheadVerdict.strongCaution,
        dark: false,
      );
      expect(_stripColor(tester), tone.background);
      expect(tone.accent, RidenColors.moneyOrangeLight);
      expect(
        DeadheadStripTone.of(DeadheadVerdict.strongCaution, dark: true).accent,
        RidenColors.moneyOrange,
      );
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    });

    testWidgets('no disclaimer from the server: the fixed line', (
      tester,
    ) async {
      useSurface(tester);
      final s = _install(() async => _ok({..._advice(), 'disclaimer': ''}));
      s.service.requestForOffer(_rideId, isLive: () => true);
      await tester.pumpWidget(_app(_card()));
      await tester.pump();
      expect(find.text('Estimate only · you decide'), findsOneWidget);
    });

    for (final c in <(String, Future<http.Response> Function())>[
      ('shown:false', () async => _ok({'shown': false})),
      ('an error', () async => throw Exception('offline')),
      ('a 500', () async => http.Response('oops', 500)),
      ('an unknown verdict', () async => _ok(_advice(verdict: 'red'))),
    ]) {
      testWidgets('${c.$1}: no strip, the card as today', (tester) async {
        useSurface(tester);
        final s = _install(c.$2);
        s.service.requestForOffer(_rideId, isLive: () => true);
        await tester.pumpWidget(_app(_card()));
        await tester.pump();
        expect(find.byKey(DeadheadOfferStrip.stripKey), findsNothing);
        expect(find.text('Pickup'), findsOneWidget);
        expect(find.text('0:07'), findsOneWidget);
      });
    }

    testWidgets('a timeout: no strip, then nothing when it lands late', (
      tester,
    ) async {
      useSurface(tester);
      final late = Completer<http.Response>();
      final s = _install(() => late.future);
      s.service.requestForOffer(_rideId, isLive: () => true);
      await tester.pumpWidget(_app(_card()));
      // The card is up straight away, before any answer.
      expect(find.text('Pickup'), findsOneWidget);
      expect(find.text('0:07'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 2600));
      expect(find.byKey(DeadheadOfferStrip.stripKey), findsNothing);
      late.complete(_ok(_advice()));
      await tester.pump();
      expect(find.byKey(DeadheadOfferStrip.stripKey), findsNothing);
    });

    testWidgets('a late answer after the offer ended is dropped', (
      tester,
    ) async {
      useSurface(tester);
      final answer = Completer<http.Response>();
      final s = _install(() => answer.future);
      var live = true;
      s.service.requestForOffer(_rideId, isLive: () => live);
      await tester.pumpWidget(_app(_card()));
      expect(find.byKey(DeadheadOfferStrip.stripKey), findsNothing);
      // Declined: the card goes, then the answer lands.
      live = false;
      await tester.pumpWidget(_app(const SizedBox()));
      answer.complete(_ok(_advice()));
      await tester.pump();
      // The same ride's card again (a re-ring): still no strip, no new read.
      s.service.requestForOffer(_rideId, isLive: () => true);
      await tester.pumpWidget(_app(_card()));
      await tester.pump();
      expect(find.byKey(DeadheadOfferStrip.stripKey), findsNothing);
      expect(s.urls, hasLength(1));
    });

    testWidgets('one read per offer, however often the card rebuilds', (
      tester,
    ) async {
      useSurface(tester);
      final s = _install(() async => _ok(_advice()));
      for (var i = 0; i < 3; i++) {
        s.service.requestForOffer(_rideId, isLive: () => true);
        await tester.pumpWidget(
          _app(
            SingleChildScrollView(
              child: RequestCard(
                remainingSeconds: 7 - i,
                progress: 0.7,
                booking: _booking,
              ),
            ),
          ),
        );
        await tester.pump();
      }
      expect(s.urls, hasLength(1));
      expect(s.urls.single.queryParameters['wording'], 'template');
      // The card itself never asks.
      DeadheadAdviceService.resetForTests(s.service);
      await tester.pumpWidget(_app(_card()));
      expect(s.urls, hasLength(1));
    });

    testWidgets('Accept, Decline and the timer are unchanged with a strip', (
      tester,
    ) async {
      useSurface(tester);
      final s = _install(() async => _ok(_advice(verdict: 'strong_caution')));
      s.service.requestForOffer(_rideId, isLive: () => true);
      var accepted = 0;
      var declined = 0;
      await tester.pumpWidget(
        _app(
          SizedBox(
            width: 390,
            height: 844,
            child: RequestingOverlay(
              booking: _booking,
              remainingSeconds: 7,
              progress: 0.7,
              onAccept: () => accepted++,
              onDecline: () => declined++,
              onHome: () {},
              onMenu: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(DeadheadOfferStrip.stripKey), findsOneWidget);
      expect(find.text('0:07'), findsOneWidget);
      expect(find.text('Accept'), findsOneWidget);
      await tester.tap(find.text('Accept'));
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      expect(accepted, 1);
      expect(declined, 1);
    });
  });

  group('Plan your way back', () {
    final options = [
      {
        'kind': 'airport_queue',
        'name': 'Winnipeg airport queue',
        'distance_km': 27,
        'note': '3 drivers waiting',
        'thrust': null,
      },
      {
        'kind': 'zone',
        'name': 'North End',
        'distance_km': 22,
        'note': '11 requests in the last hour',
        'thrust': 1.3,
      },
      {'kind': 'area', 'name': 'Kildonan', 'distance_km': 19, 'note': '6'},
      {'kind': 'area', 'name': 'Fourth place', 'distance_km': 30},
    ];

    Widget plan() =>
        const SingleChildScrollView(child: DeadheadPlanCard(rideId: _rideId));

    testWidgets('collapsed by default, opens to at most 3 options', (
      tester,
    ) async {
      useSurface(tester);
      final s = _install(() async => _ok(_advice(strategy: options)));
      s.service.tripStarted(_rideId);
      await tester.pumpWidget(_app(plan(), dark: true));
      await tester.pump();
      expect(find.byKey(DeadheadPlanCard.cardKey), findsOneWidget);
      expect(find.text('Plan your way back'), findsOneWidget);
      expect(_options, findsNothing);
      expect(
        find.text('Estimate only · you decide where to go next'),
        findsNothing,
      );

      await tester.tap(find.byKey(DeadheadPlanCard.headerKey));
      await tester.pump();
      expect(_options, findsNWidgets(3));
      expect(find.text('Fourth place'), findsNothing);
      expect(find.text('Winnipeg airport queue'), findsOneWidget);
      expect(find.byIcon(Icons.flight_rounded), findsOneWidget);
      expect(find.byIcon(Icons.gps_fixed_rounded), findsNWidgets(2));
      expect(find.text('27 km'), findsOneWidget);
      expect(
        find.text(r'C$52/h for the trip → about C$21/h with the drive back.'),
        findsOneWidget,
      );
      expect(
        find.text('Estimate only · you decide where to go next'),
        findsOneWidget,
      );
      // Thrust only where the server set it.
      expect(find.byKey(DeadheadPlanCard.thrustKey), findsOneWidget);
      expect(find.text('Thrust 1.3×'), findsOneWidget);

      await tester.tap(find.byKey(DeadheadPlanCard.headerKey));
      await tester.pump();
      expect(_options, findsNothing);
    });

    testWidgets('no thrust anywhere: no chip; light mode', (tester) async {
      useSurface(tester);
      final s = _install(
        () async =>
            _ok(_advice(strategy: [options[0], options[2]], detail: '')),
      );
      s.service.tripAssigned(_rideId);
      await tester.pumpWidget(_app(plan()));
      await tester.pump();
      await tester.tap(find.byKey(DeadheadPlanCard.headerKey));
      await tester.pump();
      expect(_options, findsNWidgets(2));
      expect(find.byKey(DeadheadPlanCard.thrustKey), findsNothing);
      // No detail from the server: the fixed sub line.
      expect(
        find.text('Busier places close to your drop-off:'),
        findsOneWidget,
      );
    });

    for (final c in <(String, Future<http.Response> Function())>[
      ('an empty strategy', () async => _ok(_advice())),
      ('shown:false', () async => _ok({'shown': false})),
      ('a failure', () async => http.Response('', 502)),
    ]) {
      testWidgets('${c.$1}: hidden', (tester) async {
        useSurface(tester);
        final s = _install(c.$2);
        s.service.tripStarted(_rideId);
        await tester.pumpWidget(_app(plan()));
        await tester.pump();
        expect(find.byKey(DeadheadPlanCard.cardKey), findsNothing);
      });
    }
  });
}
