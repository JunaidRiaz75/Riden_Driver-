import 'package:riden_driver_app/map/live_car_smoother.dart';
import 'package:riden_driver_app/map/map_types.dart';

/// Keeps the live car ON the route line, the way turn-by-turn apps draw it.
///
/// Each GPS fix is reduced to how far along the route it is (its projection
/// onto the line), and that one number is smoothed by [LiveCarSmoother] as a
/// straight 1-D track. GPS noise across the road never shows; the car only
/// moves along the line, turning with the road.
///
/// The along-route distance is carried as a point on the equator,
/// [_metresPerDegree] metres per degree of longitude, heading east: the
/// smoother's local frame is then exactly metres along the route.
class RouteCarLock {
  final LiveCarSmoother _s = LiveCarSmoother();

  static const double _metresPerDegree = 111320.0;
  static const double _forward = 90; // east = along the route

  static LatLng _at(double along) => LatLng(0, along / _metresPerDegree);

  bool get hasFix => _s.hasFix;

  /// Starts the car [along] metres into the route, moving forward at
  /// [speedMps].
  void place(double along, double atSecs, {double speedMps = 0}) =>
      _s.place(_at(along), atSecs, heading: _forward, speedMps: speedMps);

  /// A fix projected [along] metres into the route. [forward] says the GPS
  /// course runs with the route (false when it is unknown or the phone is
  /// barely moving). Returns false when the fix was a relocation (over
  /// [LiveCarSmoother.jumpMetres] along the route) and the car was placed.
  bool addFix(
    double along,
    double atSecs, {
    double accuracyM = 10,
    double speedMps = -1,
    bool forward = false,
  }) => _s.addFix(
    _at(along),
    atSecs,
    accuracyM: accuracyM,
    speedMps: speedMps,
    course: forward ? _forward : -1,
  );

  /// Metres along the route to draw the car at [atSecs], and its speed.
  ({double along, double speed}) sample(double atSecs) {
    final s = _s.sample(atSecs);
    return (along: s.position.longitude * _metresPerDegree, speed: s.speed);
  }

  /// True once the car has come to rest.
  bool settledAt(double atSecs) => _s.settledAt(atSecs);
}
