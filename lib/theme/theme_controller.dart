import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'dart:async';
import 'package:riden_driver_app/services/map_cache_service.dart';

class ThemeController extends GetxController with WidgetsBindingObserver {
  /// App-controlled theme mode.
  ///
  /// Default follows the phone's own Light/Dark Mode setting, same as the
  /// driver expects from any other app — a manual choice in Settings
  /// overrides it until they pick "Match phone setting" again.
  final Rx<ThemeMode> themeMode = ThemeMode.system.obs;

  /// Whether to use time-based automatic theme switching. Off by default:
  /// it used to compete with (and silently override) the phone's own
  /// Light/Dark Mode setting on a clock, which is not what "follow my
  /// phone's setting" means.
  final Rx<bool> useTimeBasedTheme = false.obs;

  /// Evening start time (default: 6 PM = 18:00)
  final Rx<TimeOfDay> eveningStartTime = const TimeOfDay(hour: 18, minute: 0).obs;

  /// Morning start time (default: 6 AM = 06:00)
  final Rx<TimeOfDay> morningStartTime = const TimeOfDay(hour: 6, minute: 0).obs;

  Timer? _themeCheckTimer;

  /// The effective dark/light state — in "system" mode, `themeMode.value`
  /// stays `ThemeMode.system` forever (that's the whole point: Flutter
  /// resolves it against the phone's own setting), so callers that need an
  /// actual yes/no (the map style, the car badge) must check the phone's
  /// live brightness here rather than comparing the enum directly.
  bool get isDark => switch (themeMode.value) {
        ThemeMode.dark => true,
        ThemeMode.light => false,
        ThemeMode.system =>
          WidgetsBinding.instance.platformDispatcher.platformBrightness ==
              Brightness.dark,
      };

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    // Initialize time-based theme check
    _initializeTimeBasedTheme();
  }

  /// The phone flipped Light/Dark Mode (or the day/night schedule fired)
  /// while in "Match phone setting" mode. `themeMode.value` doesn't change
  /// (it's already `.system`), so nothing else would notice — the map and
  /// car badge only refresh when something calls `loadMapStyle()`.
  @override
  void didChangePlatformBrightness() {
    super.didChangePlatformBrightness();
    if (themeMode.value == ThemeMode.system) {
      themeMode.refresh();
      try {
        MapCacheService().loadMapStyle();
      } catch (_) {}
    }
  }

  void _initializeTimeBasedTheme() {
    // Check immediately
    _updateThemeBasedOnTime();

    // Check every minute
    _themeCheckTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      _updateThemeBasedOnTime();
    });
  }

  void _updateThemeBasedOnTime() {
    if (!useTimeBasedTheme.value) return;

    final now = TimeOfDay.now();
    final currentMinutes = now.hour * 60 + now.minute;
    final eveningMinutes = eveningStartTime.value.hour * 60 + eveningStartTime.value.minute;
    final morningMinutes = morningStartTime.value.hour * 60 + morningStartTime.value.minute;

    // Determine if we're in evening/night hours
    final isEveningHours = currentMinutes >= eveningMinutes || currentMinutes < morningMinutes;

    if (isEveningHours && !isDark) {
      setDark(); // Evening = dark theme
    } else if (!isEveningHours && isDark) {
      setLight(); // Morning = white theme
    }
  }

  void setDark() {
    themeMode.value = ThemeMode.dark;
    Get.changeThemeMode(ThemeMode.dark);
    try {
      MapCacheService().loadMapStyle();
    } catch (_) {}
  }

  void setLight() {
    themeMode.value = ThemeMode.light;
    Get.changeThemeMode(ThemeMode.light);
    try {
      MapCacheService().loadMapStyle();
    } catch (_) {}
  }

  void setSystem() {
    themeMode.value = ThemeMode.system;
    Get.changeThemeMode(ThemeMode.system);
    try {
      MapCacheService().loadMapStyle();
    } catch (_) {}
  }

  void toggleTheme() {
    if (isDark) {
      setLight();
    } else {
      setDark();
    }
  }

  /// Enable automatic time-based theme switching
  void enableTimeBasedTheme({
    TimeOfDay? eveningStart,
    TimeOfDay? morningStart,
  }) {
    if (eveningStart != null) {
      eveningStartTime.value = eveningStart;
    }
    if (morningStart != null) {
      morningStartTime.value = morningStart;
    }
    useTimeBasedTheme.value = true;
    _updateThemeBasedOnTime();
  }

  /// Disable automatic time-based theme switching
  void disableTimeBasedTheme() {
    useTimeBasedTheme.value = false;
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _themeCheckTimer?.cancel();
    super.onClose();
  }
}
