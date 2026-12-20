import 'package:riden_driver_app/utils/market_currency.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/payout.dart';

void main() {
  group('payoutGstNote', () {
    test('GST/HST paid to a driver with a GST/HST number is named under the amount', () {
      expect(payoutGstNote({'gst_amount': 5, 'currency': 'CAD'}),
          r'Includes C$5.00 GST/HST · you remit it');
      expect(payoutGstNote({'gst_amount': -0.2, 'currency': 'CAD'}),
          r'Includes -C$0.20 GST/HST · you remit it');
    });
    test('none, zero, or an older server: no note', () {
      expect(payoutGstNote({'gst_amount': 0, 'currency': 'CAD'}), isNull);
      expect(payoutGstNote({'currency': 'CAD'}), isNull);
      expect(payoutGstNote(null), isNull);
    });
  });

  group('payoutMoney', () {
    test('uses the payout currency', () {
      expect(payoutMoney(450, 'CAD'), r'C$450.00');
      expect(payoutMoney(12.5, 'usd'), '\$12.50');
      expect(payoutMoney(1000, 'PKR'), 'Rs 1000.00');
      expect(payoutMoney(3, 'EUR'), '€3.00');
      expect(payoutMoney(3, 'CHF'), 'CHF 3.00');
    });

    test('missing currency falls back to the driver market currency; a missing amount is a dash', () {
      MarketCurrency.setForTest('CAD');
      addTearDown(() => MarketCurrency.setForTest(null));
      expect(payoutMoney('7.1', null), r'C$7.10');
      expect(payoutMoney(null, 'CAD'), '—');
      expect(payoutMoney('abc', 'CAD'), '—');
    });
  });

  group('PayoutChartData', () {
    Map<String, dynamic> chart(List<double> amounts, {double? max}) => {
          'bars': [
            for (var i = 0; i < amounts.length; i++)
              {
                'day': '2026-09-${22 + i}',
                'label': '${22 + i}',
                'amount': amounts[i],
                'ride_count': i,
              }
          ],
          'max_amount': max ?? amounts.fold<double>(0, (a, b) => b > a ? b : a),
          'currency': 'CAD',
        };

    test('no chart, or no bars, means no chart (hidden, never mocked)', () {
      expect(PayoutChartData.fromJson(null), isNull);
      expect(PayoutChartData.fromJson('x'), isNull);
      expect(PayoutChartData.fromJson(chart([])), isNull);
    });

    test('bars come from the response in order', () {
      final c = PayoutChartData.fromJson(chart([40, 120, 0]))!;
      expect(c.bars.map((b) => b.label), ['22', '23', '24']);
      expect(c.bars[1].amount, 120);
      expect(c.bars[2].rideCount, 2);
      expect(c.currency, 'CAD');
    });

    test('axis rounds max_amount up to whole steps; bars scale against it', () {
      final c = PayoutChartData.fromJson(chart([231, 100]))!;
      expect(c.axisMax, 250);
      expect(c.axisTicks, [250, 200, 150, 100, 50, 0]);
      expect(c.heightFactor(c.bars[0]), closeTo(231 / 250, 1e-9));
      expect(c.heightFactor(c.bars[1]), closeTo(0.4, 1e-9));
    });

    test('a stale max_amount below a bar never lets the bar overflow', () {
      final c = PayoutChartData.fromJson(chart([300], max: 100))!;
      expect(c.heightFactor(c.bars.single), lessThanOrEqualTo(1));
    });

    test('an all-zero week draws flat bars', () {
      final c = PayoutChartData.fromJson(chart([0, 0]))!;
      expect(c.axisMax, 0);
      expect(c.heightFactor(c.bars.first), 0);
    });
  });

  group('PayoutAction', () {
    test('parses action{label,type} and maps the type to a screen', () {
      final a = PayoutAction.fromJson(
          {'label': 'Add Bank', 'type': 'open_bank_details', 'target': 'driver/payout-method'})!;
      expect(a.label, 'Add Bank');
      expect(a.kind, PayoutActionKind.bankDetails);
      expect(payoutActionKind('open_verification'), PayoutActionKind.verification);
      expect(payoutActionKind('open_support'), PayoutActionKind.support);
      expect(payoutActionKind('something_new'), PayoutActionKind.support);
    });

    test('no action → null', () {
      expect(PayoutAction.fromJson(null), isNull);
      expect(PayoutAction.fromJson(const {}), isNull);
    });
  });

  group('payoutHistoryUri', () {
    const base = 'https://api.example/driver-payouts';

    test('defaults: newest first, page 1', () {
      final u = payoutHistoryUri(base);
      expect(u.path, '/driver-payouts');
      expect(u.queryParameters, {'sort': 'latest_to_old', 'page': '1', 'limit': '20'});
    });

    test('every filter goes out as the endpoint\'s own param', () {
      final u = payoutHistoryUri(
        base,
        sort: 'highest_amount',
        startDate: DateTime(2026, 9, 1),
        endDate: DateTime(2026, 9, 30, 23, 59),
        status: 'on_hold',
        page: 3,
      );
      expect(u.queryParameters, {
        'sort': 'highest_amount',
        'start_date': '2026-09-01',
        'end_date': '2026-09-30',
        'status': 'on_hold',
        'page': '3',
        'limit': '20',
      });
    });

    test('sort and status labels cover the API enums', () {
      expect(payoutSortLabels.keys,
          ['latest_to_old', 'old_to_latest', 'highest_amount', 'lowest_amount']);
      expect(payoutStatusLabels.keys,
          [null, 'scheduled', 'processing', 'paid', 'on_hold', 'failed']);
    });
  });
}
