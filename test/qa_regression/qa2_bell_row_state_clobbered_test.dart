// Home embeds NotificationSheet (home.dart:1956-1967) with onHomePressed =
// setState(_state = online). A bell row whose router hook changes Home's own
// state (document_expiring -> _openDocumentsFromPush sets _state=documents)
// is then followed by _closeAfterRouting -> onHomePressed (notification.dart
// :147-150), which overwrites `documents` with `online`.
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/notification_controller.dart';
import 'package:riden_driver_app/home/home.dart';
import 'package:riden_driver_app/home/notification.dart';
import 'package:riden_driver_app/services/document_expiry_push.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('bell row that opens Documents in Home keeps Documents open', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    Get.testMode = true;
    final c = Get.put(NotificationController());
    c.notifications.add(
      AppNotificationModel(
        id: 'n1',
        title: 'Licence expiring',
        message: 'm',
        icon: 'document',
        timestamp: DateTime.now(),
        isRead: true,
        data: const {
          'type': DocumentExpiryPush.kind,
          'doc': 'drivers_licence',
          'days_left': '3',
        },
      ),
    );
    var state = 'notifications'; // Home's _state (entered from offline)
    DocumentExpiryPush.isBusy = () => false;
    DocumentExpiryPush.openDocumentsHook = () {
      state = 'documents';
      return true;
    };
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (_, _) => GetMaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                Positioned.fill(
                  child: NotificationSheet(
                    onHomePressed: () {
                      // Same rule Home uses (home.dart stateAfterNotifications).
                      final next = stateAfterNotifications(
                        state == 'documents'
                            ? DriverState.documents
                            : DriverState.notifications,
                        DriverState.offline,
                        false,
                      );
                      if (next == DriverState.notifications ||
                          next == DriverState.offline)
                        state = 'offline';
                    },
                    onMenuPressed: () {},
                    onActionPressed: () {},
                    currentActionText: 'x',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Licence expiring'));
    await tester.pumpAndSettle();
    expect(
      state,
      'documents',
      reason: 'Documents opened by the row was replaced by the online map',
    );
    DocumentExpiryPush.openDocumentsHook = null;
    Get.reset();
  });

  test('closing bell from offline returns to offline, not online', () {
    expect(
      stateAfterNotifications(
        DriverState.notifications,
        DriverState.offline,
        false,
      ),
      DriverState.offline,
    );
    expect(
      stateAfterNotifications(DriverState.notifications, null, false),
      DriverState.offline,
    );
    expect(
      stateAfterNotifications(DriverState.notifications, null, true),
      DriverState.online,
    );
    expect(
      stateAfterNotifications(DriverState.documents, DriverState.online, true),
      DriverState.documents,
    );
  });
}
