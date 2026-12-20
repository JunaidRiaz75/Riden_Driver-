import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ActivityDropoffOverrideStore {
  static const _keyPrefix = 'activities_actual_dropoff_';

  static Future<void> save(BookingModel booking) async {
    final rideId = _rideId(booking);
    if (rideId == null) {
      throw ArgumentError('Cannot save an actual drop-off without a ride ID.');
    }
    if (!_validCoordinates(booking.pickupLat, booking.pickupLng) ||
        !_validCoordinates(booking.dropoffLat, booking.dropoffLng)) {
      throw ArgumentError('Cannot save invalid actual ride coordinates.');
    }

    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      '$_keyPrefix$rideId',
      jsonEncode({
        'pickup': {
          'latitude': booking.pickupLat,
          'longitude': booking.pickupLng,
          'title': booking.pickupTitle,
          'address': booking.pickupAddress,
        },
        'dropoff': {
          'latitude': booking.dropoffLat,
          'longitude': booking.dropoffLng,
          'title': booking.destinationTitle,
          'address': booking.destinationAddress,
        },
      }),
    );
  }

  static Future<void> applyTo(BookingModel booking) async {
    final rideId = _rideId(booking);
    if (rideId == null) return;

    final preferences = await SharedPreferences.getInstance();
    final serialized = preferences.getString('$_keyPrefix$rideId');
    if (serialized == null) return;

    try {
      final value = jsonDecode(serialized);
      if (value is! Map<String, dynamic>) {
        debugPrint('Ignoring invalid saved drop-off for ride $rideId.');
        return;
      }

      final pickup = value['pickup'];
      if (pickup is Map<String, dynamic>) {
        final latitude = _asDouble(pickup['latitude']);
        final longitude = _asDouble(pickup['longitude']);
        if (latitude != null &&
            longitude != null &&
            _validCoordinates(latitude, longitude)) {
          booking.updatePickupLocation(
            latitude: latitude,
            longitude: longitude,
            title: pickup['title']?.toString() ?? 'Pickup location',
            address: pickup['address']?.toString() ?? '',
          );
        }
      }

      // Flat values are retained for data written by the earlier app build.
      final dropoffValue = value['dropoff'] is Map<String, dynamic>
          ? value['dropoff'] as Map<String, dynamic>
          : value;
      final latitude = _asDouble(dropoffValue['latitude']);
      final longitude = _asDouble(dropoffValue['longitude']);
      if (latitude == null ||
          longitude == null ||
          !_validCoordinates(latitude, longitude)) {
        debugPrint('Ignoring invalid saved drop-off for ride $rideId.');
        return;
      }

      booking.updateDestinationLocation(
        latitude: latitude,
        longitude: longitude,
        title: dropoffValue['title']?.toString() ?? 'Drop-off location',
        address: dropoffValue['address']?.toString() ?? '',
      );
    } on FormatException catch (error) {
      debugPrint('Could not read saved drop-off for ride $rideId: $error');
    }
  }

  static String? _rideId(BookingModel booking) {
    final value = booking.stringId ?? (booking.id > 0 ? '${booking.id}' : null);
    final rideId = value?.trim();
    return rideId == null || rideId.isEmpty || rideId == '0' ? null : rideId;
  }

  static double? _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }

  static bool _validCoordinates(double latitude, double longitude) =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude >= -90 &&
      latitude <= 90 &&
      longitude >= -180 &&
      longitude <= 180;
}
