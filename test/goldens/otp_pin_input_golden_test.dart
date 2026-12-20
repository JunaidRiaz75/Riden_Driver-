import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';
import 'package:riden_driver_app/widgets/otp_pin_input.dart';

import '../support/arsb_test_app.dart';

/// The OTP pin input in its states, light and dark. Regenerate with
///   flutter test --update-goldens test/goldens/otp_pin_input_golden_test.dart
/// (flutter test's default font, so the digits are blocks; the gallery shows
/// the real typography).
void main() {
  arsbTestSetUp();

  Widget sheet() => Builder(
    builder: (context) {
      final p = ArsbPalette.of(context);
      Widget row(String label, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(label, style: AppTypography.caption(p.onSurfaceVariant)),
            ),
            child,
          ],
        ),
      );
      return Container(
        key: const Key('golden'),
        width: 390,
        padding: const EdgeInsets.symmetric(vertical: 24),
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            row('empty', const OtpPinInput(value: '', onChanged: _noop, autofocus: false)),
            row('2 of 4', const OtpPinInput(value: '48', onChanged: _noop, autofocus: false)),
            row('complete', const OtpPinInput(value: '4821', onChanged: _noop, autofocus: false)),
            row('wrong code', const OtpPinInput(value: '', onChanged: _noop, autofocus: false, hasError: true)),
            row('disabled (time is up)', const OtpPinInput(value: '48', onChanged: _noop, autofocus: false, enabled: false)),
          ],
        ),
      );
    },
  );

  for (final dark in [false, true]) {
    final name = dark ? 'dark' : 'light';
    testWidgets('OTP pin input, $name', (tester) async {
      useSurface(tester, size: const Size(390, 760));
      await tester.pumpWidget(
        arsbTestApp(sheet(), dark: dark, size: const Size(390, 760), scaffold: true),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await expectLater(
        find.byKey(const Key('golden')),
        matchesGoldenFile('otp_pin_input_$name.png'),
      );
    });
  }
}

void _noop(String _) {}
