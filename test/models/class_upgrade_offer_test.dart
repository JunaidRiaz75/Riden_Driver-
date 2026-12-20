// Phase J class-upgrade fallback (API #211): `driver_offer` and the ride gain
// `requested_product_name` / `requested_category` / `is_class_upgrade` (and the
// ride `matched_category`). An upgrade offer is labelled with the class the
// rider booked; on servers that don't send the fields nothing changes.

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/driver_offer.dart';
import 'package:riden_driver_app/models/driver_vehicle.dart';

/// Shaped like a live `RideResponse` from GET /driver-rides/available.
Map<String, dynamic> _ride([Map<String, dynamic> extra = const {}]) => {
      'id': '66f0c0ffee0000000000abcd',
      'status': 'requested',
      'currency': 'CAD',
      'estimated_fare': 24.5,
      'vehicle_category': 'standard',
      'product_name': 'Riden Standard',
      ...extra,
    };

Map<String, dynamic> _offer([Map<String, dynamic> extra = const {}]) => {
      'driver_to_pickup_distance_km': 1.8,
      'estimated_driver_earning': 18.62,
      'currency': 'CAD',
      ...extra,
    };

void main() {
  group('DriverOfferInfo.fromJson', () {
    test('reads the three upgrade fields', () {
      final o = DriverOfferInfo.fromJson(_offer({
        'requested_product_name': 'Riden Standard',
        'requested_category': 'standard',
        'is_class_upgrade': true,
      }))!;
      expect(o.requestedProductName, 'Riden Standard');
      expect(o.requestedCategory, 'standard');
      expect(o.isClassUpgrade, isTrue);
    });

    test('absent (current prod): null names, not an upgrade', () {
      final o = DriverOfferInfo.fromJson(_offer())!;
      expect(o.requestedProductName, isNull);
      expect(o.requestedCategory, isNull);
      expect(o.isClassUpgrade, isFalse);
    });

    test('only a literal true is an upgrade; blank names are null', () {
      for (final v in ['true', 1, null, 'yes']) {
        expect(DriverOfferInfo.fromJson(_offer({'is_class_upgrade': v}))!.isClassUpgrade,
            isFalse,
            reason: '$v');
      }
      final o = DriverOfferInfo.fromJson(
          _offer({'requested_product_name': '  ', 'requested_category': ''}))!;
      expect(o.requestedProductName, isNull);
      expect(o.requestedCategory, isNull);
    });
  });

  group('BookingModel.classUpgradeLabel', () {
    test('upgrade offer: "Upgrade · Rider booked {requested_product_name}"', () {
      final b = BookingModel.fromJson(_ride({
        'product_name': 'Something else',
        'driver_offer': _offer({
          'requested_product_name': 'Riden Standard',
          'requested_category': 'standard',
          'is_class_upgrade': true,
        }),
      }));
      expect(b.isClassUpgrade, isTrue);
      expect(b.classUpgradeLabel, 'Upgrade · Rider booked Riden Standard');
    });

    test('no product name anywhere: the requested class\'s display name', () {
      final b = BookingModel.fromJson(_ride({
        'product_name': null,
        'driver_offer': _offer({'requested_category': 'economy', 'is_class_upgrade': true}),
      }));
      expect(b.classUpgradeLabel, 'Upgrade · Rider booked Standard');
    });

    test('offer without names: falls back to the ride\'s product_name', () {
      final b = BookingModel.fromJson(_ride({
        'driver_offer': _offer({'is_class_upgrade': true}),
      }));
      expect(b.classUpgradeLabel, 'Upgrade · Rider booked Riden Standard');
    });

    test('nothing known about the booked class: just "Upgrade"', () {
      final b = BookingModel.fromJson({
        'id': 'r1',
        'status': 'requested',
        'driver_offer': {'is_class_upgrade': true},
      });
      expect(b.classUpgradeLabel, 'Upgrade');
    });

    test('an exact-class offer has no label', () {
      final b = BookingModel.fromJson(_ride({
        'driver_offer': _offer({
          'requested_product_name': 'Riden Standard',
          'requested_category': 'standard',
          'is_class_upgrade': false,
        }),
      }));
      expect(b.isClassUpgrade, isFalse);
      expect(b.classUpgradeLabel, isNull);
    });

    test('current prod payloads (no fields) have no label', () {
      expect(BookingModel.fromJson(_ride({'driver_offer': _offer()})).classUpgradeLabel, isNull);
      expect(BookingModel.fromJson(_ride()).classUpgradeLabel, isNull);
      expect(BookingModel.fromJson(const {'id': 'r1'}).classUpgradeLabel, isNull);
    });

    test('assigned ride (accept response / active ride): is_class_upgrade on the ride', () {
      final b = BookingModel.fromJson(_ride({
        'status': 'driver_assigned',
        'is_class_upgrade': true,
        'matched_category': 'premium',
      }));
      expect(b.rideIsClassUpgrade, isTrue);
      expect(b.matchedCategory, 'premium');
      expect(b.classUpgradeLabel, 'Upgrade · Rider booked Riden Standard');
    });

    test('the offer copied onto the accepted ride keeps the label', () {
      final offered = BookingModel.fromJson(_ride({
        'driver_offer': _offer({'requested_product_name': 'Riden Standard', 'is_class_upgrade': true}),
      }));
      // The accept response on an older server: no driver_offer, no flag.
      final accepted = BookingModel.fromJson(_ride({'status': 'driver_assigned'}));
      expect(accepted.classUpgradeLabel, isNull);
      accepted.driverOffer = offered.driverOffer;
      expect(accepted.classUpgradeLabel, 'Upgrade · Rider booked Riden Standard');
    });
  });

  group('vehicleCategoryDisplayName', () {
    test('canonical classes and legacy aliases', () {
      expect(vehicleCategoryDisplayName('standard'), 'Standard');
      expect(vehicleCategoryDisplayName('economy'), 'Standard');
      expect(vehicleCategoryDisplayName('SUV'), 'SUV');
      expect(vehicleCategoryDisplayName('van'), 'Van / XL');
      expect(vehicleCategoryDisplayName('luxury'), 'Premium');
      expect(vehicleCategoryDisplayName('premium'), 'Premium');
      expect(vehicleCategoryDisplayName('handicap'), 'Wheelchair accessible');
    });

    test('unknown is title-cased; empty is null', () {
      expect(vehicleCategoryDisplayName('pet_friendly'), 'Pet Friendly');
      expect(vehicleCategoryDisplayName(''), isNull);
      expect(vehicleCategoryDisplayName(null), isNull);
    });
  });
}
