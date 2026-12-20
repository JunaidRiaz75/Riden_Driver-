/// The `waiting_fee_started` socket frame (WaitingFeeService, sent once the
/// free wait at the pickup is over while the ride is still DRIVER_ARRIVED).
/// The driver copy is `{event, ride_id, paid_wait: true, currency}`.
///
/// Display only. The rider's per-minute rate (`waiting_per_minute`, sent by
/// older servers) is passenger money and is never shown to the driver
/// (Amendment 3): the notice just says paid waiting has started. The
/// driver's share lands in `driver_earning` at completion.
class WaitingFeeNotice {
  const WaitingFeeNotice({required this.rideId});

  final String rideId;

  /// Null for a frame without a ride id, or one that doesn't say paid
  /// waiting started (`paid_wait: true`, or an older server's positive
  /// `waiting_per_minute`; a 0 rate means no fee is accruing).
  static WaitingFeeNotice? tryParse(Map<dynamic, dynamic> frame) {
    final rideId = frame['ride_id']?.toString() ?? '';
    if (rideId.isEmpty) return null;
    final raw = frame['waiting_per_minute'];
    final rate = raw is num ? raw.toDouble() : double.tryParse('$raw');
    final paid = frame['paid_wait'] == true || (rate != null && rate > 0);
    return paid ? WaitingFeeNotice(rideId: rideId) : null;
  }

  /// "Paid waiting started".
  String get label => 'Paid waiting started';
}
