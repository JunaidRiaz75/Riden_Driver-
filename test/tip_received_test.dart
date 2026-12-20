import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/tip_received.dart';
import 'package:riden_driver_app/screens/earnings/tip_received_screen.dart';
import 'package:riden_driver_app/services/notification_router.dart';

Map<String, dynamic> payload({Object? amount = '5.00', Object? currency = 'CAD', Object? rideId = 'r-1'}) => {
      'type': 'tip_received',
      'amount': ?amount,
      'currency': ?currency,
      'ride_id': ?rideId,
    };

void main() {
  group('TipReceived.fromData', () {
    test('parses the push payload', () {
      final t = TipReceived.fromData(payload(amount: '5.00', currency: 'CAD', rideId: 'ride-42'));
      expect(t.amount, 5.0);
      expect(t.currency, 'CAD');
      expect(t.rideId, 'ride-42');
      expect(t.hasAmount, isTrue);
    });

    test('FCM sends everything as strings; numbers work too', () {
      expect(TipReceived.fromData(payload(amount: '3')).amount, 3);
      expect(TipReceived.fromData(payload(amount: 3)).amount, 3);
      expect(TipReceived.fromData(payload(amount: 12.5)).amount, 12.5);
      expect(TipReceived.fromData(payload(amount: '12.50')).amount, 12.5);
      expect(TipReceived.fromData(payload(amount: ' 7.25 ')).amount, 7.25);
    });

    test('currency symbols and codes around the number are tolerated', () {
      expect(TipReceived.fromData(payload(amount: '\$5.00')).amount, 5);
      expect(TipReceived.fromData(payload(amount: 'CAD 5')).amount, 5);
      expect(TipReceived.fromData(payload(amount: '5,50')).amount, 5.5);
      expect(TipReceived.fromData(payload(amount: '1,000.50')).amount, 1000.5);
    });

    test('a missing, zero, negative or junk amount is "no amount", not a crash', () {
      for (final bad in [null, '', '  ', 'abc', '0', '0.00', 0, -3, '-3', '-3.00', '5.00.00', double.nan, double.infinity]) {
        final t = TipReceived.fromData(payload(amount: bad));
        expect(t.amount, isNull, reason: 'amount=$bad');
        expect(t.hasAmount, isFalse);
        expect(t.amountLabel, isNull);
      }
    });

    test('currency is upper-cased; none means the driver market currency', () {
      expect(TipReceived.fromData(payload(currency: 'cad')).currency, 'CAD');
      expect(TipReceived.fromData(payload(currency: ' usd ')).currency, 'USD');
      expect(TipReceived.fromData(payload(currency: null)).currency, '');
      expect(TipReceived.fromData(payload(currency: '')).currency, '');
    });

    test('ride_id is trimmed and may be missing', () {
      expect(TipReceived.fromData(payload(rideId: '  r9 ')).rideId, 'r9');
      expect(TipReceived.fromData(payload(rideId: null)).rideId, isEmpty);
    });

    test('an empty payload does not throw', () {
      final t = TipReceived.fromData({});
      expect(t.amount, isNull);
      expect(t.currency, '');
      expect(t.rideId, isEmpty);
    });
  });

  group('amount label', () {
    test('two decimals with C\$ for CAD', () {
      expect(TipReceived.fromData(payload(amount: '5')).amountLabel, 'C\$5.00');
      expect(TipReceived.fromData(payload(amount: '12.5')).amountLabel, 'C\$12.50');
      expect(TipReceived.fromData(payload(amount: '20')).amountLabel, 'C\$20.00');
      expect(TipReceived.fromData(payload(amount: '0.999')).amountLabel, 'C\$1.00');
    });

    test('other currencies use their own symbol', () {
      expect(tipCurrencySymbol('CAD'), 'C\$');
      expect(tipCurrencySymbol('cad'), 'C\$');
      expect(tipCurrencySymbol('USD'), '\$');
      expect(tipCurrencySymbol('PKR'), 'Rs ');
      expect(tipCurrencySymbol('GBP'), '£');
      expect(tipCurrencySymbol('XYZ'), 'XYZ ');
      expect(TipReceived.fromData(payload(amount: '5', currency: 'PKR')).amountLabel, 'Rs 5.00');
    });
  });

  group('de-duplication key', () {
    test('the same tip delivered twice has the same key', () {
      final a = TipReceived.fromData(payload(amount: '5.00', rideId: 'r1'));
      final b = TipReceived.fromData(payload(amount: '5', rideId: 'r1'));
      expect(a.key, b.key);
    });

    test('a different ride or amount is a different tip', () {
      final base = TipReceived.fromData(payload(amount: '5', rideId: 'r1'));
      expect(TipReceived.fromData(payload(amount: '5', rideId: 'r2')).key, isNot(base.key));
      expect(TipReceived.fromData(payload(amount: '6', rideId: 'r1')).key, isNot(base.key));
    });
  });

  group('routing', () {
    test('tip_received is recognised under either key', () {
      expect(NotificationRouter.isTip({'type': 'tip_received'}), isTrue);
      expect(NotificationRouter.isTip({'event': 'tip_received'}), isTrue);
      expect(NotificationRouter.isTip({'type': 'ride'}), isFalse);
      expect(NotificationRouter.isTip({}), isFalse);
    });

    test('a non-tip is not handled', () {
      expect(NotificationRouter.handleTip({'type': 'ride'}), isFalse);
    });

    test('a tip is handled even with the screen switched off', () {
      expect(NotificationRouter.handleTip(payload(), showOverlay: false), isTrue);
    });

    test('with no navigator the celebration reports it could not open', () {
      // A unit test has no app navigator. show() must say so (so the caller
      // falls back to a snackbar) and must not leave the tip marked as open.
      final tip = TipReceived.fromData(payload(amount: '5', rideId: 'no-nav'));
      expect(TipReceivedScreen.show(tip), isFalse);
      expect(TipReceivedScreen.show(tip), isFalse, reason: 'not stuck as "already open"');
    });
  });
}
