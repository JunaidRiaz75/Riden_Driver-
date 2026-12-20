// P3-1 companion: the bell row closes the sheet without popping the screen
// it opened — embedded in Home (closes via onHomePressed) and shown via
// Get.bottomSheet (riden_top_bar.dart).
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/notification_controller.dart';
import 'package:riden_driver_app/home/notification.dart';
import 'package:riden_driver_app/services/earnings_record_push.dart';
import 'package:shared_preferences/shared_preferences.dart';

void _seed() {
  SharedPreferences.setMockInitialValues({});
  Get.testMode = true;
  final c = Get.put(NotificationController());
  c.notifications.add(AppNotificationModel(
    id: 'n1', title: 'Earnings adjusted', message: 'm', icon: 'payment',
    timestamp: DateTime.now(), isRead: true,
    data: const {'type': EarningsRecordPush.adjusted, 'ride_id': 'r1'},
  ));
  EarningsRecordPush.openRecord =
      (id) => Get.to(() => Scaffold(body: Text('RECORD $id')));
}

void main() {
  tearDown(() {
    EarningsRecordPush.openRecord = null;
    Get.reset();
  });

  testWidgets('embedded sheet closes through onHomePressed', (tester) async {
    _seed();
    var closed = 0;
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => GetMaterialApp(
        home: Scaffold(
          body: Stack(children: [
            Positioned.fill(
              child: NotificationSheet(
                onHomePressed: () => closed++, onMenuPressed: () {},
                onActionPressed: () {}, currentActionText: 'x',
              ),
            ),
          ]),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Earnings adjusted'));
    await tester.pumpAndSettle();
    expect(closed, 1);
    expect(find.text('RECORD r1'), findsOneWidget);
  });

  testWidgets('Get.bottomSheet copy is removed, opened screen stays',
      (tester) async {
    _seed();
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => const GetMaterialApp(
        home: Scaffold(body: Text('HOME')),
      ),
    ));
    Get.bottomSheet(
      NotificationSheet(
        onHomePressed: () => Get.back(), onMenuPressed: () => Get.back(),
        onActionPressed: () => Get.back(), currentActionText: 'Close',
      ),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Earnings adjusted'));
    await tester.pumpAndSettle();
    expect(find.text('RECORD r1'), findsOneWidget);
    expect(find.text('Earnings adjusted'), findsNothing,
        reason: 'the sheet must be gone');
    // Back from the record lands on Home, not on the stale sheet.
    Get.back();
    await tester.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);
    expect(find.text('Earnings adjusted'), findsNothing);
  });
}
