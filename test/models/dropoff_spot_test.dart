// Airport drop-off curbs: the server moves the drop-off onto the departures
// curb and names it — flat `dropoff_venue_name` / `dropoff_spot_*` on ride
// payloads and the `ride_route_updated` frame, and `dropoff.venue_name` /
// `spot_*` on `ride_offer` / `ride_offer_updated`. Older servers send none.

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/dropoff_spot.dart';
import 'package:riden_driver_app/models/route_change_event.dart';

class _SignedOutAuth extends GetxController implements AuthController {
  @override
  // ignore: overridden_fields
  var token = ''.obs; // no request leaves the controller
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

const _rideId = '66f0c0ffee0000000000abcd';

const _curb = <String, dynamic>{
  'dropoff_venue_name': 'Vancouver International Airport',
  'dropoff_spot_name': 'Departures',
  'dropoff_spot_level': 'Level 3',
  'dropoff_spot_instructions': 'Inner lane, doors 1-4.',
};

Map<String, dynamic> _ride([Map<String, dynamic> extra = const {}]) => {
  'id': _rideId,
  'status': 'started',
  'currency': 'CAD',
  'pickup_lat': 49.28,
  'pickup_lng': -123.12,
  'dropoff_lat': 49.1949725,
  'dropoff_lng': -123.1797666,
  'pickup_address': '800 Robson St, Vancouver',
  'dropoff_address': 'Vancouver International Airport, Richmond, BC',
  ...extra,
};

void main() {
  group('DropoffSpot parsing', () {
    test('flat ride fields', () {
      final s = DropoffSpot.fromRideJson(_curb);
      expect(s.venueName, 'Vancouver International Airport');
      expect(s.spotName, 'Departures');
      expect(s.spotLevel, 'Level 3');
      expect(s.spotInstructions, 'Inner lane, doors 1-4.');
      expect(s.hasAny, isTrue);
      expect(s.spotLine, 'Departures · Level 3');
      expect(s.label, 'Drop-off: Departures · Level 3');
    });

    test('older server / not at a venue: nothing, never a crash', () {
      for (final json in <Map<String, dynamic>>[
        {},
        {'dropoff_spot_name': null, 'dropoff_spot_level': ''},
        {'dropoff_spot_name': 'null', 'dropoff_venue_name': '  '},
        {'dropoff_spot_name': {'x': 1}, 'dropoff_spot_level': []},
      ]) {
        final s = DropoffSpot.fromRideJson(json);
        expect(s.hasAny, isFalse, reason: '$json');
        expect(s.label, isNull);
      }
    });

    test('offer `dropoff` object, also as a JSON string (push)', () {
      final obj = {
        'latitude': 49.19,
        'longitude': -123.18,
        'address': 'YVR',
        'venue_name': 'Vancouver International Airport',
        'spot_name': 'Departures',
        'spot_level': 'Level 3',
        'spot_instructions': 'Inner lane',
      };
      for (final raw in [obj, jsonEncode(obj)]) {
        final s = DropoffSpot.fromOfferDropoff(raw);
        expect(s.spotLine, 'Departures · Level 3');
        expect(s.venueName, 'Vancouver International Airport');
        expect(s.spotInstructions, 'Inner lane');
      }
      expect(DropoffSpot.fromOfferDropoff(null).hasAny, isFalse);
      expect(DropoffSpot.fromOfferDropoff('not json').hasAny, isFalse);
      expect(DropoffSpot.fromOfferDropoff('{broken').hasAny, isFalse);
      expect(DropoffSpot.fromOfferDropoff({'address': 'X'}).hasAny, isFalse);
    });

    test('label: the level or the venue alone when that is all there is', () {
      expect(
        const DropoffSpot(spotName: 'Departures').label,
        'Drop-off: Departures',
      );
      expect(const DropoffSpot(spotLevel: 'Level 2').spotLine, 'Level 2');
      expect(
        const DropoffSpot(venueName: 'YWG').label,
        'Drop-off: YWG',
      );
    });
  });

  group('BookingModel', () {
    test('a ride payload carries the curb', () {
      final b = BookingModel.fromJson(_ride(_curb));
      expect(b.dropoffSpot.label, 'Drop-off: Departures · Level 3');
      expect(BookingModel.fromJson(_ride()).dropoffSpot.hasAny, isFalse);
    });

    test('a moved destination drops the old curb; the same point keeps it', () {
      final b = BookingModel.fromJson(_ride(_curb));
      b.updateDestinationLocation(
        latitude: b.dropoffLat,
        longitude: b.dropoffLng,
        title: 'YVR',
        address: 'YVR',
      );
      expect(b.dropoffSpot.hasAny, isTrue);
      b.updateDestinationLocation(
        latitude: 49.2,
        longitude: -123.0,
        title: 'Elsewhere',
        address: 'Elsewhere',
      );
      expect(b.dropoffSpot.hasAny, isFalse);
    });

    test('keepDropoffSpotFrom: only for the same drop-off point', () {
      final before = BookingModel.fromJson(_ride(_curb));
      final same = BookingModel.fromJson(_ride())..keepDropoffSpotFrom(before);
      expect(same.dropoffSpot, before.dropoffSpot);
      final moved = BookingModel.fromJson(_ride({'dropoff_lat': 49.3}))
        ..keepDropoffSpotFrom(before);
      expect(moved.dropoffSpot.hasAny, isFalse);
    });
  });

  group('BookingController', () {
    setUpAll(() {
      // The offer refresh plays the alert chime: no audio plugin in tests.
      TestWidgetsFlutterBinding.ensureInitialized();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      for (final name in [
        'xyz.luan/audioplayers.global',
        'xyz.luan/audioplayers',
      ]) {
        messenger.setMockMethodCallHandler(
          MethodChannel(name),
          (_) async => null,
        );
      }
    });
    setUp(() {
      Get.testMode = true;
      Get.put<AuthController>(_SignedOutAuth());
    });
    tearDown(Get.reset);

    test('the ride_offer curb fills an /available row that lacks it', () {
      final c = BookingController();
      c.recordOfferStops({
        'event': 'ride_offer',
        'ride_id': _rideId,
        'dropoff': {
          'lat': 49.19,
          'lng': -123.18,
          'address': 'YVR',
          'venue_name': 'Vancouver International Airport',
          'spot_name': 'Departures',
          'spot_level': 'Level 3',
          'spot_instructions': 'Inner lane',
        },
      });
      final b = c.withOfferFrame(
        BookingModel.fromJson(_ride({'status': 'requested'})),
      );
      expect(b.dropoffSpot.label, 'Drop-off: Departures · Level 3');
      expect(b.dropoffSpot.spotInstructions, 'Inner lane');
    });

    test('ride_offer_updated: the new destination curb replaces the old', () {
      final c = BookingController();
      final offer = BookingModel.fromJson(
        _ride({..._curb, 'status': 'requested'}),
      );
      c.rxCurrentBooking.value = offer;
      c.onOfferUpdated({
        'ride_id': _rideId,
        'dropoff': {
          'latitude': 49.19298543,
          'longitude': -123.18069966,
          'address': 'YVR Domestic',
          'venue_name': 'Vancouver International Airport',
          'spot_name': 'Domestic Departures',
        },
      });
      expect(c.currentBooking!.dropoffSpot.spotLine, 'Domestic Departures');
      // A new destination that is not at a venue clears it.
      c.onOfferUpdated({
        'ride_id': _rideId,
        'dropoff': {'latitude': 49.2, 'longitude': -123.0, 'address': 'Home'},
      });
      expect(c.currentBooking!.dropoffSpot.hasAny, isFalse);
      expect(c.currentBooking!.destinationAddress, 'Home');
    });

    test('ride_route_updated frame: curb + drop-off applied mid-ride', () async {
      final c = BookingController();
      c.rxCurrentBooking.value = BookingModel.fromJson(_ride());
      // Signed out: the re-read fails, so the frame itself is applied.
      await c.onRouteUpdated({
        'ride_id': _rideId,
        'change_type': 'destination_changed',
        'dropoff_lat': 49.19298543,
        'dropoff_lng': -123.18069966,
        'dropoff_address': 'YVR Domestic Terminal',
        'dropoff_venue_name': 'Vancouver International Airport',
        'dropoff_spot_name': 'Domestic Departures',
        'dropoff_spot_level': 'Level 3',
        'dropoff_spot_instructions': 'Inner lane',
      }, announce: false);
      final b = c.currentBooking!;
      expect(b.dropoffLat, 49.19298543);
      expect(b.dropoffLng, -123.18069966);
      expect(b.destinationAddress, 'YVR Domestic Terminal');
      expect(b.dropoffSpot.label, 'Drop-off: Domestic Departures · Level 3');
      expect(b.dropoffSpot.spotInstructions, 'Inner lane');
    });

    test('ride_route_updated to a non-venue clears the curb', () async {
      final c = BookingController();
      c.rxCurrentBooking.value = BookingModel.fromJson(_ride(_curb));
      await c.onRouteUpdated({
        'ride_id': _rideId,
        'change_type': 'destination_changed',
        'dropoff_lat': 49.25,
        'dropoff_lng': -123.1,
        'dropoff_address': '123 Main St',
        'dropoff_venue_name': null,
        'dropoff_spot_name': null,
        'dropoff_spot_level': null,
        'dropoff_spot_instructions': null,
      }, announce: false);
      expect(c.currentBooking!.dropoffSpot.hasAny, isFalse);
      expect(c.currentBooking!.dropoffLat, 49.25);
    });

    test('an older frame (no curb keys, same point) keeps the curb', () async {
      final c = BookingController();
      c.rxCurrentBooking.value = BookingModel.fromJson(_ride(_curb));
      await c.onRouteUpdated({
        'ride_id': _rideId,
        'change_type': 'stop_added',
        'stops': const [],
      }, announce: false);
      expect(c.currentBooking!.dropoffSpot.spotLine, 'Departures · Level 3');
    });

    test('the banner names the new curb', () {
      expect(
        BookingController.routeChangeDetail({
          'ride_id': _rideId,
          'dropoff_address': 'YVR, Richmond',
          'dropoff_spot_name': 'Departures',
          'dropoff_spot_level': 'Level 3',
        }, RouteChangeKind.destinationChanged),
        'Now going to YVR · Departures · Level 3',
      );
      expect(
        BookingController.routeChangeDetail({
          'ride_id': _rideId,
          'dropoff_address': '123 Main St, Vancouver',
        }, RouteChangeKind.destinationChanged),
        'Now going to 123 Main St',
      );
    });
  });
}
