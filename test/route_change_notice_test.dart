import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/route_change_notice.dart';

import 'support/fake_timers.dart';

Map<String, dynamic> routeUpdated({
  String changeType = 'destination_changed',
  Object? estimate = 18.4,
  Object? delta = 1.9,
  Object? newDestination = '123 Main St',
  String rideId = 'r1',
  String currency = 'CAD',
}) =>
    {
      'event': 'ride_route_updated',
      'ride_id': rideId,
      'change_type': changeType,
      'currency': currency,
      'driver_earning_estimate': ?estimate,
      'driver_earning_estimate_delta': ?delta,
      'new_destination': ?newDestination,
      // An older server's rider-side keys: never read.
      'fare_delta': 2.5,
      'new_total': 24.5,
    };

void main() {
  group('RouteChangeNotice.tryParse', () {
    test("the driver's new estimate and its change", () {
      final n = RouteChangeNotice.tryParse(routeUpdated())!;
      expect(n.rideId, 'r1');
      expect(n.estimate, 18.4);
      expect(n.delta, 1.9);
      expect(n.newDestination, '123 Main St');
      expect(n.message, r'Est. earnings now C$18.40 (+C$1.90)');
      expect(n.message, isNot(contains('24.50')));
    });

    test('a shorter trip (negative delta) says so', () {
      final n = RouteChangeNotice.tryParse(routeUpdated(delta: -4.0))!;
      expect(n.message, r'Est. earnings now C$18.40 (−C$4.00)');
    });

    test('no delta (unknown) or a zero delta: the estimate alone', () {
      expect(RouteChangeNotice.tryParse(routeUpdated(delta: null))!.message,
          r'Est. earnings now C$18.40');
      expect(RouteChangeNotice.tryParse(routeUpdated(delta: 0))!.message,
          r'Est. earnings now C$18.40');
    });

    test('numeric strings are accepted', () {
      final n =
          RouteChangeNotice.tryParse(routeUpdated(estimate: '20', delta: '1.5'))!;
      expect(n.message, r'Est. earnings now C$20.00 (+C$1.50)');
    });

    test('no estimate (old server): no notice, even with new_total', () {
      expect(RouteChangeNotice.tryParse(routeUpdated(estimate: null)), isNull);
      for (final bad in ['abc', '', double.nan, double.infinity, -1]) {
        expect(RouteChangeNotice.tryParse(routeUpdated(estimate: bad)), isNull,
            reason: 'estimate=$bad');
      }
    });

    test('a stop change carries the estimate too', () {
      expect(
          RouteChangeNotice.tryParse(routeUpdated(changeType: 'stop_added')),
          isNotNull);
    });

    test('other currencies', () {
      expect(
          RouteChangeNotice.tryParse(routeUpdated(currency: 'USD', delta: null))!
              .message,
          r'Est. earnings now $18.40');
    });

    test('new_destination as an object', () {
      expect(
        RouteChangeNotice.tryParse(routeUpdated(newDestination: {'address': '5 Oak', 'lat': 1}))!
            .newDestination,
        '5 Oak',
      );
    });

    test('the dedupe key separates different changes', () {
      final base = RouteChangeNotice.tryParse(routeUpdated())!;
      expect(RouteChangeNotice.tryParse(routeUpdated())!.dedupeKey, base.dedupeKey);
      expect(RouteChangeNotice.tryParse(routeUpdated(estimate: 30))!.dedupeKey,
          isNot(base.dedupeKey));
      expect(RouteChangeNotice.tryParse(routeUpdated(rideId: 'r2'))!.dedupeKey,
          isNot(base.dedupeKey));
    });
  });

  group('RouteChangeDeduper', () {
    test('the second sighting within the window is a duplicate', () {
      final clock = FakeClock();
      final d = RouteChangeDeduper(now: clock.call);
      expect(d.isDuplicate('a'), isFalse);
      clock.advance(const Duration(seconds: 2));
      expect(d.isDuplicate('a'), isTrue);
    });

    test('after the window the same change counts again', () {
      final clock = FakeClock();
      final d = RouteChangeDeduper(now: clock.call);
      expect(d.isDuplicate('a'), isFalse);
      clock.advance(const Duration(seconds: 11));
      expect(d.isDuplicate('a'), isFalse);
    });

    test('different keys never collide', () {
      final d = RouteChangeDeduper(now: FakeClock().call);
      expect(d.isDuplicate('a'), isFalse);
      expect(d.isDuplicate('b'), isFalse);
      expect(d.isDuplicate('a'), isTrue);
      expect(d.isDuplicate('b'), isTrue);
    });

    test('a duplicate does not extend the window', () {
      final clock = FakeClock();
      final d = RouteChangeDeduper(now: clock.call);
      d.isDuplicate('a'); // t=0
      clock.advance(const Duration(seconds: 6));
      expect(d.isDuplicate('a'), isTrue); // t=6
      clock.advance(const Duration(seconds: 6)); // t=12: 12 s since first
      expect(d.isDuplicate('a'), isFalse);
    });
  });
}
