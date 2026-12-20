import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:riden_driver_app/models/go_online_refusal.dart';

/// "Can't go online" with the server's reason, word for word, and — when the
/// driver can fix it from the app — a button to the vehicle screens.
/// Resolves to the fix the driver chose, or [GoOnlineFix.none] (OK /
/// dismissed). The driver stays offline either way.
Future<GoOnlineFix> showGoOnlineBlockedDialog(
  BuildContext context,
  GoOnlineRefusal refusal,
) async {
  final label = refusal.fixLabel;
  final chosen = await showDialog<GoOnlineFix>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('go-online-blocked'),
      title: Text(refusal.dialogTitle),
      content: Text(refusal.message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, GoOnlineFix.none),
          child: Text(label == null ? 'OK' : 'Not now'),
        ),
        if (label != null)
          TextButton(
            key: const Key('go-online-blocked-fix'),
            onPressed: () => Navigator.pop(ctx, refusal.fix),
            child: Text(label),
          ),
      ],
    ),
  );
  return chosen ?? GoOnlineFix.none;
}

/// LOCATION_REQUIRED's fix: the phone's location settings (on iOS, the
/// app's own settings page). A seam for tests.
Future<bool> Function() openLocationSettings = _openLocationSettings;

Future<bool> _openLocationSettings() async {
  try {
    return await Geolocator.openLocationSettings();
  } catch (_) {
    return false;
  }
}
