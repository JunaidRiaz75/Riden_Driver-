// The socket handles one route change ONCE (trip stops, DESIGN §4.3): the
// duplicate frame is dropped and the `destination_changed` alias is
// accepted only when the main frame hasn't already been handled. The
// banner's estimate line comes from the driver's own
// `driver_earning_estimate` (Amendment 3), never the rider's new total.

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/models/route_change_event.dart';
import 'package:riden_driver_app/models/route_change_notice.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';
import 'package:riden_driver_app/services/route_change_inbox.dart';

Map<String, dynamic> routeUpdated({String rideId = 'r1'}) => {
      'event': 'ride_route_updated',
      'ride_id': rideId,
      'change_type': 'destination_changed',
      'currency': 'CAD',
      'driver_earning_estimate': 18.4,
      'driver_earning_estimate_delta': 1.9,
      'new_destination': {'address': '123 Main St'},
    };

Map<String, dynamic> alias({String key = 'event', String rideId = 'r1'}) => {
      key: 'destination_changed',
      'ride_id': rideId,
      'currency': 'CAD',
      'driver_earning_estimate': 18.4,
      'driver_earning_estimate_delta': 1.9,
      'new_destination': {'address': '123 Main St'},
    };

void main() {
  late List<Map<String, dynamic>> delivered;

  setUp(() {
    delivered = [];
    RouteChangeInbox.I.resetForTests();
    DriverSocketService.I.routeUpdateSink = delivered.add;
  });

  tearDown(() {
    DriverSocketService.I.routeUpdateSink = null;
  });

  test('a ride_route_updated reaches the booking untouched', () {
    final frame = routeUpdated();
    DriverSocketService.I.handleFrameForTest(frame);
    expect(delivered, hasLength(1));
    expect(identical(delivered.single, frame), isTrue, reason: 'the very same payload, not a copy');
  });

  test('the same frame twice (driver frame + ride broadcast) is handled once', () {
    DriverSocketService.I.handleFrameForTest(routeUpdated());
    DriverSocketService.I.handleFrameForTest(routeUpdated());
    expect(delivered, hasLength(1));
  });

  test('the destination_changed alias is delivered (event- or type-keyed) with change_type filled in', () {
    DriverSocketService.I.handleFrameForTest(alias(key: 'event', rideId: 'a1'));
    DriverSocketService.I.handleFrameForTest(alias(key: 'type', rideId: 'a2'));
    expect(delivered, hasLength(2));
    for (final p in delivered) {
      expect(p['change_type'], 'destination_changed');
    }
  });

  test('the ride_route_updated + alias pair for one change is handled once', () {
    DriverSocketService.I.handleFrameForTest(routeUpdated(rideId: 'pair'));
    DriverSocketService.I.handleFrameForTest(alias(rideId: 'pair'));
    expect(delivered, hasLength(1));
  });

  test('the banner names the new destination and the new estimate + change', () {
    expect(
      BookingController.routeChangeDetail(
          routeUpdated(), RouteChangeKind.destinationChanged),
      r'Now going to 123 Main St · Est. earnings now C$18.40 (+C$1.90)',
    );
  });

  test('a stop being added also shows the estimate when sent', () {
    final stop = routeUpdated()
      ..['change_type'] = 'stop_added'
      ..['driver_earning_estimate_delta'] = -0.5;
    expect(RouteChangeNotice.tryParse(stop)!.message,
        r'Est. earnings now C$18.40 (−C$0.50)');
  });

  test('an old server frame (new_total / fare_delta only) shows no amount', () {
    final old = {
      'event': 'ride_route_updated',
      'ride_id': 'r1',
      'change_type': 'destination_changed',
      'fare_delta': 2.5,
      'new_total': 24.5,
      'new_destination': {'address': '123 Main St'},
    };
    expect(RouteChangeNotice.tryParse(old), isNull);
    final detail = BookingController.routeChangeDetail(
        old, RouteChangeKind.destinationChanged);
    expect(detail, 'Now going to 123 Main St');
    expect(detail, isNot(contains('24.5')));
    expect(detail, isNot(contains('total')));
  });
}
