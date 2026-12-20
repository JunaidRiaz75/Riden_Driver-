// Part A on the driver's side: the server's stop check of the rider's pin
// (`pickup_hazards`, `pickup_safe_point`) shows as an amber box in the
// pickup details: "Pickup may be hard to stop at: <reason>" and "Safer
// spot: <road> · <m> m". Shown regardless of client flags (the server only
// sends hazards when its check is on); `no_road` alone shows nothing.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Ride/pickup_details_sheet.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/pickup_spot.dart';
import 'package:riden_driver_app/models/pickup_stop_check.dart';
import 'package:riden_driver_app/services/client_config.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:riden_driver_app/widgets/pickup_hazard_box.dart';
import 'package:riden_driver_app/widgets/pickup_spot_details.dart';

import 'support/arsb_test_app.dart';

Map<String, dynamic> _ride([Map<String, dynamic> extra = const {}]) => {
  'id': '66f0c0ffee0000000000abcd',
  'status': 'driver_assigned',
  'currency': 'CAD',
  'pickup_lat': 49.8951,
  'pickup_lng': -97.1384,
  'pickup_address': 'Portage & Main, Winnipeg',
  'dropoff_address': '1485 Portage Ave',
  ...extra,
};

Future<void> _pump(
  WidgetTester tester,
  BookingModel booking, {
  bool dark = false,
  VoidCallback? onAskRiderToMove,
}) async {
  useSurface(tester);
  Get.put(TrackingService());
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => arsbTestApp(
        PickupDetailsSheet(
          booking: booking,
          onActionPressed: () {},
          onCancelPressed: () {},
          onEarlyDropOff: () {},
          onAskRiderToMove: onAskRiderToMove,
          actionButtonText: 'Heading To Your Pick Up',
        ),
        dark: dark,
      ),
    ),
  );
  await tester.pump();
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpWidget(const SizedBox());
  Get.delete<TrackingService>(force: true);
}

