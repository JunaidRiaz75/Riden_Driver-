// The offer card lists the rider's stops ("2 stops" + one line each) so a
// driver sees them before accepting, and says "Route updated" after the rider
// edits the offer. An offer without stops is the card it always was.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/widgets/request_card.dart';

import '../support/arsb_test_app.dart';

Future<void> _pump(
  WidgetTester tester,
  BookingModel booking, {
  bool routeUpdated = false,
  Size size = const Size(390, 844),
  double textScale = 1.0,
}) async {
  useSurface(tester, size: size);
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => arsbTestApp(
        SingleChildScrollView(
          child: RequestCard(
            remainingSeconds: 7,
            progress: 0.7,
            booking: booking,
            routeUpdated: routeUpdated,
          ),
        ),
        size: size,
        textScale: textScale,
        scaffold: true,
      ),
    ),
  );
  await tester.pump();
}

void main() {
  arsbTestSetUp();

  final base = <String, dynamic>{
    'id': '66f0c0ffee0000000000abcd',
    'status': 'requested',
    'currency': 'CAD',
    'pickup_address': '1 Main St',
    'dropoff_address': '2 Side St',
    'estimated_fare': 24.5,
    'estimated_distance_km': 12.3,
    'estimated_duration_min': 18,
  };

  testWidgets('no stops: no stop section, no highlight (today\'s card)', (
    tester,
  ) async {
    await _pump(tester, BookingModel.fromJson(base));
    expect(find.byKey(const Key('offer-stops')), findsNothing);
    expect(find.byKey(const Key('offer-route-updated')), findsNothing);
    expect(find.text('Pickup'), findsOneWidget);
    expect(find.text('Destination'), findsOneWidget);
  });

  testWidgets('"2 stops" and each stop in order, from the ride payload', (
    tester,
  ) async {
    await _pump(
      tester,
      BookingModel.fromJson({
        ...base,
        'stops': [
          {
            'lat': 49.2,
            'lng': -123.1,
            'address': '5 First Ave',
            'status': 'pending',
          },
          {
            'lat': 49.3,
            'lng': -123.2,
            'address': '7 Second Ave',
            'status': 'pending',
          },
        ],
      }),
    );
    expect(find.text('2 stops'), findsOneWidget);
    expect(find.text('5 First Ave'), findsOneWidget);
    expect(find.text('7 Second Ave'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('offer-frame stops (latitude/longitude, with ids) and "1 stop"', (
    tester,
  ) async {
    final b = BookingModel.fromJson({
      ...base,
      'stops': [
        {
          'id': 'a1',
          'address': '5 First Ave',
          'latitude': 49.2,
          'longitude': -123.1,
        },
      ],
    });
    expect(b.stops.single.id, 'a1');
    expect(b.stops.single.lat, 49.2);
    await _pump(tester, b);
    expect(find.text('1 stop'), findsOneWidget);
  });

  testWidgets('stop_count alone still says how many', (tester) async {
    await _pump(tester, BookingModel.fromJson({...base, 'stop_count': 3}));
    expect(find.text('3 stops'), findsOneWidget);
  });

  testWidgets('"Route updated" after ride_offer_updated', (tester) async {
    await _pump(tester, BookingModel.fromJson(base), routeUpdated: true);
    expect(find.byKey(const Key('offer-route-updated')), findsOneWidget);
    expect(find.text('Route updated'), findsOneWidget);
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('320 px phone, 3 long stops, ${scale}x text: no overflow', (
      tester,
    ) async {
      final long =
          'Unit 1200 - 4567 Some Very Long Street Name Boulevard, '
          'North Vancouver, British Columbia V7L 1A1';
      await _pump(
        tester,
        BookingModel.fromJson({
          ...base,
          'pickup_address': long,
          'dropoff_address': long,
          'stops': [
            for (var i = 0; i < 3; i++)
              {'lat': 49.2, 'lng': -123.1, 'address': '$i $long'},
          ],
        }),
        routeUpdated: true,
        size: const Size(320, 640),
        textScale: scale,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('3 stops'), findsOneWidget);
    });
  }
}
