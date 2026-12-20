/// Zoom for the driving view.
///
/// Zoom follows speed — close in when crawling, pulled back on fast roads — but
/// the speed it follows is smoothed and the target has a dead band, so zoom
/// doesn't pulse with GPS jitter; and when the driver zooms themselves that
/// choice is kept as an offset on top of the speed zoom (instead of being
/// pulled back within a second) until they recenter.
class NavZoom {
  NavZoom({
    this.slowZoom = 18.0,
    this.fastZoom = 16.6,
    this.fastSpeedMps = 25.0,
    this.minZoom = 12.0,
    this.maxZoom = 20.0,
    this.speedEase = 0.03,
    this.deadBand = 0.12,
  });

  final double slowZoom; // stopped / city crawl
  final double fastZoom; // at [fastSpeedMps] and up (~90 km/h)
  final double fastSpeedMps;
  final double minZoom;
  final double maxZoom;

  /// Share of the gap to the raw speed applied per call (the car ticks 20×/s,
  /// so this is a ~1.6 s time constant).
  final double speedEase;

  /// A new speed target within this many zoom levels of the last one is
  /// ignored.
  final double deadBand;

  double _speed = 0;
  double? _target;

  /// The driver's own zoom, relative to the speed zoom (+ = closer).
  double userOffset = 0;

  double get smoothedSpeed => _speed;

  /// Speed → zoom, linear between [slowZoom] and [fastZoom].
  double targetForSpeed(double mps) {
    final t = (mps.abs() / fastSpeedMps).clamp(0.0, 1.0);
    return slowZoom + (fastZoom - slowZoom) * t;
  }

  /// Feeds the raw speed (m/s) and returns the zoom the camera should head
  /// for: speed zoom plus the driver's offset, clamped.
  double update(double rawMps) {
    _speed += (rawMps.abs() - _speed) * speedEase;
    final next = targetForSpeed(_speed);
    if (_target == null || (next - _target!).abs() > deadBand) _target = next;
    return (_target! + userOffset).clamp(minZoom, maxZoom);
  }

  /// The driver zoomed the map to [zoom]: remember the difference from the
  /// speed zoom so it sticks as the car speeds up or slows down.
  void adoptUserZoom(double zoom) {
    final base = _target ?? targetForSpeed(_speed);
    userOffset = (zoom - base).clamp(-5.0, 3.0);
  }

  /// Recenter / a new leg: back to the speed zoom.
  void reset({double? speedMps}) {
    userOffset = 0;
    if (speedMps != null) _speed = speedMps.abs();
    _target = null;
  }
}
