// Pickup spots on the offer card: the venue's name as the pickup title, a
// teal "Pickup spot" chip with "<spot> · <level>" right under it, then the
// address and the rider's note. Without the spot fields the card is as in
// Part 1.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/widgets/pickup_spot_details.dart';
import 'package:riden_driver_app/widgets/request_card.dart';

import '../support/arsb_test_app.dart';

Future<void> _pump(
  WidgetTester tester,
  BookingModel booking, {
  Size size = const Size(390, 844),
  bool dark = false,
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
          ),
        ),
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
    'pickup_lat': 49.9045,
    'pickup_lng': -97.2269,
    'pickup_address': '2000 Wellington Ave, Winnipeg',
    'dropoff_address': '2 Side St',
    'estimated_distance_km': 12.3,
    'estimated_duration_min': 18,
  };

  final spot = <String, dynamic>{
    ...base,
    'pickup_place_name': 'YWG Airport',
    'pickup_road': 'Rideshare zone',
    'pickup_kind': 'spot',
    'pickup_venue_name': 'YWG Airport',
    'pickup_spot_name': 'Rideshare zone',
    'pickup_spot_level': 'Level 2',
    'pickup_spot_instructions': 'Parkade, by the elevators.',
    'pickup_note': 'Blue suitcase',
  };

  testWidgets('venue title, spot chip + "spot · level", address, note', (
    tester,
  ) async {
    await _pump(tester, BookingModel.fromJson(spot));
    expect(find.text('YWG Airport'), findsOneWidget);
    expect(find.byKey(PickupSpotChip.chipKey), findsOneWidget);
    expect(find.text('Pickup spot'), findsOneWidget);
    expect(find.byKey(BackLaneChip.chipKey), findsNothing);
    expect(find.text('Rideshare zone · Level 2'), findsOneWidget);
    // The road only repeats the spot's name: not shown again.
    expect(find.byKey(const ValueKey('pickup-road')), findsNothing);
    expect(find.text('2000 Wellington Ave, Winnipeg'), findsOneWidget);
    expect(find.byKey(OfferPickupSpotLines.noteKey), findsOneWidget);
    // Instructions are for the pickup sheet, not the offer card.
    expect(find.text('Parkade, by the elevators.'), findsNothing);
    // The spot line sits above the address (a subline of the title).
    final spotY = tester.getTopLeft(find.text('Rideshare zone · Level 2')).dy;
    final addrY = tester
        .getTopLeft(find.text('2000 Wellington Ave, Winnipeg'))
        .dy;
    expect(spotY, lessThan(addrY));
    expect(tester.takeException(), isNull);
  });

  testWidgets('venue name wins over the place name as the title', (
    tester,
  ) async {
    await _pump(
      tester,
      BookingModel.fromJson({
        ...spot,
        'pickup_place_name': 'Richardson Intl (YWG)',
      }),
    );
    expect(find.text('YWG Airport'), findsOneWidget);
    expect(find.text('Richardson Intl (YWG)'), findsNothing);
  });

  testWidgets('absent spot fields: Part 1 card (back lane) unchanged', (
    tester,
  ) async {
    await _pump(
      tester,
      BookingModel.fromJson({
        ...base,
        'pickup_place_name': 'Polo Park – Door 3',
        'pickup_kind': 'back_lane',
      }),
    );
    expect(find.text('Polo Park – Door 3'), findsOneWidget);
    expect(find.byKey(BackLaneChip.chipKey), findsOneWidget);
    expect(find.byKey(PickupSpotChip.chipKey), findsNothing);
    expect(find.byKey(const ValueKey('pickup-spot-line')), findsNothing);
  });

  testWidgets('no pickup fields at all: as today', (tester) async {
    await _pump(tester, BookingModel.fromJson(base));
    final title = tester.widget<Text>(
      find.text('2000 Wellington Ave, Winnipeg'),
    );
    expect(title.maxLines, isNull);
    expect(find.byKey(PickupSpotChip.chipKey), findsNothing);
    expect(find.byKey(const ValueKey('offer-pickup-spot')), findsNothing);
  });

  for (final dark in const [false, true]) {
    testWidgets('320 px, long venue / spot / note: no overflow '
        '(dark $dark)', (tester) async {
      await _pump(
        tester,
        BookingModel.fromJson({
          ...spot,
          'pickup_address':
              '2000 Wellington Avenue, Unit 249, St James, Winnipeg, '
              'Manitoba R3H 1C2, Canada',
          'pickup_venue_name':
              'Winnipeg James Armstrong Richardson International Airport '
              'Main Terminal Building',
          'pickup_spot_name':
              'Rideshare and Taxi Pickup Zone next to the Parkade Elevators '
              'by Door 5',
          'pickup_spot_level': 'Level 2 (Departures, Outer Curb Lane)',
          'pickup_spot_instructions': List.filled(
            8,
            'Follow the green rideshare signs to the parkade.',
          ).join(' '),
          'pickup_note': List.filled(
            12,
            'Please call when you arrive, I have two suitcases.',
          ).join(' '),
        }),
        size: const Size(320, 640),
        dark: dark,
      );
      expect(find.byKey(PickupSpotChip.chipKey), findsOneWidget);
      expect(find.byKey(const ValueKey('pickup-spot-line')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
