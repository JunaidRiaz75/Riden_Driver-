// Precise pickups on the offer card: the rider's place name as the pickup
// title, a "Back lane" chip / the road, and the rider's note (two lines at
// most). Without the new fields the card is exactly as before.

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
    'pickup_lat': 49.8951,
    'pickup_lng': -97.1384,
    'pickup_address': '1485 Portage Ave, Winnipeg',
    'dropoff_address': '2 Side St',
    'estimated_distance_km': 12.3,
    'estimated_duration_min': 18,
  };

  testWidgets('absent fields: the address as the title, nothing new', (
    tester,
  ) async {
    await _pump(tester, BookingModel.fromJson(base));
    final title = tester.widget<Text>(find.text('1485 Portage Ave, Winnipeg'));
    expect(title.maxLines, isNull, reason: 'whole address, as today');
    expect(title.overflow, isNull);
    expect(find.byKey(const ValueKey('offer-pickup-spot')), findsNothing);
    expect(find.byKey(BackLaneChip.chipKey), findsNothing);
    expect(find.byKey(OfferPickupSpotLines.noteKey), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('place name as the title, address under it, back lane, note', (
    tester,
  ) async {
    await _pump(
      tester,
      BookingModel.fromJson({
        ...base,
        'pickup_place_name': 'Polo Park – Door 3',
        'pickup_road': 'Back lane',
        'pickup_kind': 'back_lane',
        'pickup_note': 'By the blue recycling bin',
      }),
    );
    expect(find.text('Polo Park – Door 3'), findsOneWidget);
    expect(find.text('1485 Portage Ave, Winnipeg'), findsOneWidget);
    expect(find.byKey(BackLaneChip.chipKey), findsOneWidget);
    expect(find.text('Back lane'), findsOneWidget, reason: 'chip, no repeat');
    expect(find.byKey(const ValueKey('pickup-road')), findsNothing);
    expect(find.text('By the blue recycling bin'), findsOneWidget);
    final note = tester.widget<Text>(find.text('By the blue recycling bin'));
    expect(note.maxLines, 2);
    expect(note.overflow, TextOverflow.ellipsis);
    expect(tester.takeException(), isNull);
  });

  testWidgets('street kind: the road in subdued text, no chip', (
    tester,
  ) async {
    await _pump(
      tester,
      BookingModel.fromJson({
        ...base,
        'pickup_road': 'Portage Ave',
        'pickup_kind': 'street',
      }),
    );
    // No place name: the address stays the title.
    expect(find.text('1485 Portage Ave, Winnipeg'), findsOneWidget);
    expect(find.byKey(BackLaneChip.chipKey), findsNothing);
    expect(find.text('Portage Ave'), findsOneWidget);
    expect(find.byKey(OfferPickupSpotLines.noteKey), findsNothing);
  });

  testWidgets('unknown kind with nothing else: as today', (tester) async {
    await _pump(
      tester,
      BookingModel.fromJson({...base, 'pickup_kind': 'rooftop'}),
    );
    expect(find.byKey(const ValueKey('offer-pickup-spot')), findsNothing);
    expect(find.byKey(BackLaneChip.chipKey), findsNothing);
  });

  for (final dark in const [false, true]) {
    testWidgets('320 px, long place name and note: no overflow (dark $dark)', (
      tester,
    ) async {
      await _pump(
        tester,
        BookingModel.fromJson({
          ...base,
          'pickup_address':
              '1485 Portage Avenue West, Unit 2200, St James, Winnipeg, '
              'Manitoba R3G 0W4, Canada',
          'pickup_place_name':
              'CF Polo Park Shopping Centre – North Entrance by the Food '
              'Court Doors next to the Parkade Elevators',
          'pickup_road': 'Portage Avenue Westbound Service Road Lane',
          'pickup_kind': 'back_lane',
          'pickup_note': List.filled(
            12,
            'Please call when you arrive, I am by the blue bin.',
          ).join(' '),
        }),
        size: const Size(320, 640),
        dark: dark,
      );
      expect(find.byKey(BackLaneChip.chipKey), findsOneWidget);
      expect(find.byKey(OfferPickupSpotLines.noteKey), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
