import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/controllers/earning_controller.dart';
import 'package:riden_driver_app/utils/market_currency.dart';

void main() {
  tearDown(() => MarketCurrency.setForTest(null));

  test('M1 home earnings before/without a currency in the response use the market symbol', () {
    MarketCurrency.setForTest('CAD');
    final ec = EarningController(); // onInit not run: currency is ''
    ec.todayEarning.value = 12.5;
    expect(ec.formattedTodayEarning, r'C$12.50');
  });
}
