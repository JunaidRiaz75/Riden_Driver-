// The passenger's ride preferences as the driver app reads them: defensive
// parsing of the two payload keys (older servers omit them, newer ones may add
// values), which chips are worth showing, how a BookingModel carries them, and
// that nothing that prints can leak a value.

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/passenger_ride_prefs.dart';

Map<String, dynamic> _ride({Object? comfort = _unset, Object? needs = _unset, String status = 'driver_assigned'}) => {
      'id': 'r1',
      'status': status,
      'pickup_lat': 49.89,
      'pickup_lng': -97.13,
      'dropoff_lat': 49.91,
      'dropoff_lng': -97.24,
      'estimated_fare': 24.5,
      'currency': 'CAD',
      if (comfort != _unset) 'passenger_preferences': comfort,
      if (needs != _unset) 'accessibility_needs': needs,
    };

const Object _unset = Object();

void main() {
  group('older servers and empty payloads', () {
    test('a ride without either key has nothing to show', () {
      final p = PassengerRidePrefs.fromRideJson(_ride());
      expect(p, PassengerRidePrefs.none);
      expect(p.isEmpty, isTrue);
      expect(p.isNotEmpty, isFalse);
      expect(p.comfortChips, isEmpty);
      expect(p.hasAccessibility, isFalse);
    });

    test('nulls (what the API sends when nothing is set) show nothing', () {
      final p = PassengerRidePrefs.fromRideJson(_ride(comfort: null, needs: null));
      expect(p.isEmpty, isTrue);
    });

    test('all "no_preference" and an empty list show nothing', () {
      final p = PassengerRidePrefs.fromRideJson(_ride(
        comfort: {'temperature': 'no_preference', 'conversation': 'no_preference', 'music': 'no_preference'},
        needs: <dynamic>[],
      ));
      expect(p.isEmpty, isTrue);
      expect(p.hasComfort, isFalse);
      expect(p.hasAccessibility, isFalse);
    });

    test('anything that is not a ride map is "none"', () {
      for (final bad in [null, 5, 'x', <dynamic>[], true]) {
        expect(PassengerRidePrefs.fromRideJson(bad), PassengerRidePrefs.none, reason: '$bad');
      }
    });
  });

  group('comfort chips', () {
    test('only the choices that were made, in a fixed order, with plain wording', () {
      final p = PassengerRidePrefs.fromRideJson(_ride(
        comfort: {'temperature': 'cool', 'conversation': 'quiet', 'music': 'off'},
      ));
      expect(p.comfortChips.map((c) => (c.kind, c.value)), [
        ('temperature', 'cool'),
        ('conversation', 'quiet'),
        ('music', 'off'),
      ]);
      expect(p.comfortChips.map((c) => c.label), ['Prefers cool', 'Prefers quiet', 'Music off']);
    });

    test('one choice made, two left open: one chip', () {
      final p = PassengerRidePrefs.fromRideJson(_ride(
        comfort: {'temperature': 'no_preference', 'conversation': 'chatty', 'music': 'no_preference'},
      ));
      expect(p.comfortChips.single.label, 'Enjoys a chat');
      expect(p.isNotEmpty, isTrue);
      expect(p.hasAccessibility, isFalse);
    });

    test('every value the API can send has wording', () {
      for (final (k, v) in [
        ('temperature', 'cool'),
        ('temperature', 'warm'),
        ('conversation', 'chatty'),
        ('conversation', 'quiet'),
        ('music', 'on'),
        ('music', 'off'),
      ]) {
        final p = PassengerRidePrefs.fromRideJson(_ride(comfort: {k: v}));
        expect(p.comfortChips.single.label, isNotEmpty, reason: '$k=$v');
      }
    });

    test('a value from a newer server, a wrong type or a missing key shows no chip', () {
      final p = PassengerRidePrefs.fromRideJson(_ride(
        comfort: {'temperature': 'arctic', 'conversation': 3, 'extra': 'x'},
      ));
      expect(p.comfortChips, isEmpty);
      expect(p.isEmpty, isTrue);
    });

    test('a comfort block that is not a map is ignored', () {
      for (final bad in ['cool', 5, <dynamic>['cool'], true]) {
        expect(PassengerRidePrefs.fromRideJson(_ride(comfort: bad)).isEmpty, isTrue, reason: '$bad');
      }
    });
  });

  group('accessibility needs', () {
    test('reads {key, label} items, in the order sent', () {
      final p = PassengerRidePrefs.fromRideJson(_ride(needs: [
        {'key': 'wheelchair', 'label': 'Wheelchair - needs space to load it'},
        {'key': 'extra_time', 'label': 'Needs extra time to get in and out'},
      ]));
      expect(p.hasAccessibility, isTrue);
      expect(p.accessibilityNeeds.map((n) => n.key), ['wheelchair', 'extra_time']);
      expect(p.accessibilityNeeds.first.label, 'Wheelchair - needs space to load it');
      expect(p.isNotEmpty, isTrue);
    });

    test('a need alone (no comfort choices) is enough to show the block', () {
      final p = PassengerRidePrefs.fromRideJson(_ride(needs: [
        {'key': 'service_animal', 'label': 'Travelling with a service animal'},
      ]));
      expect(p.hasComfort, isFalse);
      expect(p.hasAccessibility, isTrue);
      expect(p.isEmpty, isFalse);
    });

    test('a missing label falls back to this build\'s wording for a known key', () {
      final p = PassengerRidePrefs.fromRideJson(_ride(needs: [
        {'key': 'hearing_loop'},
        {'key': 'visual_impairment', 'label': '  '},
      ]));
      expect(p.accessibilityNeeds.map((n) => n.label), ['Deaf or hard of hearing', 'Blind or low vision']);
    });

    test('an unknown key from a newer server is shown, humanised, never dropped', () {
      final p = PassengerRidePrefs.fromRideJson(_ride(needs: [
        {'key': 'oxygen_tank'},
      ]));
      expect(p.accessibilityNeeds.single.label, 'Oxygen tank');
    });

    test('a bare list of keys (a shape the app may be given) is read too', () {
      final p = PassengerRidePrefs.fromRideJson(_ride(needs: ['wheelchair', 'extra_time']));
      expect(p.accessibilityNeeds.map((n) => n.key), ['wheelchair', 'extra_time']);
      expect(p.accessibilityNeeds.every((n) => n.label.isNotEmpty), isTrue);
    });

    test('duplicates, blanks and junk entries are skipped', () {
      final p = PassengerRidePrefs.fromRideJson(_ride(needs: [
        {'key': 'wheelchair'},
        {'key': 'wheelchair', 'label': 'again'},
        {'key': ''},
        {'label': 'no key'},
        null,
        7,
        'extra_time',
      ]));
      expect(p.accessibilityNeeds.map((n) => n.key), ['wheelchair', 'extra_time']);
    });

    test('not a list: nothing', () {
      for (final bad in ['wheelchair', 5, {'key': 'wheelchair'}, true]) {
        expect(PassengerRidePrefs.fromRideJson(_ride(needs: bad)).hasAccessibility, isFalse, reason: '$bad');
      }
    });

    test('the parsed list cannot be mutated', () {
      final p = PassengerRidePrefs.fromRideJson(_ride(needs: ['wheelchair']));
      expect(() => p.accessibilityNeeds.add(const AccessibilityNeedInfo('x', 'y')), throwsUnsupportedError);
    });
  });

  group('BookingModel', () {
    test('the accepted-ride payload carries both blocks', () {
      final b = BookingModel.fromJson(_ride(
        comfort: {'temperature': 'warm', 'conversation': 'no_preference', 'music': 'on'},
        needs: [
          {'key': 'wheelchair', 'label': 'Wheelchair - needs space to load it'},
        ],
      ));
      expect(b.isActiveRide, isTrue);
      expect(b.ridePrefs.comfortChips.map((c) => c.label), ['Prefers warm', 'Music on']);
      expect(b.ridePrefs.accessibilityNeeds.single.key, 'wheelchair');
    });

    test('an offer in the available list carries comfort only', () {
      final b = BookingModel.fromJson(_ride(
        status: 'requested',
        comfort: {'temperature': 'cool', 'conversation': 'quiet', 'music': 'no_preference'},
        needs: null, // what the API sends on every offer
      ));
      expect(b.isOpenRequest, isTrue);
      expect(b.ridePrefs.hasComfort, isTrue);
      expect(b.ridePrefs.hasAccessibility, isFalse);
    });

    test('a payload from an older server parses as before, with no preferences', () {
      final b = BookingModel.fromJson(_ride());
      expect(b.ridePrefs, PassengerRidePrefs.none);
      expect(b.ridePrefs.isEmpty, isTrue);
    });

    test('hostile preference blocks never break the rest of the ride', () {
      final b = BookingModel.fromJson(_ride(comfort: 'cool', needs: 7));
      expect(b.stringId, 'r1');
      expect(b.status, 'driver_assigned');
      expect(b.ridePrefs.isEmpty, isTrue);
    });

    test('a model built by hand defaults to none', () {
      final b = BookingModel.fromJson(<String, dynamic>{'id': 1, 'status': 'requested'});
      expect(b.ridePrefs, PassengerRidePrefs.none);
    });
  });

  group('nothing that prints can leak a value', () {
    final secret = PassengerRidePrefs.fromRideJson(_ride(
      comfort: {'temperature': 'cool', 'conversation': 'quiet', 'music': 'off'},
      needs: [
        {'key': 'wheelchair', 'label': 'Wheelchair - needs space to load it'},
      ],
    ));

    test('toString shows no value', () {
      final s = secret.toString().toLowerCase();
      for (final v in ['cool', 'quiet', 'off', 'wheelchair']) {
        expect(s, isNot(contains(v)));
      }
      expect(secret.accessibilityNeeds.single.toString(), isNot(contains('wheelchair')),
          reason: 'AccessibilityNeedInfo has no toString of its own, so Instance of ...');
    });

    test('redactPreferencesForLog removes both keys wherever they are', () {
      const body = '{"items":[{"id":"r1","status":"driver_assigned",'
          '"passenger_preferences":{"temperature":"cool"},'
          '"accessibility_needs":[{"key":"wheelchair","label":"Wheelchair"}]}],'
          '"ride":{"accessibility_needs":null,"nested":{"passenger_preferences":{"music":"on"}}},"total":1}';
      final out = redactPreferencesForLog(body);
      for (final v in ['cool', 'wheelchair', 'Wheelchair', '"on"']) {
        expect(out, isNot(contains(v)), reason: v);
      }
      // the rest of the body is still useful for debugging
      expect(out, contains('"status":"driver_assigned"'));
      expect(out, contains('"total":1'));
      expect(out, contains('[redacted]'));
    });

    test('a body that is not JSON is not printed at all', () {
      expect(redactPreferencesForLog('<html>wheelchair</html>'), isNot(contains('wheelchair')));
      expect(redactPreferencesForLog(''), isNot(contains('wheelchair')));
    });
  });
}
