// Amendment 3 (Phase K 7a): every driver surface shows the driver's own
// money (net estimate before completion, net + tip after) and never the
// passenger's fare. Each screen below is built from a payload that still
// carries every passenger-money key (an older server, or a regression in the
// API's scrub), and the rendered texts are scanned for passenger-fare labels
// ("Rider fare", "% of the fare", "Fare:", …) and the passenger amounts.
//
// The payout statement rows are scanned in widgets/payout_sheets_test.dart.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Menu/Activities/activities.dart';
import 'package:riden_driver_app/Ride/ride_detail_cards.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/route_change_event.dart';
import 'package:riden_driver_app/models/waiting_fee_notice.dart';
import 'package:riden_driver_app/services/car_bridge.dart';
import 'package:riden_driver_app/services/waybill_repository.dart';
import 'package:riden_driver_app/widgets/request_card.dart';

import 'support/arsb_test_app.dart';
import 'support/fare_scan.dart';

Future<void> _pump(WidgetTester tester, Widget child) async {
  useSurface(tester);
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => arsbTestApp(
        SingleChildScrollView(child: child),
        scaffold: true,
      ),
    ),
  );
  await tester.pump();
}

void main() {
  arsbTestSetUp();

  BookingModel ride(String status, [Map<String, dynamic> extra = const {}]) =>
      BookingModel.fromJson(hostileRide({'status': status, ...extra}));

  group('offer card', () {
    testWidgets('with an estimate: the estimate only', (tester) async {
      await _pump(
        tester,
        RequestCard(
          remainingSeconds: 7,
          progress: 0.7,
          booking: ride('requested', {
            'driver_earning_estimate': 18.62,
            'driver_offer': {'estimated_driver_earning': 18.62, 'currency': 'CAD'},
          }),
        ),
      );
      final texts = renderedTexts(tester);
      expect(texts.join('\n'), contains('18.62'));
      expectNoPassengerFare(texts, where: 'offer card');
    });

    testWidgets('without an estimate: a dash, no fare fallback', (tester) async {
      await _pump(
        tester,
        RequestCard(remainingSeconds: 7, progress: 0.7, booking: ride('requested')),
      );
      final texts = renderedTexts(tester);
      expect(texts, contains('—'));
      expect(find.text('Earnings shown after trip'), findsOneWidget);
      expectNoPassengerFare(texts, where: 'offer card, no estimate');
    });

    testWidgets('re-priced: the new estimate and its change', (tester) async {
      final b = ride('requested', {'driver_earning_estimate': 20.0})
        ..driverEarningEstimateDelta = 1.5;
      await _pump(
        tester,
        RequestCard(remainingSeconds: 7, progress: 0.7, booking: b, routeUpdated: true),
      );
      final texts = renderedTexts(tester);
      expect(find.text(r'Your est. earning (+C$1.50)'), findsOneWidget);
      expectNoPassengerFare(texts, where: 'offer card, re-priced');
    });
  });

  group('active ride / pickup sheet card', () {
    for (final onTrip in [false, true]) {
      testWidgets('shows "Est. earnings" (onTrip=$onTrip)', (tester) async {
        await _pump(
          tester,
          RideRouteCard(
            booking: ride(onTrip ? 'started' : 'driver_assigned',
                {'driver_earning_estimate': 18.62}),
            onTrip: onTrip,
            accent: Colors.blue,
          ),
        );
        final texts = renderedTexts(tester);
        expect(find.text('Est. earnings'), findsOneWidget);
        expect(find.text(r'C$18.62'), findsOneWidget);
        expectNoPassengerFare(texts, where: 'ride card');
      });
    }

    testWidgets('no estimate: a dash', (tester) async {
      await _pump(
        tester,
        RideRouteCard(booking: ride('started'), onTrip: true, accent: Colors.blue),
      );
      expect(find.text('Est. earnings'), findsOneWidget);
      expectNoPassengerFare(renderedTexts(tester), where: 'ride card, no estimate');
    });
  });

  group('history row', () {
    testWidgets('settled: earning + tip', (tester) async {
      await _pump(
        tester,
        RideActivityCard(
          booking: ride('completed', {'driver_earning': 14.25, 'tip': 2.0}),
          onActionTap: () {},
        ),
      );
      final texts = renderedTexts(tester);
      expect(find.text(r'C$16.25'), findsOneWidget);
      expect(find.text(r'incl. C$2.00 tip'), findsOneWidget);
      expectNoPassengerFare(texts, where: 'history, settled');
    });

    testWidgets('live: the estimate; no estimate: a dash', (tester) async {
      await _pump(
        tester,
        RideActivityCard(
          booking: ride('started', {'driver_earning_estimate': 18.62}),
          onActionTap: () {},
        ),
      );
      expect(find.text(r'C$18.62'), findsOneWidget);
      expectNoPassengerFare(renderedTexts(tester), where: 'history, live');
      await _pump(
        tester,
        RideActivityCard(booking: ride('started'), onActionTap: () {}),
      );
      expect(find.text('—'), findsOneWidget);
      expectNoPassengerFare(renderedTexts(tester), where: 'history, live, none');
    });

    test('ride detail breakdown with tolls: included, never added', () {
      final b = ride('completed',
          {'driver_earning': 14.25, 'tip': 2.0, 'tolls': 2.5});
      expect(b.driverAmountLabel, r'C$16.25');
      expect(b.earningBreakdown,
          r'Earnings C$14.25 + tip C$2.00 · incl. C$2.50 tolls');
      final noTip = ride('completed', {'driver_earning': 14.25, 'tolls': 2.5});
      expect(noTip.earningBreakdown, r'Earnings C$14.25 · incl. C$2.50 tolls');
      expectNoPassengerFare([b.earningBreakdown!, noTip.earningBreakdown!],
          where: 'ride detail, tolls');
    });

    test('ride detail stat + breakdown', () {
      final b = ride('completed', {'driver_earning': 14.25, 'tip': 2.0});
      final texts = [b.driverAmountCaption, b.driverAmountLabel, b.earningBreakdown!];
      expect(texts, ['You made', r'C$16.25', r'Earnings C$14.25 + tip C$2.00']);
      expectNoPassengerFare(texts, where: 'ride detail');
    });
  });

  group('snackbars and banners', () {
    final body = hostileRide({
      'status': 'completed',
      'driver_earning': 14.25,
      'tip': 2.0,
      'actual_distance_km': 3.2,
    });

    test('completion: "You earned", plus the tip, no percentages', () {
      final msg = BookingController.earningsMessage(body)!;
      expect(msg, r'You earned C$14.25. Tip: C$2.00.');
      expect(msg, isNot(contains('%')));
      expectNoPassengerFare([msg], where: 'completion');
    });

    test('completion without a tip, and without driver_earning', () {
      expect(BookingController.earningsMessage({'driver_earning': 9, 'currency': 'CAD'}),
          r'You earned C$9.00.');
      expect(BookingController.earningsMessage(hostileRide({})), isNull);
    });

    test('end early: the distance and the driver earning only', () {
      final msg = BookingController.endEarlyMessage(body);
      expect(msg, r'Ride ended early (3.2 km). You earned C$14.25. Tip: C$2.00.');
      expectNoPassengerFare([msg], where: 'end early');
      final old = BookingController.endEarlyMessage(hostileRide({}));
      expect(old, 'Ride ended early.');
      expectNoPassengerFare([old], where: 'end early, old server');
    });

    test('route-change banner: the new estimate and its change', () {
      final p = hostileRide({
        'ride_id': 'r1',
        'change_type': 'destination_changed',
        'new_destination': {'address': '9 Third Ave, Vancouver'},
        'driver_earning_estimate': 20.0,
        'driver_earning_estimate_delta': 1.5,
      });
      final detail =
          BookingController.routeChangeDetail(p, RouteChangeKind.destinationChanged);
      expect(detail, r'Now going to 9 Third Ave · Est. earnings now C$20.00 (+C$1.50)');
      expectNoPassengerFare([detail], where: 'route banner');
    });

    test('waiting notice never carries the rider rate', () {
      final n = WaitingFeeNotice.tryParse(hostileRide({'ride_id': 'r1'}))!;
      expectNoPassengerFare([n.label], where: 'waiting notice');
    });
  });

  group('waybill (driver copy)', () {
    test('your earnings, tip, total earned', () {
      final e = WaybillEarnings.fromSection({
        'currency': 'CAD',
        'driver_earning': 14.25,
        'driver_earning_estimate': null,
        'tip': 2.0,
        'total_earned': 16.25,
      })!;
      expect(e.rows, [
        ('Your earnings', r'C$14.25'),
        ('Tip', r'C$2.00'),
        ('Total earned', r'C$16.25'),
      ]);
      expectNoPassengerFare([for (final r in e.rows) ...[r.$1, r.$2]],
          where: 'waybill');
    });

    test('tolls inside the earning: an "Incl. tolls" row, above zero only', () {
      final e = WaybillEarnings.fromSection({
        'currency': 'CAD',
        'driver_earning': 14.25,
        'tip': 0.0,
        'tolls': 2.5,
        'total_earned': 14.25,
      })!;
      expect(e.rows, [
        ('Your earnings', r'C$14.25'),
        ('Incl. tolls', r'C$2.50'),
        ('Tip', r'C$0.00'),
        ('Total earned', r'C$14.25'),
      ]);
      final none = WaybillEarnings.fromSection(
          {'currency': 'CAD', 'driver_earning': 9.0, 'tolls': 0.0})!;
      expect(none.rows, [('Your earnings', r'C$9.00')]);
    });

    test('a live ride: the estimate', () {
      final e = WaybillEarnings.fromSection(
          {'currency': 'CAD', 'driver_earning_estimate': 18.62})!;
      expect(e.rows, [('Est. earnings', r'C$18.62')]);
    });

    test('no earnings block (or an empty one): no section', () {
      expect(WaybillEarnings.fromSection(null), isNull);
      expect(WaybillEarnings.fromSection({'currency': 'CAD'}), isNull);
    });

    test('a passenger fare section on the payload is never read', () {
      const result = WaybillResult(data: {
        'fare': {'final_fare': 88.8, 'grand_total': 99.9},
      });
      expect(WaybillEarnings.fromSection(result.section('earnings')), isNull);
    });
  });

  group('CarPlay / Android Auto state', () {
    List<String> strings(Map<String, dynamic> m) =>
        m.values.whereType<String>().toList();

    test('request row: the net estimate only', () {
      final s = CarBridgeService.carState(
        online: true,
        booking: ride('requested', {'driver_earning_estimate': 18.62}),
        status: 'requested',
      );
      expect(s['requestTitle'], r'C$18.62 · 1 Main St');
      expect(s['earning'], r'C$18.62');
      expectNoPassengerFare(strings(s), where: 'car request');
    });

    test('request row without an estimate: a dash, never the fare', () {
      final s = CarBridgeService.carState(
        online: true,
        booking: ride('requested'),
        status: 'requested',
      );
      expect(s['requestTitle'], '— · 1 Main St');
      expectNoPassengerFare(strings(s), where: 'car request, none');
    });

    test('active ride: the estimate', () {
      final s = CarBridgeService.carState(
        online: true,
        booking: ride('started', {'driver_earning_estimate': 18.62}),
        status: 'started',
      );
      expect(s['activeSubtitle'], r'Trip in progress · Est. earnings C$18.62');
      expect(s['earning'], r'C$18.62');
      expectNoPassengerFare(strings(s), where: 'car active');
    });
  });

  test('the scanner itself catches the old labels', () {
    for (final bad in [
      'Rider fare',
      'You earned CAD 15.25 — 75.9% of the 20.10 fare',
      '72.5% of fare',
      'Fare: C\$20.00',
      'Fare',
      '2026-09-30 · fare CAD 20.00',
      'New total: \$24.50',
    ]) {
      expect(passengerFareLabel.hasMatch(bad), isTrue, reason: bad);
    }
  });
}
