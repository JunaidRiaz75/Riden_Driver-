import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Menu/Complaint/complaint.dart';

import 'support/arsb_test_app.dart';

Widget _app({required bool isNameChangeRequest}) {
  return ScreenUtilInit(
    designSize: const Size(390, 844),
    builder: (_, _) => arsbTestApp(
      ComplaintSheet(
        onHomePressed: () {},
        onMenuPressed: () {},
        onBackPressed: () {},
        onActionPressed: () {},
        currentActionText: 'Go Online',
        initialComplaintType: isNameChangeRequest ? 'account' : null,
        initialTitle: isNameChangeRequest ? 'Name Change Request' : null,
        initialDescription: isNameChangeRequest
            ? 'Request a name change.'
            : null,
        isNameChangeRequest: isNameChangeRequest,
      ),
      scaffold: true,
    ),
  );
}

void main() {
  arsbTestSetUp();

  tearDown(Get.reset);

  testWidgets('name change request hides complaint type and changes heading', (
    tester,
  ) async {
    useSurface(tester);
    await tester.pumpWidget(_app(isNameChangeRequest: true));

    expect(find.text('Name Change Request').first, findsOneWidget);
    expect(find.text('Complaint Type'), findsNothing);
    expect(find.text('Description'), findsOneWidget);
    expect(find.text('Attachments'), findsNothing);
  });

  testWidgets('standard complaint keeps its type selector and heading', (
    tester,
  ) async {
    useSurface(tester);
    await tester.pumpWidget(_app(isNameChangeRequest: false));

    expect(find.text('Submit Complaint Tickets'), findsOneWidget);
    expect(find.text('Complaint Type'), findsOneWidget);
    expect(find.text('Attachments'), findsOneWidget);
  });
}
