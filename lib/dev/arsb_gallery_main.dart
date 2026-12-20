// Debug-only entry point that shows every ARSB UI widget, in all its states,
// with fake data and no backend:
//
//     flutter run -t lib/dev/arsb_gallery_main.dart
//
// It is a separate `main`, so the real app never includes it, and it refuses
// to start in a release build.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/dev/arsb_ui_gallery.dart';
import 'package:riden_driver_app/l10n/app_localizations.dart';
import 'package:riden_driver_app/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!ArsbUiFlags.galleryAvailable) {
    runApp(const _NotAvailable());
    return;
  }
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  ArsbUiGallery.enableAllFlags();
  runApp(const ArsbGalleryApp());
}

class ArsbGalleryApp extends StatelessWidget {
  const ArsbGalleryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ScreenUtilInit(
      designSize: const Size(390, 844),
      minTextAdapt: true,
      builder: (context, _) => ValueListenableBuilder<ThemeMode>(
        valueListenable: ArsbUiGallery.themeMode,
        builder: (context, mode, _) => GetMaterialApp(
          title: 'Riden Driver - ARSB UI gallery',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: mode,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ArsbUiGallery(),
        ),
      ),
    );
  }
}

class _NotAvailable extends StatelessWidget {
  const _NotAvailable();

  @override
  Widget build(BuildContext context) => const Directionality(
    textDirection: TextDirection.ltr,
    child: Center(child: Text('The ARSB UI gallery is not available in release builds.')),
  );
}

// Referenced so a release build's tree shaker keeps the guard above honest.
// ignore: unused_element
bool get _isRelease => kReleaseMode;
