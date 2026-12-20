import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/services/arsb_store.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';

import '../support/arsb_test_app.dart';

void main() {
  arsbTestSetUp();

  group('ArsbPalette', () {
    Future<ArsbPalette> palette(WidgetTester tester, {required bool dark}) async {
      late ArsbPalette p;
      await tester.pumpWidget(
        arsbTestApp(
          Builder(
            builder: (context) {
              p = ArsbPalette.of(context);
              return const SizedBox();
            },
          ),
          dark: dark,
        ),
      );
      await tester.pump(const Duration(seconds: 1)); // theme cross-fade
      return p;
    }

    testWidgets('takes its accents from the app tokens', (tester) async {
      final p = await palette(tester, dark: false);
      expect(p.success, RidenColors.successGreen);
      expect(p.warning, RidenColors.warningGold);
      expect(p.info, RidenColors.accentCyan);
      expect(p.primary, RidenColors.primaryBlue);
    });

    testWidgets('follows the theme: surfaces and text differ light vs dark', (tester) async {
      final light = await palette(tester, dark: false);
      final dark = await palette(tester, dark: true);
      expect(light.dark, isFalse);
      expect(dark.dark, isTrue);
      expect(light.sheet, AppColors.lightSheetBackground);
      expect(dark.sheet, RidenColors.sheetBackground);
      expect(light.onSurface, isNot(dark.onSurface));
      expect(light.successContainer, isNot(dark.successContainer));
    });

    for (final dark in [false, true]) {
      testWidgets('text on every container meets WCAG AA (dark=$dark)', (tester) async {
        final p = await palette(tester, dark: dark);
        final pairs = <String, List<Color>>{
          'success': [p.onSuccessContainer, p.successContainer],
          'warning': [p.onWarningContainer, p.warningContainer],
          'error': [p.onErrorContainer, p.errorContainer],
          'info': [p.onInfoContainer, p.infoContainer],
          'body': [p.onSurface, p.surface],
          'sheet body': [p.onSurface, p.sheet],
          'muted on sheet': [p.onSurfaceVariant, p.sheet],
          'link on sheet': [p.link, p.sheet],
          'error title on sheet': [p.error, p.sheet],
        };
        pairs.forEach((name, c) {
          expect(
            ArsbPalette.contrast(c[0], c[1]),
            greaterThanOrEqualTo(4.5),
            reason: '$name dark=$dark',
          );
        });
      });
    }
  });

  group('ArsbUiFlags', () {
    test('every flag defaults to OFF', () {
      ArsbUiFlags.resetForTests();
      expect(ArsbUiFlags.aiStatusIndicator, isFalse);
      expect(ArsbUiFlags.livenessFeedback, isFalse);
      expect(ArsbUiFlags.documentExpiryBanner, isFalse);
      expect(ArsbUiFlags.riskChallenge, isFalse);
      expect(ArsbUiFlags.earningsForecastRow, isFalse);
      expect(ArsbUiFlags.matchingHints, isFalse);
    });

    test('a test can flip a flag and put it back', () {
      ArsbUiFlags.riskChallenge = true;
      expect(ArsbUiFlags.riskChallenge, isTrue);
      ArsbUiFlags.resetForTests();
      expect(ArsbUiFlags.riskChallenge, isFalse);
    });

    test('the gallery is available in debug test runs only via kDebugMode', () {
      expect(ArsbUiFlags.galleryAvailable, isTrue); // flutter test is debug
    });
  });

  group('ArsbStore', () {
    test('memory store round-trips and ignores wrong types', () async {
      final s = MemoryArsbStore();
      await s.write('a', 3);
      expect(s.read<int>('a'), 3);
      expect(s.read<String>('a'), isNull);
      await s.remove('a');
      expect(s.read<int>('a'), isNull);
      expect(s.keys, isEmpty);
    });

    test('GetStorage store falls back to memory when storage is unavailable', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final s = GetStorageArsbStore(container: 'arsb_test_unavailable');
      await s.ensureReady(); // path_provider has no host plugin under test
      await s.write('k', 'v');
      expect(s.read<String>('k'), 'v');
      expect(s.keys, contains('k'));
      await s.remove('k');
      expect(s.read<String>('k'), isNull);
    });
  });
}
