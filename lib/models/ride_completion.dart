/// What the driver made on the ride that just finished, from the complete /
/// end-early response: the driver's net earning and the tip, nothing else.
/// Never the passenger's fare, a commission or a percentage (Amendment 3).
///
/// The CarPlay / Android Auto "Trip complete" screen shows it in large text.
class RideCompletion {
  const RideCompletion({
    required this.rideId,
    required this.net,
    this.tip,
    this.tolls,
    this.currency,
  });

  final String rideId;

  /// `driver_earning`.
  final double net;

  /// `tip`, else the legacy `tip_amount`; null or 0 when the rider hasn't
  /// tipped (yet).
  final double? tip;

  /// `tolls`: the toll reimbursement already inside [net] (shown as "Includes
  /// C$X tolls", never added on top); null on an older server.
  final double? tolls;

  /// ISO code from the response (`CAD`, `USD`, ...), if any.
  final String? currency;

  /// Null when [body] carries no `driver_earning` (an older server): the car
  /// then skips the money screen rather than guess.
  static RideCompletion? fromBody(String rideId, Map<String, dynamic>? body) {
    final net = _num(body?['driver_earning']);
    if (net == null) return null;
    return RideCompletion(
      rideId: rideId,
      net: net,
      tip: _num(body?['tip']) ?? _num(body?['tip_amount']),
      tolls: _num(body?['tolls']),
      currency: body?['currency']?.toString(),
    );
  }

  static double? _num(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v.trim());
    return null;
  }
}
