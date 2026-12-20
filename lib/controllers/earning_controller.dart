import 'dart:convert';

import 'package:get/get.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/models/lost_item.dart' show parseLostItemTime;
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/utils/debug_log.dart';
import 'package:riden_driver_app/utils/money_format.dart';

class EarningController extends GetxController {
  // Today (GET /driver-rides/earnings/overview → today), on the driver's
  // local day.
  var todayEarning = 0.0.obs;
  var todayRides = 0.obs;
  var todayTips = 0.0.obs;
  var weeklyRides = 0.obs;
  var weeklyTips = 0.0.obs;
  // Lifetime (GET /driver-rides/earnings → lifetime): every completed ride
  // on the account. lifetimeEarning already includes tips; lifetimeTips is
  // the tip share of it, shown separately.
  var lifetimeEarning = 0.0.obs;
  var lifetimeCompleteRides = 0.obs;
  var lifetimeCanceledRides = 0.obs;
  var lifetimeTips = 0.0.obs;
  // Symbol for the API's `currency` code; empty until a response says.
  var currency = ''.obs;
  var isLoading = false.obs;
  // Earnings, completion time, and distance for the most recently completed
  // ride, carried by the /driver-rides/earnings response.
  var lastRideEarning = 0.0.obs;
  var lastRideAt = Rxn<DateTime>();
  var lastRideDistanceKm = Rxn<double>();
  // Same endpoint, same "current period" (offset:'0') convention, just a
  // different period param — for the two extra stat cards shown alongside
  // Today's/Last Ride Earning when the driver expands the earning card.
  var weeklyEarning = 0.0.obs;
  var monthlyEarning = 0.0.obs;
  var yearlyEarning = 0.0.obs;

  // Shared privacy toggle for every earning amount shown in the app (Home
  // header + Earnings Details) — one control, one state, so hiding it in
  // either place hides it everywhere. Hidden by default.
  var earningsHidden = true.obs;

  void toggleEarningsVisibility() =>
      earningsHidden.value = !earningsHidden.value;

  /// Masks a formatted amount when earningsHidden is on — the single place
  /// that decides what "hidden" looks like, so every screen matches.
  String maskIfHidden(String formatted) =>
      earningsHidden.value ? '••••' : formatted;

  @override
  void onInit() {
    super.onInit();
    final auth = Get.find<AuthController>();

    // Watch token changes so if the token is fetched asynchronously, we get the earnings
    ever(auth.token, (String token) {
      if (token.isNotEmpty && auth.isOnline.value) {
        fetchEarnings();
      }
    });

    // Also re-fetch whenever the driver goes online
    ever(auth.isOnline, (bool isOnline) {
      if (isOnline && auth.token.value.isNotEmpty) {
        fetchEarnings();
      }
    });

    // Fetch if already online and token exists
    if (auth.isOnline.value && auth.token.value.isNotEmpty) {
      fetchEarnings();
    }
  }

  /// Sign-out: zero every figure so the next driver on this phone never sees
  /// the previous one's earnings before their own fetch lands.
  void reset() {
    todayEarning.value = 0.0;
    todayRides.value = 0;
    todayTips.value = 0.0;
    weeklyRides.value = 0;
    weeklyTips.value = 0.0;
    lifetimeEarning.value = 0.0;
    lifetimeCompleteRides.value = 0;
    lifetimeCanceledRides.value = 0;
    lifetimeTips.value = 0.0;
    currency.value = '';
    lastRideEarning.value = 0.0;
    lastRideAt.value = null;
    lastRideDistanceKm.value = null;
    weeklyEarning.value = 0.0;
    monthlyEarning.value = 0.0;
    yearlyEarning.value = 0.0;
    earningsHidden.value = true;
    isLoading.value = false;
  }

