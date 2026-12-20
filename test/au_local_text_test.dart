// Australian drivers saw "Call 911" on the Support sheet and a Canadian
// "Class 4" licence on the sign-up requirements sheet.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/utils/driver_requirements.dart';
import 'package:riden_driver_app/utils/emergency_number.dart';
import 'package:riden_driver_app/widgets/emergency_number_builder.dart';

void main() {
  tearDown(() {
    EmergencyNumber.resetForTests();
    EmergencyNumber.detector = EmergencyNumber.detect;
  });

  group('licence requirement line', () {
    test('Canada keeps Class 4', () {
      expect(DriverRequirements.licence('CA'), contains('Class 4'));
    });
    test('Australia asks for a full Australian licence, no Class 4', () {
      final line = DriverRequirements.licence('au');
      expect(line, contains('Australian'));
      expect(line, isNot(contains('Class')));
    });
    test('elsewhere or unknown: a plain full licence', () {
      expect(DriverRequirements.licence('US'), isNot(contains('Class')));
      expect(DriverRequirements.licence(null), isNot(contains('Class')));
    });
  });

  group('emergency call label', () {
    test('never guesses a number before one is known', () {
      expect(EmergencyNumber.callLabel(), 'Call Emergency');
      expect(EmergencyNumber.callLabel('000'), 'Call 000');
    });

    test('resolve remembers the number for the next label', () async {
      EmergencyNumber.detector = () async => '000';
      expect(
        await EmergencyNumber.resolve(serverWait: Duration.zero),
        '000',
      );
      expect(EmergencyNumber.callLabel(), 'Call 000');
    });

    testWidgets('Support button reads Call 000 in Australia', (tester) async {
      EmergencyNumber.detector = () async => '000';
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: EmergencyNumberBuilder(builder: (_, label) => Text(label)),
      ));
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Call 000'), findsOneWidget);
      expect(find.text('Call 911'), findsNothing);
    });
  });
}
