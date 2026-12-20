import 'package:riden_driver_app/services/arsb_voice_recorder.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Gets the microphone permission dialog out of the way *before* any safety
/// check-in — a first-ever OS prompt landing in the middle of a live check-in
/// steals the driver's touch and burns seconds of a 30 s window.
class ArsbMicPermission {
  const ArsbMicPermission._();

  static const String _askedKey = 'arsb_mic_asked_v1';

  /// Asks the OS (prompts if undetermined). True when the mic may be used.
  /// Remembers that the driver has been asked.
  static Future<bool> request() async {
    final recorder = DeviceArsbRecorder();
    try {
      final granted = await recorder.ensureAccess();
      await _markAsked();
      return granted;
    } catch (_) {
      return false;
    } finally {
      await recorder.dispose();
    }
  }

  /// For a driver who opted in before this existed (or on another install):
  /// ask once, at rest, so their first check-in does not meet the dialog.
  /// Never when [isBusy] (a ride is on screen). Returns whether it asked.
  static Future<bool> askOnce({
    bool Function()? isBusy,
    Future<bool> Function()? ask,
  }) async {
    try {
      if (isBusy?.call() == true) return false;
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_askedKey) == true) return false;
      await (ask ?? request)();
      await _markAsked();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _markAsked() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_askedKey, true);
    } catch (_) {}
  }
}
