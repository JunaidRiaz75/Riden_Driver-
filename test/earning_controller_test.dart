import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/controllers/earning_controller.dart';
import 'package:riden_driver_app/utils/market_currency.dart';

/// Earnings figures: "Total Earning" / "Completed Rides" are lifetime
/// (GET /driver-rides/earnings → lifetime), "Today's Earning" is today
/// (GET /driver-rides/earnings/overview → today), lifetime tips come from
/// lifetime.tip_total, and the currency symbol comes from the response.
void main() {
  // GET /driver-rides/earnings/overview
  const overview = {
    'currency': 'CAD',
    'today': {'earning': 42.5, 'rides': 3, 'tip_total': 4.0},
    'weekly': {'earning': 210.0, 'rides': 15, 'tip_total': 9.0},
    'monthly': {'earning': 820.0, 'rides': 60, 'tip_total': 30.0},
    'yearly': {'earning': 9100.0, 'rides': 700, 'tip_total': 300.0},
  };

  // GET /driver-rides/earnings (DriverEarningsResponse)
  const earnings = {
    'period': 'daily',
    'currency': 'CAD',
    'lifetime': {
      'total_earning': 12345.67,
      'total_rides': 1012,
      'complete_rides': 1000,
      'canceled_rides': 12,
      'tip_total': 456.78,
    },
    'period_totals': {'earning': 42.5, 'rides': 3, 'tip_total': 4.0},
    'series': [],
    'last_ride_earning': 18.25,
    'last_ride_at': '2026-10-08T15:00:00',
    'last_ride_distance_km': 12.4,
  };

  test('today and lifetime land in separate figures', () {
    final ec = EarningController()
      ..applyOverview(Map<String, dynamic>.from(overview))
      ..applyEarnings(Map<String, dynamic>.from(earnings));

    expect(ec.todayEarning.value, 42.5);
    expect(ec.todayRides.value, 3);
    expect(ec.todayTips.value, 4.0);
    expect(ec.weeklyRides.value, 15);
    expect(ec.weeklyTips.value, 9.0);

    expect(ec.lifetimeEarning.value, 12345.67);
    expect(ec.lifetimeCompleteRides.value, 1000);
    expect(ec.lifetimeCanceledRides.value, 12);
    // Lifetime tips come from lifetime.tip_total, not today's.
    expect(ec.lifetimeTips.value, 456.78);

    expect(ec.formattedTodayEarning, r'C$42.50');
    expect(ec.formattedLifetimeEarning, r'C$12345.67');
    expect(ec.formattedLifetimeTips, r'C$456.78');
    expect(ec.formattedLastRideEarning, r'C$18.25');
    expect(ec.formattedLastRideDistance, '12.4 km');
    expect(ec.lastRideAt.value, isNotNull);
  });

  test('a response without lifetime leaves the lifetime figures alone', () {
    final ec = EarningController()
      ..applyEarnings(Map<String, dynamic>.from(earnings));
    ec.applyEarnings({'currency': 'CAD', 'last_ride_earning': 0});
    expect(ec.lifetimeEarning.value, 12345.67);
  });

  test('takeCurrency: false keeps the overview currency', () {
    final ec = EarningController()
      ..applyOverview(Map<String, dynamic>.from(overview))
      ..applyEarnings({...earnings, 'currency': 'PKR'}, takeCurrency: false);
    expect(ec.currency.value, r'C$');
  });

  test('weekly period totals update the this-week card figures', () {
    final ec = EarningController()
      ..applyOverview({'currency': 'CAD'})
      ..applyWeeklyPeriodTotals({
        'earning': 210.5,
        'rides': 15,
        'tip_total': 9.0,
      });

    expect(ec.weeklyEarning.value, 210.5);
    expect(ec.weeklyRides.value, 15);
    expect(ec.weeklyTips.value, 9.0);
    expect(ec.formattedWeeklyEarning, r'C$210.50');
  });

  test('currency symbol comes from the code, never a guessed dollar', () {
    expect(EarningController.currencySymbol('CAD'), r'C$');
    expect(EarningController.currencySymbol('usd'), r'$');
    expect(EarningController.currencySymbol('PKR'), 'Rs ');
    expect(EarningController.currencySymbol('EUR'), '€');
    expect(EarningController.currencySymbol('JPY'), 'JPY ');
    // No code: the driver's market currency.
    MarketCurrency.setForTest('CAD');
    addTearDown(() => MarketCurrency.setForTest(null));
    expect(EarningController.currencySymbol(null), r'C$');
    MarketCurrency.setForTest('PKR');
    expect(EarningController.currencySymbol(''), 'Rs ');
  });

  test('wrapped overview parses today totals and nested currency', () {
    final ec = EarningController()
      ..applyOverview({
        'data': {
          'currency': 'CAD',
          'today': {'total_earning': 57.25, 'complete_rides': 4},
          'weekly': {'net_earning': 300.0, 'completed_rides': 21},
        },
      });

    expect(ec.todayEarning.value, 57.25);
    expect(ec.todayRides.value, 4);
    expect(ec.weeklyEarning.value, 300.0);
    expect(ec.weeklyRides.value, 21);
    expect(ec.currency.value, r'C$');
  });

  test('daily period totals provide today earning and trip count', () {
    final ec = EarningController()
      ..applyEarnings({
        'period': 'daily',
        'currency': 'CAD',
        'period_totals': {'earning': 64.75, 'rides': 5, 'tip_total': 6.25},
      });

    expect(ec.todayEarning.value, 64.75);
    expect(ec.todayRides.value, 5);
    expect(ec.todayTips.value, 6.25);
    expect(ec.currency.value, r'C$');
  });

  test('reset clears today, lifetime and the currency', () {
    final ec = EarningController()
      ..applyOverview(Map<String, dynamic>.from(overview))
      ..applyEarnings(Map<String, dynamic>.from(earnings))
      ..reset();
    expect(ec.todayEarning.value, 0);
    expect(ec.weeklyRides.value, 0);
    expect(ec.weeklyTips.value, 0);
    expect(ec.lifetimeEarning.value, 0);
    expect(ec.lifetimeTips.value, 0);
    expect(ec.lastRideDistanceKm.value, isNull);
    expect(ec.currency.value, '');
  });
}
