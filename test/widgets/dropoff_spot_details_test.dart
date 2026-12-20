// The airport drop-off curb on the driver's screens: the offer card names
// the venue, an orange "Drop-off curb" chip with "Departures · Level 3" and
// the curb's instructions; the on-trip route card carries the same chip and
// line under DROP-OFF; the on-trip sheet has a "DROP-OFF DETAILS" card with
// the instructions under "Where to stop". Without the fields nothing shows.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Ride/ride_detail_cards.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/dropoff_spot.dart';
import 'package:riden_driver_app/widgets/dropoff_spot_details.dart';
import 'package:riden_driver_app/widgets/request_card.dart';

import '../support/arsb_test_app.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(390, 844),
  bool dark = false,
}) async {
  useSurface(tester, size: size);
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => arsbTestApp(
        SingleChildScrollView(child: child),
        size: size,
        dark: dark,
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
    'pickup_lat': 49.28,
    'pickup_lng': -123.12,
    'dropoff_lat': 49.1949725,
    'dropoff_lng': -123.1797666,
    'pickup_address': '800 Robson St, Vancouver',
    'dropoff_address': '3211 Grant McConachie Way, Richmond',
    'estimated_distance_km': 14.2,
    'estimated_duration_min': 25,
  };
  final curb = <String, dynamic>{
    ...base,
    'dropoff_venue_name': 'Vancouver International Airport',
    'dropoff_spot_name': 'Departures',
    'dropoff_spot_level': 'Level 3',
    'dropoff_spot_instructions': 'Inner lane, doors 1-4.',
  };

  group('offer card', () {
    Widget card(Map<String, dynamic> json) => RequestCard(
      remainingSeconds: 7,
      progress: 0.7,
      booking: BookingModel.fromJson(json),
    );

    testWidgets('venue title, curb chip + "spot · level", address, how-to', (
      tester,
    ) async {
      await _pump(tester, card(curb));
      expect(find.text('Vancouver International Airport'), findsOneWidget);
      expect(find.byKey(DropoffSpotChip.chipKey), findsOneWidget);
      expect(find.text('Drop-off curb'), findsOneWidget);
      expect(find.text('Departures · Level 3'), findsOneWidget);
      expect(find.text('3211 Grant McConachie Way, Richmond'), findsOneWidget);
      expect(
        find.byKey(OfferDropoffSpotLines.instructionsKey),
        findsOneWidget,
      );
      expect(find.text('Inner lane, doors 1-4.'), findsOneWidget);
      // Read out as one line.
      expect(
        find.bySemanticsLabel('Drop-off: Departures · Level 3'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('dark mode, narrow phone: no overflow', (tester) async {
      await _pump(tester, card(curb), size: const Size(320, 640), dark: true);
      expect(find.text('Departures · Level 3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no curb fields (older server): card unchanged', (
      tester,
    ) async {
      await _pump(tester, card(base));
      expect(find.text('3211 Grant McConachie Way, Richmond'), findsOneWidget);
      expect(find.byKey(DropoffSpotChip.chipKey), findsNothing);
      expect(find.byKey(const ValueKey('offer-dropoff-spot')), findsNothing);
    });
  });

  group('on-trip', () {
    testWidgets('route card: the curb under DROP-OFF', (tester) async {
      await _pump(
        tester,
        RideRouteCard(
          booking: BookingModel.fromJson({...curb, 'status': 'started'}),
          onTrip: true,
          accent: RideCardPalette.green,
        ),
      );
      expect(find.text('DROP-OFF'), findsOneWidget);
      expect(find.byKey(RouteDropoffCurbLine.lineKey), findsOneWidget);
      expect(find.text('Departures · Level 3'), findsOneWidget);
      final dropY = tester.getTopLeft(find.text('DROP-OFF')).dy;
      final curbY = tester.getTopLeft(find.text('Departures · Level 3')).dy;
      expect(curbY, greaterThan(dropY));
      expect(tester.takeException(), isNull);
    });

    testWidgets('route card without a curb: nothing extra', (tester) async {
      await _pump(
        tester,
        RideRouteCard(
          booking: BookingModel.fromJson({...base, 'status': 'started'}),
          onTrip: true,
          accent: RideCardPalette.green,
        ),
      );
      expect(find.byKey(RouteDropoffCurbLine.lineKey), findsNothing);
    });

    testWidgets('drop-off details card', (tester) async {
      final b = BookingModel.fromJson({...curb, 'status': 'started'});
      await _pump(
        tester,
        DropoffSpotCard(spot: b.dropoffSpot, address: b.destinationAddress),
      );
      expect(find.text('DROP-OFF DETAILS'), findsOneWidget);
      expect(find.text('Vancouver International Airport'), findsOneWidget);
      expect(find.text('3211 Grant McConachie Way, Richmond'), findsOneWidget);
      expect(find.byKey(DropoffSpotChip.chipKey), findsOneWidget);
      expect(find.text('Departures · Level 3'), findsOneWidget);
      expect(find.byKey(DropoffSpotCard.instructionsKey), findsOneWidget);
      expect(find.text('Where to stop'), findsOneWidget);
      expect(find.text('Inner lane, doors 1-4.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('drop-off details card: nothing without a curb', (
      tester,
    ) async {
      await _pump(
        tester,
        const DropoffSpotCard(spot: DropoffSpot.none, address: 'X'),
      );
      expect(find.text('DROP-OFF DETAILS'), findsNothing);
    });
  });
}
