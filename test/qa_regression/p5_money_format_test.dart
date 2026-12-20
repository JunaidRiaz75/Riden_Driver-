// P5-06 negative amounts rendered as "C$-3.20" / "$-3.20"; P5-07 CAD shown
// as "C$", "$" and "CAD 12.50" across the earnings / payout / waybill sheets.
import 'package:riden_driver_app/utils/market_currency.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/controllers/earning_controller.dart';
import 'package:riden_driver_app/models/earnings_record.dart';
import 'package:riden_driver_app/models/payout.dart';
import 'package:riden_driver_app/screens/earnings/earnings_records_screen.dart';
import 'package:riden_driver_app/services/waybill_repository.dart';
import 'package:riden_driver_app/utils/money_format.dart';

void main() {
  test('P5-06 a negative total reads -C\$3.20, sign before the symbol', () {
    final r = EarningsRecord.fromJson({
      'ride_id': 'r1', 'kind': 'cancellation_compensation', 'currency': 'CAD',
      'driver_earning': 5.0, 'tip': 0, 'adjustments_total': -8.2, 'total_earned': -3.2,
    })!;
    expect(r.money(r.totalEarned), r'-C$3.20'); // list row trailing amount
    expect(payoutMoney(-3.2, 'CAD'), r'-C$3.20'); // payout cards
    final ec = EarningController()..currency.value = EarningController.currencySymbol('CAD');
    expect(ec.formatAmount(-3.2), r'-C$3.20'); // earnings stat cards
  });

  test('P5-06 sign handling of the shared formatter', () {
    expect(formatMoney(-3.2, 'CAD'), r'-C$3.20');
    expect(formatMoney(-3.2, 'USD'), r'-$3.20');
    expect(formatMoney(-0.001, 'CAD'), r'C$0.00'); // rounds to zero: no sign
    expect(formatMoney(-12, 'PKR'), '-Rs 12.00');
    expect(formatSignedMoney(4, 'CAD'), r'+C$4.00');
    expect(formatSignedMoney(-3.2, 'CAD'), r'-C$3.20');
    expect(signedMoney(-3.2, 'CAD'), r'-C$3.20');
  });

  test('P5-07 one CAD symbol (C\$) across the earnings, payout and waybill sheets', () {
    final stat = '${EarningController.currencySymbol('CAD')}12.50'; // stat cards
    final payout = payoutMoney(12.5, 'CAD'); // payout list in the same sheet
    final waybill = const WaybillEarnings(currency: 'CAD').money(12.5); // waybill rows
    final shared = formatMoney(12.5, 'CAD'); // payout drill-down / records rows
    expect({stat, payout, waybill, shared}, {r'C$12.50'});
    // No code = the driver's market currency (CAD market here).
    MarketCurrency.setForTest('CAD');
    addTearDown(() => MarketCurrency.setForTest(null));
    expect(payoutMoney(12.5, null), r'C$12.50');
  });
}
