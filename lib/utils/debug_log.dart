import 'package:flutter/foundation.dart';

/// Diagnostics that may carry server bodies, tokens or a driver's details:
/// printed in debug builds only, so release builds never write them to the
/// device log (readable over adb / sysdiagnose).
void debugLog(Object? message) {
  if (kDebugMode) debugPrint('$message');
}
