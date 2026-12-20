// P3 repro: Home embeds NotificationSheet in its Stack (home.dart:1703-1715,
// not a route). A tile tap that routes somewhere then calls Get.back()
// (notification.dart:157-159), which pops whatever route the router just
// pushed. Here openRecord mimics home.dart:706-709 (EarningsRecordDetailScreen
// .open -> a synchronous Get.to push).
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/notification_controller.dart';
import 'package:riden_driver_app/home/notification.dart';
import 'package:riden_driver_app/services/earnings_record_push.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('tapping an earnings row from Home\'s embedded bell keeps the record open',
      (tester) async {
    SharedPreferences.setMockInitialValues({}); // no token: no network
    Get.testMode = true;
    final c = Get.put(NotificationController());
    c.notifications.add(AppNotificationModel(
      id: 'n1', title: 'Earnings adjusted', message: 'm', icon: 'payment',
      timestamp: DateTime.now(), isRead: true,
      data: const {'type': EarningsRecordPush.adjusted, 'ride_id': 'r1'},
    ));
    var opened = 0;
    EarningsRecordPush.openRecord = (id) {
      opened++;
      Get.to(() => Scaffold(body: Text('RECORD $id')));
    };

    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => GetMaterialApp(
        home: Scaffold(
          body: Stack(children: [
            Positioned.fill(
              child: NotificationSheet(
                onHomePressed: () {}, onMenuPressed: () {},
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
    expect(opened, 1, reason: 'the router did open the record');
    expect(find.text('RECORD r1'), findsOneWidget,
        reason: 'the record screen opened by the tap must stay on screen');
    EarningsRecordPush.openRecord = null;
    Get.reset();
  });
}