  /// GET /driver-rides/earnings/overview?tz=`IANA zone` — today/weekly/
  /// monthly/yearly totals in a single response, instead of one request per
  /// period. Returns the decoded body, or null on any failure.
  Future<Map<String, dynamic>?> _fetchOverview(String token) async {
    try {
      final tz = await driverTimezone();
      final uri = Uri.parse(
        ApiConstants.driverEarningsOverviewEndpoint,
      ).replace(queryParameters: {'tz': ?tz});
      final res = await authedGet(uri, timeout: const Duration(seconds: 10));
      if (res.statusCode == 200) {
        return json.decode(res.body) as Map<String, dynamic>;
      }
    } catch (e) {
      debugLog('Earning overview fetch error: $e');
    }
    return null;
  }

  /// Fetches /driver-rides/earnings for one [period] (offset:'0', i.e. the
  /// current day/week/month), returning the decoded body or null on any
  /// failure. Used for what the /overview response above doesn't carry:
  /// the `lifetime` totals and last_ride_earning/last_ride_at.
  Future<Map<String, dynamic>?> _fetchPeriodData(
    String token,
    String period,
  ) async {
    try {
      // Cut days/weeks/months on the driver's local days, not UTC.
      final tz = await driverTimezone();
      final uri = Uri.parse(
        ApiConstants.driverEarningsEndpoint,
      ).replace(queryParameters: {'period': period, 'offset': '0', 'tz': ?tz});
      final res = await authedGet(uri, timeout: const Duration(seconds: 10));
      if (res.statusCode == 200) {
        return json.decode(res.body) as Map<String, dynamic>;
      }
    } catch (e) {
      debugLog('Earning fetch ($period) error: $e');
    }
    return null;
  }

  /// ISO currency code → the symbol shown before amounts, from the shared
  /// money formatter (CAD → "C$"). No code → the driver's market currency.
  static String currencySymbol(String? code) => moneySymbol(code);

  static double _num(dynamic v) =>
      (v is num) ? v.toDouble() : double.tryParse('$v') ?? 0.0;

  static int _int(dynamic v) =>
      (v is num) ? v.toInt() : int.tryParse('$v') ?? 0;

  double _periodEarning(Map<String, dynamic>? overview, String key) {
    final period = overview?[key] as Map<String, dynamic>?;
    if (period == null) return 0.0;
    return _num(
      period['earning'] ??
          period['total_earning'] ??
          period['net_earning'] ??
          period['driver_earning'] ??
          period['amount'],
    );
  }

  int _periodRides(Map<String, dynamic>? period) {
    if (period == null) return 0;
    return _int(
      period['rides'] ??
          period['complete_rides'] ??
          period['completed_rides'] ??
          period['trip_count'] ??
          period['rides_complete'] ??
          period['total_rides'] ??
          0,
    );
  }

  /// Today's figures from an /overview body.
  void applyOverview(Map<String, dynamic> overview) {
    final body = overview['data'] is Map
        ? Map<String, dynamic>.from(overview['data'] as Map)
        : overview;
    todayEarning.value = _periodEarning(body, 'today');
    weeklyEarning.value = _periodEarning(body, 'weekly');
    monthlyEarning.value = _periodEarning(body, 'monthly');
    yearlyEarning.value = _periodEarning(body, 'yearly');
    final today = body['today'];
    if (today is Map) {
      todayRides.value = _periodRides(Map<String, dynamic>.from(today));
      todayTips.value = _num(today['tip_total']);
    }
    final weekly = body['weekly'];
    if (weekly is Map) {
      weeklyRides.value = _periodRides(Map<String, dynamic>.from(weekly));
      weeklyTips.value = _num(weekly['tip_total']);
    }
    final currencyCode = body['currency'] ?? overview['currency'];
    if (currencyCode != null) {
      currency.value = currencySymbol(currencyCode.toString());
    }
  }

  /// Current weekly totals from /driver-rides/earnings period_totals.
  void applyWeeklyPeriodTotals(Map<String, dynamic> totals) {
    weeklyEarning.value = _num(totals['earning']);
    weeklyRides.value = _periodRides(totals);
    weeklyTips.value = _num(totals['tip_total']);
  }

