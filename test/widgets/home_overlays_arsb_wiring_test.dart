import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/controllers/ai_status_controller.dart';
import 'package:riden_driver_app/controllers/earning_controller.dart';
import 'package:riden_driver_app/controllers/earnings_forecast_row_controller.dart';
import 'package:riden_driver_app/widgets/ai_status_pill.dart';
import 'package:riden_driver_app/widgets/earnings_forecast_row.dart';
import 'package:riden_driver_app/widgets/online_header.dart';
import 'package:riden_driver_app/widgets/state_overlays.dart';

import '../support/arsb_test_app.dart';

/// The real controller needs the whole auth stack to boot.
class _FakeEarningController extends EarningController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

/// How the ARSB widgets are wired into the real Home overlays: with every flag
/// off nothing from the layer is in the tree.
void main() {
  arsbTestSetUp();
  tearDown(Get.reset);

  Future<void> pumpOnline(WidgetTester tester, {bool expanded = false}) async {
    useSurface(tester);
    Get.put<EarningController>(_FakeEarningController());
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (_, _) => arsbTestApp(
          OnlineOverlay(
            onAction: () {},
            onHome: () {},
            onMenu: () {},
            onNotificationTap: () {},
            onHeaderTap: () {},
            isHeaderExpanded: expanded,
            onSeeMoreDetails: () {},
          ),
          scaffold: false,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  group('D-1 AI status pill', () {
    testWidgets('flag off: not in the tree and no controller is created', (tester) async {
      await pumpOnline(tester);
      expect(find.byType(AiStatusPill), findsNothing);
      expect(Get.isRegistered<AiStatusController>(), isFalse);
    });

    testWidgets('flag on: the pill is placed under the header', (tester) async {
      ArsbUiFlags.aiStatusIndicator = true;
      await pumpOnline(tester);
      expect(find.byType(AiStatusPill), findsOneWidget);
      expect(Get.isRegistered<AiStatusController>(), isTrue);
    });

    testWidgets('flag on but the header is expanded: the pill steps aside', (tester) async {
      ArsbUiFlags.aiStatusIndicator = true;
      await pumpOnline(tester, expanded: true);
      expect(find.byType(AiStatusPill), findsNothing);
    });

    testWidgets('flag on, status endpoint forbidden: shows nothing', (tester) async {
      ArsbUiFlags.aiStatusIndicator = true;
      await pumpOnline(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('AI Active'), findsNothing);
      expect(find.text('Manual Mode'), findsNothing);
    });
  });

  group('D-5 forecast row in the expanded Home header', () {
    Future<void> pumpHeader(WidgetTester tester, {required bool expanded}) async {
      useSurface(tester);
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => arsbTestApp(
            OnlineHeader(
              income: '\$100.00',
              isExpanded: expanded,
              earningsHidden: false,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('flag off: not in the tree, no controller, no request', (tester) async {
      await pumpHeader(tester, expanded: true);
      expect(find.byType(EarningsForecastRow), findsNothing);
      expect(Get.isRegistered<EarningsForecastRowController>(), isFalse);
    });

    testWidgets('flag on and expanded: the row is under the stat cards', (tester) async {
      ArsbUiFlags.earningsForecastRow = true;
      await pumpHeader(tester, expanded: true);
      expect(find.byType(EarningsForecastRow), findsOneWidget);
      // the real repository has no session here: no forecast, so nothing is drawn
      expect(find.text('Forecast this week'), findsNothing);
    });

    testWidgets('flag on but the header is collapsed: no row', (tester) async {
      ArsbUiFlags.earningsForecastRow = true;
      await pumpHeader(tester, expanded: false);
      expect(find.byType(EarningsForecastRow), findsNothing);
    });
  });
}
