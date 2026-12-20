import 'package:riden_driver_app/models/gps_fix.dart';
import 'package:riden_driver_app/utils/geo_distance.dart';

/// `near_destination` from a `GET /driver-rides/{id}/live` body (API #269):
/// a bool at the top level or inside the nested live block, or a small map
/// holding one. Null when the server does not send it (an older API), which
/// tells the app to fall back to its own check.
bool? parseNearDestination(Map root, [Map? body]) {
  Object? v = root['near_destination'] ?? body?['near_destination'];
  if (v is Map) v = v['near'] ?? v['is_near'] ?? v['value'];
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    final s = v.trim().toLowerCase();
    if (s == 'true') return true;
    if (s == 'false') return false;
  }
  return null;
}

/// The app's own "near the drop-off" check, used only when the server does not
/// say: within [enterM] of the destination on a good GPS fix. Once near, it
/// stays near until the driver is farther than [leaveM], so a wobbling fix does
/// not flicker the prompt.
class LocalNearDestination {
  LocalNearDestination({
    this.enterM = 60,
    this.leaveM = 120,
    this.goodAccuracyM = 12,
  });

  final double enterM;
  final double leaveM;
  final double goodAccuracyM;

  bool _near = false;

  bool get near => _near;

  /// Feeds one fix; returns whether the driver is near the drop-off.
  bool update(GpsFix fix, double destLat, double destLng) {
    final d = geoDistanceMeters(fix.lat, fix.lng, destLat, destLng);
    final goodFix = fix.accuracyM > 0 && fix.accuracyM <= goodAccuracyM;
    if (d > leaveM) {
      _near = false;
    } else if (d <= enterM && goodFix) {
      _near = true;
    }
    return _near;
  }

  void reset() => _near = false;
}

/// Decides when the "At destination?" card is up. It shows once the driver is
/// near the drop-off; "Not yet" hides it and it stays hidden until the driver
/// has left the area and come back (the next stop).
class AtDestinationGate {
  bool _dismissed = false;
  bool _visible = false;

  bool get visible => _visible;

  /// Feeds the latest "near" reading; returns whether the card should be up.
  bool update(bool near) {
    if (!near) {
      _dismissed = false;
      _visible = false;
    } else {
      _visible = !_dismissed;
    }
    return _visible;
  }

  /// "Not yet · keep driving".
  void dismiss() {
    _dismissed = true;
    _visible = false;
  }

  void reset() {
    _dismissed = false;
    _visible = false;
  }
}
