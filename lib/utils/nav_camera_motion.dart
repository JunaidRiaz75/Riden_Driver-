import 'dart:math' as math;

/// The driving-view camera's motion rules, kept apart from the map so they
/// can be tested: pitch by speed, how far ahead to aim at a given pitch, and
/// a bearing turn that eases but never whips round.
///
/// Like the built-in follow modes of Google Maps and Mapbox, the camera is
/// moved on every frame toward these targets (eased, never jumped), so speed
/// changes and turns show as one continuous motion.
class NavCameraMotion {
  NavCameraMotion._();

  /// Pitch (degrees from straight down) when crawling or stopped.
  static const double slowPitch = 40;

  /// Pitch at [fastMps] and up: the camera leans toward the horizon so more
  /// of the road ahead is on screen.
  static const double fastPitch = 62;

  /// Below this the pitch stays at [slowPitch] (about 15 km/h).
  static const double slowMps = 4;

  /// From this on the pitch is [fastPitch] (90 km/h).
  static const double fastMps = 25;

  /// The pitch the look-ahead distance was tuned at.
  static const double basePitch = 48;

  /// Fastest the map turns, degrees per second: a sharp corner swings the
  /// map round steadily instead of whipping it.
  static const double maxTurnDegPerSec = 45;

  /// Target pitch for [mps] (smoothed speed): flat-ish in town, leaning
  /// further toward the horizon as speed rises, with no kinks (smoothstep).
  static double pitchForSpeed(double mps) {
    final t = ((mps.abs() - slowMps) / (fastMps - slowMps)).clamp(0.0, 1.0);
    final s = t * t * (3 - 2 * t);
    return slowPitch + (fastPitch - slowPitch) * s;
  }

  /// How much further ahead to aim at [pitch] than at [basePitch] so the car
  /// stays at the same height on screen: a steeper view foreshortens the
  /// ground near the centre by cos(pitch).
  static double lookAheadScale(double pitch) =>
      math.cos(basePitch * math.pi / 180) /
      math.cos(pitch.clamp(0.0, 75.0) * math.pi / 180);

  /// One frame of turning the map from [from] toward [to] (degrees): eased by
  /// [share] of the gap, along the shorter way round, and no faster than
  /// [maxTurnDegPerSec] over [secs].
  static double turnToward(
    double from,
    double to,
    double share,
    double secs,
  ) {
    final diff = ((to - from + 540) % 360) - 180;
    final cap = maxTurnDegPerSec * secs.clamp(0.0, 0.1);
    final step = (diff * share).clamp(-cap, cap);
    return (from + step + 360) % 360;
  }
}