  /// Lifetime totals + last ride from a /driver-rides/earnings body.
  void applyEarnings(Map<String, dynamic> data, {bool takeCurrency = true}) {
    final lifetime = data['lifetime'];
    if (lifetime is Map) {
      lifetimeEarning.value = _num(lifetime['total_earning']);
      lifetimeCompleteRides.value = _int(lifetime['complete_rides']);
      lifetimeCanceledRides.value = _int(lifetime['canceled_rides']);
      lifetimeTips.value = _num(lifetime['tip_total']);
    }
    final periodTotals = data['period_totals'];
    if (data['period'] == 'daily' && periodTotals is Map) {
      final totals = Map<String, dynamic>.from(periodTotals);
      todayEarning.value = _num(
        totals['earning'] ??
            totals['total_earning'] ??
            totals['net_earning'] ??
            totals['driver_earning'] ??
            totals['amount'],
      );
      todayRides.value = _periodRides(totals);
      todayTips.value = _num(totals['tip_total']);
    }
    if (takeCurrency && data['currency'] != null) {
      currency.value = currencySymbol(data['currency'].toString());
    }
    lastRideEarning.value = _num(data['last_ride_earning']);
    // Backend timestamps come without a zone designator but are UTC.
    lastRideAt.value = parseLostItemTime(data['last_ride_at'])?.toLocal();
    final lastRide = data['last_ride'];
    final distance =
        data['last_ride_distance_km'] ??
        data['last_ride_actual_distance_km'] ??
        (lastRide is Map ? lastRide['actual_distance_km'] : null);
    lastRideDistanceKm.value = distance == null ? null : _num(distance);
  }

  Future<void> fetchEarnings() async {
    isLoading.value = true;
    try {
      final token = Get.find<AuthController>().token.value;
      if (token.isEmpty) {
        isLoading.value = false;
        return;
      }

      // One /overview call covers today/weekly/monthly/yearly together;
      // the per-period call adds the lifetime totals and last-ride info.
      final results = await Future.wait([
        _fetchOverview(token),
        _fetchPeriodData(token, 'daily'),
      ]);

      final overview = results[0];
      final daily = results[1];

      // Each only on a successful fetch — a failed one used to write 0.00
      // over every figure the driver was looking at.
      if (overview != null) applyOverview(overview);
      // Currency from /overview when it answered; else from this one.
      if (daily != null) applyEarnings(daily, takeCurrency: overview == null);
    } catch (e) {
      debugLog('Earning fetch error: $e');
    } finally {
      isLoading.value = false;
    }
  }

  /// "-C$3.20", never "C$-3.20".
  String formatAmount(double amount) => formatMoneyWith(
    amount,
    currency.value.isEmpty ? moneySymbol(null) : currency.value,
  );

  String get formattedTodayEarning => formatAmount(todayEarning.value);

  String get formattedLifetimeEarning => formatAmount(lifetimeEarning.value);

  String get formattedLifetimeTips => formatAmount(lifetimeTips.value);

  String get formattedLastRideEarning => formatAmount(lastRideEarning.value);

  String get formattedLastRideDistance {
    final distance = lastRideDistanceKm.value;
    return distance == null
        ? 'Distance unavailable'
        : '${distance.toStringAsFixed(1)} km';
  }

  String get formattedWeeklyEarning => formatAmount(weeklyEarning.value);

  String get formattedMonthlyEarning => formatAmount(monthlyEarning.value);

  String get formattedYearlyEarning => formatAmount(yearlyEarning.value);

  static const _monthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// "24 Sep, 3:00 PM" — null when no ride has completed yet.
  String? get formattedLastRideAt {
    final at = lastRideAt.value;
    if (at == null) return null;
    final hour12 = at.hour % 12 == 0 ? 12 : at.hour % 12;
    final period = at.hour < 12 ? 'AM' : 'PM';
    final minute = at.minute.toString().padLeft(2, '0');
    return '${at.day} ${_monthNames[at.month - 1]}, $hour12:$minute $period';
  }
}
