import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:riden_driver_app/auth/account_recovery_screen.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  setUp(() {
    Get.testMode = true;
    RidenSnackbar.debugSink = (_, _, _) {};
  });

  tearDown(() {
    RidenSnackbar.debugSink = null;
    Get.reset();
  });

  testWidgets('submits prefilled recovery details to the recovery endpoint', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late http.Request request;

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          ScreenUtilInit(
            designSize: const Size(390, 844),
            builder: (_, _) => GetMaterialApp(
              home: AccountRecoveryScreen(
                requestFormOnly: true,
                initialName: 'John Smith',
                initialEmail: 'user@example.com',
                initialPhone: '+1234567890',
                initialLicense: 'LICENSE_NUMBER',
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        final noteField = find.byType(TextField).last;
        await tester.ensureVisible(noteField);
        await tester.enterText(noteField, 'I lost access to my old phone.');
        await tester.ensureVisible(find.text('Submit'));
        await tester.pump();
        await tester.tap(find.text('Submit'));
        await tester.pump();
        await tester.pump();
      },
      () => MockClient((r) async {
        request = r;
        return http.Response(jsonEncode({'success': true}), 200);
      }),
    );

    expect(request.method, 'POST');
    expect(request.url.path, '/auth/recovery/requests');
    expect(jsonDecode(request.body), {
      'name': 'John Smith',
      'email': 'user@example.com',
      'phone_on_file': '+1234567890',
      'license_number': 'LICENSE_NUMBER',
      'note': 'I lost access to my old phone.',
    });
  });
}
