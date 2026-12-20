// Money follows the driver's market: the record's own currency first, else
// the market's currency from GET /markets, else (market unknown) a location
// guess. CAD ("C$") only for a Canadian market — nothing defaults to it.
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/tip_received.dart';
import 'package:riden_driver_app/services/waybill_repository.dart';
import 'package:riden_driver_app/utils/app_currency.dart';
import 'package:riden_driver_app/utils/market_currency.dart';
import 'package:riden_driver_app/utils/money_format.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() => MarketCurrency.setForTest(null));

  test('a record with its own currency keeps it, whatever the market', () {
    MarketCurrency.setForTest('PKR');
    expect(formatMoney(12.5, 'CAD'), r'C$12.50');
    MarketCurrency.setForTest('CAD');
    expect(formatMoney(12.5, 'PKR'), 'Rs 12.50');
  });

  test('no currency on the record: the driver market currency', () {
    MarketCurrency.setForTest('CAD');
    expect(formatMoney(12.5, null), r'C$12.50');
    expect(const WaybillEarnings(currency: '').money(12.5), r'C$12.50');
    expect(TipReceived.fromData({'amount': '5', 'ride_id': 'r'}).amountLabel,
        r'C$5.00');
    MarketCurrency.setForTest('PKR');
    expect(formatMoney(12.5, null), 'Rs 12.50');
    expect(const WaybillEarnings(currency: '').money(12.5), 'Rs 12.50');
  });

  test('ride amounts with no currency follow the market', () {
    MarketCurrency.setForTest('PKR');
    final ride = BookingModel.fromJson({
      'id': 'r1', 'status': 'completed', 'driver_earning': 8,
    });
    expect(ride.currencySymbol, 'Rs ');
  });

  test('market unknown: never assumes CAD outside Canada', () {
    MarketCurrency.setForTest(null);
    expect(AppCurrency.symbolForCoords(0, 0), isNot(r'C$'));
    expect(AppCurrency.symbolForCoords(31.5, 74.3), 'Rs '); // Lahore
    expect(AppCurrency.symbolForCoords(49.9, -97.1), r'C$'); // Winnipeg
  });

  test('the market currency is remembered across launches', () async {
    SharedPreferences.setMockInitialValues({});
    await MarketCurrency.remember(' cad ');
    expect(MarketCurrency.code, 'CAD');
    MarketCurrency.setForTest(null);
    await MarketCurrency.load();
    expect(MarketCurrency.code, 'CAD');
    expect(symbolForCurrencyCode('cad'), r'C$');
  });
}
