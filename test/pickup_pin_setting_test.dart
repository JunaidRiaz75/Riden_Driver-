// Driver pickup-PIN preference (contract: design-preview/pickup-pin-contract.md):
// - BookingModel reads pickup_pin_required / pickup_pin_reason (null = absent);
// - Settings → "Ask riders for a pickup PIN" against a scripted server
//   (GET/PUT /drivers/me/pickup-pin → {enabled}): 404 hides the row, the
//   switch PUTs {enabled} and moves back when the server doesn't store it;
// - the "PIN ride" badge shows on the route card only when the ride needs one.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Menu/Settings/pickup_pin_setting_row.dart';
import 'package:riden_driver_app/Menu/Settings/settings_sheet.dart';
import 'package:riden_driver_app/Ride/ride_detail_cards.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/theme/theme_controller.dart';
import 'package:riden_driver_app/widgets/pickup_pin_badge.dart';

import 'support/device_harness.dart';

const _path = '/drivers/me/pickup-pin';

class _QuietThemeController extends ThemeController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

void main() {
  installFakeSecureStorage();
  Get.testMode = true;

  late Wire wire;
  late List<String> failures;

  setUp(() {
    resetDeviceState();
    Get.reset();
    wire = Wire();
    failures = [];
    AppTypography.useGoogleFonts = false;
  });
  tearDown(() {
    AppTypography.useGoogleFonts = true;
    Get.reset();
  });

  BookingModel ride(Map<String, dynamic> extra) =>
      BookingModel.fromJson({'id': 'r1', 'status': 'driver_assigned', ...extra});

  group('BookingModel pickup PIN fields', () {
    test('reads the stored decision and reason', () {
      final b = ride({'pickup_pin_required': true, 'pickup_pin_reason': 'passenger'});
      expect(b.pickupPinRequired, isTrue);
      expect(b.pickupPinReason, 'passenger');
      final n = ride({'pickup_pin_required': false, 'pickup_pin_reason': null});
      expect(n.pickupPinRequired, isFalse);
      expect(n.pickupPinReason, isNull);
    });

    test('absent (older API) is null, not false; junk is ignored', () {
      expect(ride({}).pickupPinRequired, isNull);
      expect(ride({'pickup_pin_required': 'yes'}).pickupPinRequired, isNull);
      expect(ride({}).pickupPinReason, isNull);
    });
  });

  group('"PIN ride" badge', () {
    Future<void> pumpCard(WidgetTester tester, BookingModel booking) async {
      tester.view.physicalSize = const Size(1170, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      GoogleFonts.config.allowRuntimeFetching = false;
      await tester.pumpWidget(ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (_, _) => MaterialApp(
          theme: ThemeData(brightness: Brightness.dark),
          home: Scaffold(
            body: SingleChildScrollView(
              child: RideRouteCard(
                booking: booking,
                onTrip: false,
                accent: RideCardPalette.green,
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
    }

    testWidgets('shown when pickup_pin_required is true', (tester) async {
      await pumpCard(tester, ride({'pickup_pin_required': true}));
      expect(find.text(PickupPinBadge.label), findsOneWidget);
    });

    testWidgets('not shown when false or absent', (tester) async {
      await pumpCard(tester, ride({'pickup_pin_required': false}));
      expect(find.text(PickupPinBadge.label), findsNothing);
      await pumpCard(tester, ride({}));
      expect(find.text(PickupPinBadge.label), findsNothing);
    });
  });

  Future<void> pumpRow(
    WidgetTester tester,
    FutureOr<http.Response> Function(http.Request) respond, {
    bool wholeSheet = false,
  }) async {
    tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await withServer(wire, respond, () async {
      Get.put(AuthController()).token.value = 'tok';
      Get.put<ThemeController>(_QuietThemeController());
      void noop() {}
      await tester.pumpWidget(ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (context, child) => GetMaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: wholeSheet
                ? SettingsSheet(
                    onHomePressed: noop,
                    onMenuPressed: noop,
                    onBackPressed: noop,
                    onChangePasswordPressed: noop,
                    onDocumentsPressed: noop,
                    onLogoutPressed: noop,
                    onDeleteAccountPressed: noop,
                    onActionPressed: noop,
                    currentActionText: 'Go online',
                  )
                : Column(children: [PickupPinSettingRow(onSaveFailed: failures.add)]),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    });
  }

  Switch switchOf(WidgetTester tester) => tester.widget<Switch>(find.byType(Switch));

  Future<void> tapSwitch(WidgetTester tester, FutureOr<http.Response> Function(http.Request) respond) =>
      withServer(wire, respond, () async {
        await tester.tap(find.byType(Switch));
        await tester.pump();
      });

  testWidgets('the route 404s (older API): no row, one GET, no PUT', (tester) async {
    await pumpRow(tester, (_) => json({'detail': 'Not Found'}, 404));
    expect(wire.to('GET $_path'), hasLength(1));
    expect(find.text(PickupPinSettingRow.title), findsNothing);
    expect(find.byType(Switch), findsNothing);
    expect(wire.to('PUT $_path'), isEmpty);
    expect(wire.stray, isEmpty);
  });

  testWidgets('a 500 or an unreadable body: no row either', (tester) async {
    await pumpRow(tester, (_) => json({'detail': 'boom'}, 500));
    expect(find.text(PickupPinSettingRow.title), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await pumpRow(tester, (_) => json({'nope': 1}));
    expect(find.text(PickupPinSettingRow.title), findsNothing);
  });

  testWidgets('the Settings sheet hosts the row (hidden on 404, shown otherwise)',
      (tester) async {
    await pumpRow(tester, (_) => json({'detail': 'Not Found'}, 404), wholeSheet: true);
    expect(find.byType(PickupPinSettingRow), findsOneWidget);
    expect(find.text(PickupPinSettingRow.title), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await pumpRow(tester, (_) => json({'enabled': false}), wholeSheet: true);
    expect(find.text('Ask riders for a pickup PIN'), findsOneWidget);
    expect(find.text('Riders read you a 4-digit code before you start the trip.'),
        findsOneWidget);
  });

  testWidgets('off by default; turning it on PUTs {enabled: true} and sticks', (tester) async {
    await pumpRow(tester, (_) => json({'enabled': false}));
    expect(switchOf(tester).value, isFalse);

    final put = Completer<http.Response>();
    await tapSwitch(tester, (_) => put.future);
    expect(switchOf(tester).value, isTrue, reason: 'optimistic');
    expect(switchOf(tester).onChanged, isNull, reason: 'locked while saving');

    put.complete(json({'enabled': true}));
    await tester.pump();
    await tester.pump();
    expect(wire.bodyOf(wire.to('PUT $_path').single), {'enabled': true});
    expect(switchOf(tester).value, isTrue);
    expect(switchOf(tester).onChanged, isNotNull);
    expect(failures, isEmpty);
  });

  testWidgets('PUT fails: the switch moves back and the driver is told', (tester) async {
    await pumpRow(tester, (_) => json({'enabled': true}));
    expect(switchOf(tester).value, isTrue);
    await tapSwitch(tester, (_) => json({'detail': 'Internal error'}, 500));
    await tester.pump();
    expect(wire.bodyOf(wire.to('PUT $_path').single), {'enabled': false});
    expect(switchOf(tester).value, isTrue, reason: 'reverted');
    await tapSwitch(tester, (_) => throw http.ClientException('offline'));
    await tester.pump();
    expect(switchOf(tester).value, isTrue);
    expect(failures, hasLength(2));
  });
}
