/// What the "Trip complete" screen shows: the driver's own money only (net
/// earning, tip, the day's total). Never the passenger's fare or a commission.
class TripSummary {
  const TripSummary({
    required this.net,
    required this.symbol,
    required this.todayBefore,
    required this.todayAfter,
    this.tip,
    this.tolls,
    this.passengerName = '',
  });

  final double net;
  final double? tip;

  /// The tolls already inside [net] (a 100% driver reimbursement); shown as
  /// "Includes C$X tolls" when above zero.
  final double? tolls;
  final String symbol;
  final String passengerName;

  /// Today's total before this trip, and after it. Until the server's figure
  /// lands, [todayAfter] is before + net + tip.
  final double todayBefore;
  final double todayAfter;

  TripSummary withTodayAfter(double v) => TripSummary(
    net: net,
    tip: tip,
    tolls: tolls,
    symbol: symbol,
    passengerName: passengerName,
    todayBefore: todayBefore,
    todayAfter: v,
  );

  /// The estimate shown before the server's total arrives.
  static double estimateAfter(double before, double net, double? tip) =>
      before + net + ((tip ?? 0) > 0 ? tip! : 0);
}
