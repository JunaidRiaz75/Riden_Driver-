// P10-05: DeleteAccountSheet._confirmDelete returns on `!mounted` right after
// the confirm POST. Get.bottomSheet is dismissible, so if the driver swipes the
// sheet away while the request is in flight, the server schedules deletion
// (session dead server-side) but the app never logs out locally.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:riden_driver_app/Menu/Settings/delete_account_sheet.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/apple_token_revoke.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../support/device_harness.dart' show installFakeSecureStorage;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  testWidgets('control: sheet kept open -> signs out', (t) => run(t, dismiss: false));
  testWidgets('deletion that lands after the sheet is dismissed still signs out', (t) => run(t, dismiss: true));
}

Future<void> run(WidgetTester tester, {required bool dismiss}) async {
  {
    Get.reset();
    installFakeSecureStorage();
    SharedPreferences.setMockInitialValues(
        {'is_logged_in': true, 'auth_token': 'a.b.c', 'user_id': 'driver-1'});
    AppleTokenRevoke.isAppleUser = () => false;
    final confirmGate = Completer<http.Response>();
    var confirmed = false;
    await http.runWithClient(() async {
      final auth = Get.put(AuthController());
      ScreenUtil.configure(data: const MediaQueryData(size: Size(390, 844)),
          designSize: const Size(390, 844), splitScreenMode: false, minTextAdapt: false);
      await tester.pumpWidget(GetMaterialApp(home: const Scaffold(body: SizedBox())));
      Get.bottomSheet(const DeleteAccountSheet(), isScrollControlled: true);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'pw');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'DELETE');
      await tester.pump();
      await tester.tap(find.text('Delete my account'));
      await tester.pump();
      if (dismiss) Navigator.of(tester.element(find.byType(DeleteAccountSheet))).pop(); // driver swipes the sheet away while the POST is in flight
      for (var i = 0; i < 10; i++) { await tester.pump(const Duration(milliseconds: 100)); }
      // ignore: avoid_print
      print('sheet present after dismiss=$dismiss: ${find.byType(DeleteAccountSheet).evaluate().length}');
      confirmGate.complete(http.Response(jsonEncode({'deleted': true, 'message': 'ok'}), 200));
      await tester.pump(const Duration(seconds: 1));
      expect(confirmed, isTrue);
      final tok = auth.token.value;
      expect(tok, isEmpty,
          reason: 'server deleted the account but the app kept the session');
    }, () => MockClient((r) async {
      if (r.url.path.endsWith('/me/delete/verify')) {
        return http.Response(jsonEncode({'deletion_token': 'dt', 'expires_in': 600,
            'will_delete': ['x'], 'will_retain': ['y']}), 200);
      }
      if (r.url.path.endsWith('/me/delete')) { confirmed = true; return confirmGate.future; }
      return http.Response('{}', 200);
    }));
  }
}
