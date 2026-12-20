import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/splash/splash_screen.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/initial_binding.dart';
import 'package:riden_driver_app/theme/app_theme.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:riden_driver_app/firebase_options.dart';
import 'package:riden_driver_app/theme/theme_controller.dart';
import 'package:riden_driver_app/services/fcm_service.dart';
import 'package:riden_driver_app/l10n/app_localizations.dart';
import 'package:riden_driver_app/widgets/sos/driver_sos_layer.dart';
import 'package:riden_driver_app/services/app_update_gate.dart';
import 'package:riden_driver_app/utils/market_currency.dart';
import 'package:riden_driver_app/widgets/app_update_gate_layer.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/map/mapbox_config.dart';
import 'package:riden_driver_app/auth/phone_verification.dart';
import 'package:riden_driver_app/auth/post_sign_in.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Mapbox: the built-in public token (or a --dart-define override).
  MapboxConfig.init();

  // Phones: portrait only. The phone is mounted upright on a windscreen or
  // vent, and a layout that flips mid-ride is a hazard rather than a feature.
  // Tablets may rotate (iPad multitasking needs every orientation; a tablet
  // mounted landscape is common); there the scale is capped and content keeps
  // a phone-like width (utils/tablet_layout.dart).
  await TabletLayout.applyOrientations();

  // The driver's market currency from the last session, so amounts the API
  // sends without a currency code show the market's symbol from the start.
  await MarketCurrency.load();

  // The screen is kept awake while the driver is ONLINE, not for the whole
  // session — see AuthController.setOnlineStatus. Holding it from launch meant
  // an idle, offline app sat there draining the battery for no reason.
  // Firebase config may be missing on iOS until GoogleService-Info.plist is
  // added; keep the app bootable so auth/push are the only degraded features.
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    // Crash + uncaught-error reporting. Both hooks still let the error
    // propagate (Flutter's own red-screen / the normal crash) — this only
    // adds reporting, never changes what the driver sees.
    FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;
    PlatformDispatcher.instance.onError = (error, stack) {
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
      return false;
    };
    // Bounded: FCM init includes a network round trip (token registration),
    // which on a bad connection held the first frame back for up to a
    // minute. Past the deadline the app starts and push catches up via
    // onTokenRefresh / the next registerToken call.
    await FCMService.initialize().timeout(const Duration(seconds: 8));
  } catch (e) {
    debugPrint('Firebase initialization failed: $e');
  }
  try {
    await FCMService.captureLaunchMessage().timeout(const Duration(seconds: 2));
  } catch (e) {
    debugPrint('Could not capture launch notification: $e');
  }

  // Forced / suggested update + the routing base URL from GET
  // /config/client-flags. Started before runApp so its back-button guard runs
  // ahead of the navigator's; the check is fire-and-forget and shows nothing
  // unless the server names a minimum or latest version above this build.
  AppUpdateGate.I.start();
  // A driver call refused with 403 PHONE_NOT_VERIFIED opens the mandatory
  // mobile-number check (authed_http reports it).
  PhoneVerification.onRequired = openPhoneVerifyGate;
  runApp(const MyApp());
  // Permission prompts and FCM token registration (which can need the
  // network) must not hold the first screen or splash routing.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(_initializeFcm());
  });
}

Future<void> _initializeFcm() async {
  try {
    await FCMService.initialize().timeout(const Duration(seconds: 8));
  } catch (e) {
    debugPrint('Firebase messaging initialization failed: $e');
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    // ScreenUtil wraps the entire app: the 390x844 phone design on a phone,
    // a capped scale on a tablet so .sp/.w/.h don't double
    // (utils/tablet_layout.dart).
    return AdaptiveScreenUtilInit(
      splitScreenMode: true, // Support split-screen
      builder: (context, child) {
        return GetBuilder<ThemeController>(
          init: ThemeController(),
          // Theme state is app-wide and must survive adaptive layout rebuilds.
          autoRemove: false,
          builder: (themeController) {
            return GetMaterialApp(
              initialBinding: InitialBinding(),
              title: 'Riden Driver',
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: themeController.themeMode.value,
              // gen-l10n: the ARSB UI layer's strings (lib/l10n/app_en.arb).
              // English only for now; existing screens keep their own text.
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,

              // ✅ Clamp textScaleFactor globally so system font settings can't break layouts
              builder: (context, widget) {
                final mediaQuery = MediaQuery.of(context);
                return MediaQuery(
                  data: mediaQuery.copyWith(
                    textScaler: mediaQuery.textScaler.clamp(
                      minScaleFactor: 1.0,
                      maxScaleFactor: 1.2, // Allow slight scaling but cap it
                    ),
                  ),
                  // Tablets: content in a centred phone-width column, maps
                  // and backgrounds full-bleed (utils/tablet_layout.dart).
                  child: TabletSafeAreaColumn(
                    // Driver SOS: above every route, so the countdown and the
                    // SOS screen survive any navigation underneath.
                    child: DriverSosLayer(
                      // Forced / suggested update (client flags). Under the
                      // SOS layer so an active SOS is never hidden by it.
                      child: AppUpdateGateLayer(
                        // Staging / test builds (RIDEN_API_HOST not
                        // production) wear a corner banner so a tester never
                        // mistakes them for the live app.
                        child: ApiConstants.isNonProduction
                            ? Banner(
                                message: 'STAGING',
                                location: BannerLocation.topEnd,
                                child: widget ?? const SizedBox.shrink(),
                              )
                            : widget ?? const SizedBox.shrink(),
                      ),
                    ),
                  ),
                );
              },
              home: child,
              debugShowCheckedModeBanner: false,
            );
          },
        );
      },
      child: const Splash(),
    );
  }
}

class MyHomePage extends StatefulWidget {
  const MyHomePage({super.key, required this.title});

  final String title;

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  int _counter = 0;

  void _incrementCounter() {
    setState(() {
      _counter++;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,

        title: Text(widget.title),
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('You have pushed the button this many times:'),
            Text(
              '$_counter',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _incrementCounter,
        tooltip: 'Increment',
        child: const Icon(Icons.add),
      ),
    );
  }
}
