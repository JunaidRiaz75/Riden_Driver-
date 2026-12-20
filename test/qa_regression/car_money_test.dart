import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/car_bridge.dart';
import 'package:riden_driver_app/utils/app_currency.dart';
import 'package:riden_driver_app/utils/market_currency.dart';

void main() {
  tearDown(() => MarketCurrency.setForTest(null));

  test('car money without an API symbol follows the market, not GPS', () {
    MarketCurrency.setForTest('PKR');
    AppCurrency.symbol = r'$';
    expect(CarBridgeService.carMoney(12, symbol: ''), 'Rs 12.00');
  });

  test('car money puts the sign before the symbol', () {
    expect(CarBridgeService.carMoney(-3.2, symbol: r'C$'), r'-C$3.20');
  });
}