void main() {
  group('parsing', () {
    test('hazards keep the server order; unknown codes are dropped', () {
      final c = PickupStopCheck.fromRideJson({
        'pickup_hazards': ['intersection', 'warp_zone', 'bus_stop', 'no_road'],
        'pickup_safe_point': {
          'lat': 49.8957,
          'lng': -97.1380,
          'road': 'Main St',
          'distance_m': 41.6,
        },
      });
      expect(c.hazards, [
        PickupHazard.intersection,
        PickupHazard.busStop,
        PickupHazard.noRoad,
      ]);
      expect(c.hasHazards, isTrue);
      expect(c.warning, PickupHazard.intersection);
      expect(c.safePoint!.label, 'Main St · 42 m');
    });

    test('no_road alone is not a warning (but still a hazard)', () {
      final c = PickupStopCheck.fromRideJson({
        'pickup_hazards': ['no_road'],
      });
      expect(c.hasHazards, isTrue);
      expect(c.hasWarning, isFalse);
    });

    test('an older server / garbage sends nothing', () {
      for (final raw in <Object?>[null, 'intersection', 42, {}]) {
        final c = PickupStopCheck.fromRideJson({
          'pickup_hazards': raw,
          'pickup_safe_point': raw,
        });
        expect(c.hasHazards, isFalse);
        expect(c.safePoint, isNull);
      }
      expect(
        PickupSafePoint.tryParse({'lat': 'x', 'lng': 1}),
        isNull,
        reason: 'unparsable lat',
      );
      expect(PickupSafePoint.tryParse({'lat': 91, 'lng': 1}), isNull);
    });

    test('an unnamed safe spot reads "40 m away"', () {
      final s = PickupSafePoint.tryParse({
        'lat': 1,
        'lng': 2,
        'road': null,
        'distance_m': 40,
      });
      expect(s!.label, '40 m away');
    });

    test('reason words match the rider app', () {
      expect(PickupHazard.intersection.reason, "it's at an intersection");
      expect(PickupHazard.crosswalk.reason, "it's on a crosswalk");
      expect(PickupHazard.busStop.reason, "it's a bus stop");
      expect(
        PickupHazard.bridgeTunnel.reason,
        "it's on a bridge or in a tunnel",
      );
      expect(PickupHazard.majorRoad.reason, "it's on a highway or major road");
      expect(PickupHazard.noRoad.reason, isNull);
    });

    test('the booking reads the ride-level fields', () {
      final b = BookingModel.fromJson(
        _ride({
          'pickup_hazards': ['crosswalk'],
        }),
      );
      expect(b.pickupStopCheck.hazards, [PickupHazard.crosswalk]);
      expect(b.pickupStopWarning.hasWarning, isTrue);
      // The rider agreed to the driver's spot: no warning for the new point.
      b.pickupSpot = const PickupSpot(kind: PickupKind.moved, road: 'Main St');
      expect(b.pickupStopWarning.hasWarning, isFalse);
      expect(b.pickupStopCheck.hasHazards, isTrue, reason: 'cancel allowed');
    });

    test('pickup_move_enabled client flag: only literal true is on', () {
      expect(
        ClientConfig.parse({'pickup_move_enabled': true}).pickupMove,
        true,
      );
      for (final v in <Object?>[null, 'true', 1, false]) {
        expect(
          ClientConfig.parse({'pickup_move_enabled': v}).pickupMove,
          false,
        );
      }
      expect(ClientConfig.empty.pickupMove, isFalse);
    });

    test('box texts', () {
      final c = PickupStopCheck.fromRideJson({
        'pickup_hazards': ['bus_stop'],
        'pickup_safe_point': {
          'lat': 1,
          'lng': 2,
          'road': 'Back lane',
          'distance_m': 35,
        },
      });
      expect(
        PickupHazardBox.hazardText(c),
        "Pickup may be hard to stop at: it's a bus stop",
      );
      expect(PickupHazardBox.safeSpotText(c), 'Safer spot: Back lane · 35 m');
    });
  });

  group('pickup sheet', () {
    arsbTestSetUp();

    testWidgets('hazard + safer spot show in the pickup details box', (
      tester,
    ) async {
      await _pump(
        tester,
        BookingModel.fromJson(
          _ride({
            'pickup_hazards': ['intersection'],
            'pickup_safe_point': {
              'lat': 49.8957,
              'lng': -97.138,
              'road': 'Main St',
              'distance_m': 40,
            },
          }),
        ),
      );
      // Even with no other pickup details, the card is there for the box.
      expect(find.byKey(PickupSpotCard.cardKey), findsOneWidget);
      expect(find.byKey(PickupHazardBox.boxKey), findsOneWidget);
      expect(
        find.text("Pickup may be hard to stop at: it's at an intersection"),
        findsOneWidget,
      );
      expect(find.text('Safer spot: Main St · 40 m'), findsOneWidget);
      await _finish(tester);
    });

    testWidgets('dark mode renders the box too', (tester) async {
      await _pump(
        tester,
        BookingModel.fromJson(
          _ride({
            'pickup_hazards': ['major_road'],
            'pickup_note': 'Blue jacket',
          }),
        ),
        dark: true,
      );
      expect(
        find.text(
          "Pickup may be hard to stop at: it's on a highway or major road",
        ),
        findsOneWidget,
      );
      expect(find.byKey(PickupHazardBox.safeSpotKey), findsNothing);
      expect(find.text("Rider's note"), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('no hazards / no_road only: no box, no card', (tester) async {
      await _pump(
        tester,
        BookingModel.fromJson(
          _ride({
            'pickup_hazards': ['no_road'],
          }),
        ),
      );
      expect(find.byKey(PickupHazardBox.boxKey), findsNothing);
      expect(find.byKey(PickupSpotCard.cardKey), findsNothing);
      await _finish(tester);
    });

    testWidgets('"Ask rider to move" shows only with a callback', (
      tester,
    ) async {
      var taps = 0;
      await _pump(
        tester,
        BookingModel.fromJson(_ride()),
        onAskRiderToMove: () => taps++,
      );
      final button = find.byKey(PickupDetailsSheet.askRiderToMoveKey);
      expect(button, findsOneWidget);
      expect(find.text('Ask rider to move'), findsOneWidget);
      await tester.ensureVisible(button);
      await tester.tap(button);
      expect(taps, 1);
      await _finish(tester);

      await _pump(tester, BookingModel.fromJson(_ride()));
      expect(find.byKey(PickupDetailsSheet.askRiderToMoveKey), findsNothing);
      await _finish(tester);
    });
  });
}
