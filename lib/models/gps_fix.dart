/// One raw GPS reading, as the Phase 1 trip gates (auto-arrive, "At
/// destination?") consume it.
class GpsFix {
  const GpsFix({
    required this.lat,
    required this.lng,
    required this.accuracyM,
    required this.speedMps,
    required this.at,
  });

  final double lat;
  final double lng;

  /// Horizontal accuracy radius in metres; 0 or negative means unknown.
  final double accuracyM;

  /// Ground speed in metres per second; negative means unknown.
  final double speedMps;
  final DateTime at;

  double get speedKmh => speedMps * 3.6;
}
