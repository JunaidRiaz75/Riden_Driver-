// A ride booked ahead (`scheduled_at`) is labelled on the offer card
// ("Scheduled · Pickup 3:40 PM") and on the accepted-ride sheets under the
// pickup address ("Scheduled pickup 3:40 PM"). An on-demand ride shows
// neither: the cards it always had.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Ride/ride_detail_cards.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/widgets/request_card.dart';

import '../support/arsb_test_app.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(390, 844),
  double textScale = 1.0,
}) async {
  useSurface(tester, size: size);
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => arsbTestApp(
        SingleChildScrollView(child: child),
        size: size,
        textScale: textScale,
        scaffold: true,
      ),
    ),
  );
  await tester.pump();
}

Widget _offer(BookingModel b) =>
    RequestCard(remainingSeconds: 7, progress: 0.7, booking: b);

void main() {
  arsbTestSetUp();

  final base = <String, dynamic>{
    'id': '66f0c0ffee0000000000abcd',
    'status': 'requested',
    'currency': 'CAD',
    'pickup_address': '1 Main St',
    'dropoff_address': '2 Side St',
    'estimated_distance_km': 12.3,
    'estimated_duration_min': 18,
  };
  // 40 minutes from now, so the label is the clock alone (unless the test
  // runs in the last 40 minutes of a day; the prefix check covers both).
  final at = DateTime.now().toUtc().add(const Duration(minutes: 40));
  final scheduled = {...base, 'scheduled_at': at.toIso8601String()};

  group('offer card', () {
    testWidgets('scheduled: the badge with the pickup time', (tester) async {
      final b = BookingModel.fromJson(scheduled);
      await _pump(tester, _offer(b));
      expect(find.byKey(const Key('offer-scheduled-badge')), findsOneWidget);
      expect(find.text(b.scheduledOfferBadge!), findsOneWidget);
      expect(find.textContaining('Scheduled · Pickup '), findsOneWidget);
    });

    testWidgets('on-demand (missing, null, garbage): no badge', (
      tester,
    ) async {
      for (final json in [
        base,
        {...base, 'scheduled_at': null},
        {...base, 'scheduled_at': 'not a date'},
      ]) {
        await _pump(tester, _offer(BookingModel.fromJson(json)));
        expect(find.byKey(const Key('offer-scheduled-badge')), findsNothing);
        expect(find.textContaining('Scheduled'), findsNothing);
      }
    });

    testWidgets('320 px phone, 1.3x text, with upgrade label: no overflow', (
      tester,
    ) async {
      await _pump(
        tester,
        _offer(
          BookingModel.fromJson({
            ...scheduled,
            'is_class_upgrade': true,
            'product_name': 'Riden Standard',
          }),
        ),
        size: const Size(320, 640),
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('offer-scheduled-badge')), findsOneWidget);
    });
  });

  group('ride sheets (RideRouteCard)', () {
    Widget card(Map<String, dynamic> json, {bool onTrip = false}) =>
        RideRouteCard(
          booking: BookingModel.fromJson(json),
          onTrip: onTrip,
          accent: Colors.blue,
        );

    testWidgets('heading to pickup / arrived: the scheduled pickup line', (
      tester,
    ) async {
      for (final status in ['driver_assigned', 'driver_arrived']) {
        final json = {...scheduled, 'status': status};
        await _pump(tester, card(json));
        expect(
          find.byKey(const ValueKey('ride-route-scheduled-pickup')),
          findsOneWidget,
        );
        expect(
          find.text(BookingModel.fromJson(json).scheduledPickupLine!),
          findsOneWidget,
        );
      }
    });

    testWidgets('on trip: no line (the rider is in the car)', (tester) async {
      await _pump(tester, card({...scheduled, 'status': 'started'}, onTrip: true));
      expect(
        find.byKey(const ValueKey('ride-route-scheduled-pickup')),
        findsNothing,
      );
    });

    testWidgets('on-demand: no line', (tester) async {
      await _pump(tester, card({...base, 'status': 'driver_assigned'}));
      expect(
        find.byKey(const ValueKey('ride-route-scheduled-pickup')),
        findsNothing,
      );
      expect(find.textContaining('Scheduled'), findsNothing);
    });
  });
}
