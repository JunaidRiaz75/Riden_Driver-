import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/l10n/app_localizations.dart';
import 'package:riden_driver_app/services/arsb_store.dart';
import 'package:riden_driver_app/theme/app_theme.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_haptics.dart';

/// Call once at the top of a test file's main().
void arsbTestSetUp() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() {
    // No runtime font download under test (see AppTypography.useGoogleFonts).
    AppTypography.useGoogleFonts = false;
    ArsbHaptics.enabled = false;
    ArsbStores.instance = MemoryArsbStore();
  });
  tearDown(() {
    AppTypography.useGoogleFonts = true;
    ArsbUiFlags.resetForTests();
    ArsbStores.resetForTests();
    ArsbHaptics.enabled = true;
  });
}

/// The app's real themes + the generated localisation delegates, around
/// [child], with the knobs the ARSB brief asks to be tested at: light / dark,
/// text scale 0.85x - 1.3x, a 320 px wide phone, reduced motion.
Widget arsbTestApp(
  Widget child, {
  bool dark = false,
  double textScale = 1.0,
  Size size = const Size(390, 844),
  bool disableAnimations = false,
  bool scaffold = true,
}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.lightTheme,
    darkTheme: AppTheme.darkTheme,
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, home) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        size: size,
        textScaler: TextScaler.linear(textScale),
        disableAnimations: disableAnimations,
      ),
      child: home!,
    ),
    home: scaffold ? Scaffold(body: Center(child: child)) : child,
  );
}

/// Sets the test surface to a phone-sized viewport.
void useSurface(WidgetTester tester, {Size size = const Size(390, 844)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}
