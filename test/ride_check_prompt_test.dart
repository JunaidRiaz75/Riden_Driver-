// The driver's "Everything OK?" safety check-in: the `ride_check` socket
// frame (backend ride_check_service.py) shows a non-blocking banner; "Yes"
// dismisses it, "I need help" opens the driver SOS flow.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';
import 'package:riden_driver_app/services/ride_check_prompt.dart';
import 'package:riden_driver_app/widgets/arsb_top_layer.dart';
import 'package:riden_driver_app/widgets/ride_check_banner.dart';

BookingModel _ride(String id, String status) =>
    BookingModel.fromJson({'id': id, 'status': status});

Widget _app(Widget home) => ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (context, child) => GetMaterialApp(theme: ThemeData.dark(), home: home),
    );

void main() {
  late Rxn<BookingModel> booking;
  late int sosOpened;

  setUp(() {
    booking = Rxn<BookingModel>();
    sosOpened = 0;
    RideCheckPrompt.silent = true;
    RideCheckPrompt.bookingSource = () => booking;
    RideCheckPrompt.openSos = () => sosOpened++;
  });

  tearDown(() {
    RideCheckPrompt.resetForTest();
    ArsbTopLayer.hideAll();
    Get.reset();
  });

  group('wording', () {
    test('kinds parse, unknown ones fall back', () {
      expect(rideCheckKindFrom('long_stop'), RideCheckKind.longStop);
      expect(rideCheckKindFrom(' ROUTE_DEVIATION '), RideCheckKind.routeDeviation);
      expect(rideCheckKindFrom('something_new'), RideCheckKind.other);
      expect(rideCheckKindFrom(null), RideCheckKind.other);
    });

    test("the server's message wins, else a line for the kind", () {
      final own = RideCheck.fromFrame(
          {'event': 'ride_check', 'kind': 'long_stop', 'ride_id': 'r1', 'message': 'Is all OK?'});
      expect(rideCheckMessage(own), 'Is all OK?');
      final bare = RideCheck.fromFrame({'kind': 'route_deviation'});
      expect(rideCheckMessage(bare), contains('expected route'));
      expect(bare.rideId, '');
    });

    test('only the active ride (or an unknown one) matches', () {
      expect(rideCheckMatches('r1', null), isTrue);
      expect(rideCheckMatches('', 'r1'), isTrue);
      expect(rideCheckMatches('r1', 'r1'), isTrue);
      expect(rideCheckMatches('r2', 'r1'), isFalse);
    });
  });

  group('prompt', () {
    testWidgets('a ride_check frame shows the banner; Yes dismisses', (tester) async {
      booking.value = _ride('r1', 'started');
      await tester.pumpWidget(_app(const Scaffold(body: SizedBox.expand())));

      DriverSocketService.I.handleFrameForTest(
          {'event': 'ride_check', 'kind': 'long_stop', 'ride_id': 'r1', 'message': 'Stopped a while.'});
      await tester.pumpAndSettle();

      expect(find.byType(RideCheckBanner), findsOneWidget);
      expect(find.text(rideCheckTitle), findsOneWidget);
      expect(find.text('Stopped a while.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ride_check_ok')));
      await tester.pumpAndSettle();
      expect(RideCheckPrompt.isShowing, isFalse);
      expect(sosOpened, 0);
    });

    testWidgets('"I need help" hides the banner and opens SOS', (tester) async {
      booking.value = _ride('r1', 'started');
      await tester.pumpWidget(_app(const Scaffold(body: SizedBox.expand())));
      RideCheckPrompt.handleFrame({'event': 'ride_check', 'kind': 'route_deviation', 'ride_id': 'r1'});
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('ride_check_help')));
      await tester.pumpAndSettle();
      expect(sosOpened, 1);
      expect(RideCheckPrompt.isShowing, isFalse);
    });

    testWidgets('never blocks: the map beneath still takes touches', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      var underneath = 0;
      booking.value = _ride('r1', 'started');
      await tester.pumpWidget(_app(Scaffold(
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => underneath++,
          child: const SizedBox.expand(),
        ),
      )));
      RideCheckPrompt.handleFrame({'event': 'ride_check', 'kind': 'long_stop', 'ride_id': 'r1'});
      await tester.pumpAndSettle();

      // Bottom of the screen — where the ride sheet and nav controls live.
      await tester.tapAt(const Offset(195, 780));
      expect(underneath, 1);
      expect(RideCheckPrompt.isShowing, isTrue);
      RideCheckPrompt.hide();
      await tester.pump();
    });

    testWidgets("a check for another ride is ignored", (tester) async {
      booking.value = _ride('r1', 'started');
      await tester.pumpWidget(_app(const Scaffold(body: SizedBox.expand())));
      expect(RideCheckPrompt.handleFrame({'event': 'ride_check', 'ride_id': 'r2'}), isFalse);
      await tester.pumpAndSettle();
      expect(find.byType(RideCheckBanner), findsNothing);
    });

    testWidgets('goes away when the ride finishes', (tester) async {
      booking.value = _ride('r1', 'started');
      await tester.pumpWidget(_app(const Scaffold(body: SizedBox.expand())));
      RideCheckPrompt.handleFrame({'event': 'ride_check', 'ride_id': 'r1'});
      await tester.pumpAndSettle();
      expect(RideCheckPrompt.isShowing, isTrue);

      booking.value = _ride('r1', 'completed');
      await tester.pumpAndSettle();
      expect(RideCheckPrompt.isShowing, isFalse);
    });
  });
}
