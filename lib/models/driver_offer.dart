import 'package:flutter/foundation.dart';

/// The driver-specific view of an offer: `RideResponse.driver_offer`
/// (`DriverRideOfferInfo` in the API's openapi), sent on every
/// `GET /driver-rides/available` item.
///
/// The ride's own `estimated_distance_km` / `estimated_duration_min` are the
/// TRIP (pickup → drop-off). This adds the leg the driver drives first
/// (their position → pickup) and what the trip pays them after commission.
/// Every field the server may leave null stays null here, and the UI hides
/// what it doesn't have rather than guessing.
@immutable
class DriverOfferInfo {
  const DriverOfferInfo({
    this.driverToPickupDistanceKm,
    this.driverToPickupDurationMin,
    this.pickupToDestinationDistanceKm,
    this.pickupToDestinationDurationMin,
    this.totalDistanceKm,
    this.totalDurationMin,
    this.driverLocationAvailable = false,
    this.estimatedDriverEarning,
    this.currency,
    this.requestedProductName,
    this.requestedCategory,
    this.isClassUpgrade = false,
  });

  /// Null when the server has no fresh GPS fix for this driver.
  final double? driverToPickupDistanceKm;
  final double? driverToPickupDurationMin;

  final double? pickupToDestinationDistanceKm;
  final double? pickupToDestinationDurationMin;

  /// Pickup leg + trip, when the pickup leg is known.
  final double? totalDistanceKm;
  final double? totalDurationMin;

  final bool driverLocationAvailable;

  /// The quoted fare through the same commission split that pays the driver
  /// at completion. Null when the ride has no quoted fare or the split failed.
  final double? estimatedDriverEarning;

  /// ISO code (e.g. `CAD`) of [estimatedDriverEarning], when sent.
  final String? currency;

  /// Phase J class-upgrade fallback (API #211): what the rider booked (and
  /// pays for) — the product's name, else null — and the stored requested
  /// class (e.g. `standard`). Null on servers that don't send them.
  final String? requestedProductName;
  final String? requestedCategory;

  /// True when this driver's vehicle is a higher class than the one booked:
  /// the fare and [estimatedDriverEarning] are still the booked class's.
  /// Only a literal `true` counts; absent (older servers) is false.
  final bool isClassUpgrade;

  /// True when the server sent the driver → pickup leg.
  bool get hasPickupLeg =>
      driverToPickupDistanceKm != null || driverToPickupDurationMin != null;

  /// Reads `driver_offer` off a ride payload; null when absent or not a map
  /// (older servers, the accept response, ride history).
  static DriverOfferInfo? fromJson(Object? json) {
    if (json is! Map) return null;
    return DriverOfferInfo(
      driverToPickupDistanceKm: _num(json['driver_to_pickup_distance_km']),
      driverToPickupDurationMin: _num(json['driver_to_pickup_duration_min']),
      pickupToDestinationDistanceKm:
          _num(json['pickup_to_destination_distance_km']),
      pickupToDestinationDurationMin:
          _num(json['pickup_to_destination_duration_min']),
      totalDistanceKm: _num(json['total_distance_km']),
      totalDurationMin: _num(json['total_duration_min']),
      driverLocationAvailable: json['driver_location_available'] == true,
      estimatedDriverEarning: _num(json['estimated_driver_earning']),
      currency: () {
        final c = json['currency']?.toString().trim();
        return (c == null || c.isEmpty) ? null : c.toUpperCase();
      }(),
      requestedProductName: _text(json['requested_product_name']),
      requestedCategory: _text(json['requested_category']),
      isClassUpgrade: json['is_class_upgrade'] == true,
    );
  }

  static String? _text(Object? v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty || s == 'null' ? null : s;
  }

  static double? _num(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v);
    return null;
  }
}
