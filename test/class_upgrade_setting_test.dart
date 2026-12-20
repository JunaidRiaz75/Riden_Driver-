// Settings → "Accept upgrade requests" against a scripted server
// (GET/PUT /drivers/me/dispatch-preferences, API #211):
// - the route 404s (current prod) or errors: no row at all;
// - the server's fallback is off: the row is shown disabled, "Not active in
//   your city yet";
// - otherwise the switch moves at once, PUTs {accept_class_upgrades}, and
//   moves back with an error when the server doesn't store it.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Menu/Settings/class_upgrade_setting_row.dart';
import 'package:riden_driver_app/Menu/Settings/settings_sheet.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/dispatch_preferences_service.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/theme/theme_controller.dart';

import 'support/device_harness.dart';

const _path = '/drivers/me/dispatch-preferences';

/// The real ThemeController starts a once-a-minute timer; a widget test must not
/// leave one pending.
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

  /// Pumps the row (or the whole Settings sheet) with a signed-in driver,
  /// every request answered by [respond], and lets the start-up GET land.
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
                : Column(children: [ClassUpgradeSettingRow(onSaveFailed: failures.add)]),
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

  group('DispatchPreferences.fromJson', () {
    test('reads both fields; a missing choice is the server default (true)', () {
      final p = DispatchPreferences.fromJson(
          {'accept_class_upgrades': false, 'class_upgrade_fallback_enabled': true})!;
      expect(p.acceptClassUpgrades, isFalse);
      expect(p.classUpgradeFallbackEnabled, isTrue);
      final d = DispatchPreferences.fromJson(const {})!;
      expect(d.acceptClassUpgrades, isTrue);
      expect(d.classUpgradeFallbackEnabled, isFalse);
      expect(DispatchPreferences.fromJson('nope'), isNull);
    });
  });

  testWidgets('the route 404s (current prod): no row, one GET, no PUT', (tester) async {
    await pumpRow(tester, (_) => json({'detail': 'Not Found'}, 404));
    expect(wire.to('GET $_path'), hasLength(1));
    expect(find.text(ClassUpgradeSettingRow.title), findsNothing);
    expect(find.byType(Switch), findsNothing);
    expect(wire.to('PUT $_path'), isEmpty);
    expect(wire.stray, isEmpty);
  });

  testWidgets('any other failure (500, junk body): no row either', (tester) async {
    await pumpRow(tester, (_) => json({'detail': 'boom'}, 500));
    expect(find.text(ClassUpgradeSettingRow.title), findsNothing);
    await tester.pumpWidget(const SizedBox()); // a fresh row, a fresh GET
    await pumpRow(tester, (_) => http.Response('<html>', 200));
    expect(find.text(ClassUpgradeSettingRow.title), findsNothing);
    expect(wire.to('GET $_path'), hasLength(2));
    expect(wire.stray, isEmpty);
  });

  testWidgets('the Settings sheet hosts the row and hides it on 404', (tester) async {
    await pumpRow(tester, (_) => json({'detail': 'Not Found'}, 404), wholeSheet: true);
    expect(find.byType(ClassUpgradeSettingRow), findsOneWidget);
    expect(find.text(ClassUpgradeSettingRow.title), findsNothing);
    expect(find.text('Change Password'), findsOneWidget);
  });

  testWidgets('the Settings sheet shows the row when the route answers', (tester) async {
    await pumpRow(
      tester,
      (_) => json({'accept_class_upgrades': true, 'class_upgrade_fallback_enabled': true}),
      wholeSheet: true,
    );
    expect(find.text(ClassUpgradeSettingRow.title), findsOneWidget);
  });

  testWidgets('fallback off on the server: shown disabled, "Not active in your city yet"',
      (tester) async {
    await pumpRow(
      tester,
      (_) => json({'accept_class_upgrades': true, 'class_upgrade_fallback_enabled': false}),
    );
    expect(find.text(ClassUpgradeSettingRow.title), findsOneWidget);
    expect(find.text(ClassUpgradeSettingRow.notActiveSubtitle), findsOneWidget);
    expect(find.text(ClassUpgradeSettingRow.subtitle), findsNothing);
    expect(switchOf(tester).value, isTrue);
    expect(switchOf(tester).onChanged, isNull);
    await tapSwitch(tester, (_) => json({}));
    expect(wire.to('PUT $_path'), isEmpty);
  });

  testWidgets('fallback on: subtitle, switch on; turning it off PUTs and sticks', (tester) async {
    await pumpRow(
      tester,
      (_) => json({'accept_class_upgrades': true, 'class_upgrade_fallback_enabled': true}),
    );
    expect(find.text(ClassUpgradeSettingRow.subtitle), findsOneWidget);
    expect(switchOf(tester).value, isTrue);
    expect(switchOf(tester).onChanged, isNotNull);

    final put = Completer<http.Response>();
    await tapSwitch(tester, (_) => put.future);
    // Optimistic: off at once, and locked while the PUT is in flight.
    expect(switchOf(tester).value, isFalse);
    expect(switchOf(tester).onChanged, isNull);

    put.complete(json({'accept_class_upgrades': false, 'class_upgrade_fallback_enabled': true}));
    await tester.pump();
    await tester.pump();
    final sent = wire.to('PUT $_path').single;
    expect(wire.bodyOf(sent), {'accept_class_upgrades': false});
    expect(switchOf(tester).value, isFalse);
    expect(switchOf(tester).onChanged, isNotNull);
    expect(failures, isEmpty);
  });

  testWidgets('PUT fails (500): the switch moves back and the driver is told', (tester) async {
    await pumpRow(
      tester,
      (_) => json({'accept_class_upgrades': false, 'class_upgrade_fallback_enabled': true}),
    );
    expect(switchOf(tester).value, isFalse);
    await tapSwitch(tester, (_) => json({'detail': 'Internal error'}, 500));
    await tester.pump();
    expect(wire.bodyOf(wire.to('PUT $_path').single), {'accept_class_upgrades': true});
    expect(switchOf(tester).value, isFalse, reason: 'reverted');
    expect(switchOf(tester).onChanged, isNotNull);
    expect(failures, hasLength(1));
  });

  testWidgets('PUT 404 (no driver profile) or a dropped connection: reverted too', (tester) async {
    await pumpRow(
      tester,
      (_) => json({'accept_class_upgrades': true, 'class_upgrade_fallback_enabled': true}),
    );
    await tapSwitch(tester, (_) => json({'detail': 'Driver profile not found'}, 404));
    await tester.pump();
    expect(switchOf(tester).value, isTrue);
    await tapSwitch(tester, (_) => throw http.ClientException('offline'));
    await tester.pump();
    expect(switchOf(tester).value, isTrue);
    expect(failures, hasLength(2));
  });
}
