// Amendment 3 guard: a driver screen never shows the passenger's fare.
// Owner decision 2026-10-26 (earnings only, Uber style): nor Riden's
// commission / service fee, a percentage, a fare split or "net" wording.
//
// [hostileRide] is a ride payload carrying every passenger-money key the API
// deny list names (DRIVER_FARE_VISIBILITY.md §2), each with a sentinel
// amount from [passengerAmounts], next to the driver's own money. A screen
// built from it must render none of the sentinels and none of the old
// passenger-fare labels ([passengerFareLabel]).

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// "Rider fare", "% of the fare" / "% of fare", "Fare:", a bare "Fare"
/// label, "fare CAD …", the rider's "New total", and (earnings only) any
/// commission / service / platform / booking fee label, a percentage, and
/// "Net" / "Gross" (a split implies a cut).
final passengerFareLabel = RegExp(
  r'rider fare|% of (the )?fare|fare:|\bfare\b|new total|commission|'
  r'service fee|platform fee|booking fee|riden fee|riden.s (cut|share)|'
  r'\d\s*%|\bnet\b|\bgross\b',
  caseSensitive: false,
);

/// Sentinel passenger amounts: none may appear on a driver screen.
const passengerAmounts = <String>[
  '77.70', // fare
  '66.60', // estimated_fare
  '88.80', // final_fare
  '99.90', // new_total / grand_total
  '11.10', // fare_delta
  '0.55', // waiting_per_minute
  '3.30', // waiting_fee
  '5.50', // platform_commission
  '72.5', // driver_share_percent
  '27.5', // commission_percent
  '4.44', // service_fee
  '2.22', // booking_fee
  '6.06', // platform_fee
];

Map<String, dynamic> hostileRide(Map<String, dynamic> extra) => {
      'id': '66f0c0ffee0000000000abcd',
      'currency': 'CAD',
      'pickup_address': '1 Main St',
      'dropoff_address': '2 Side St',
      'estimated_distance_km': 12.3,
      'estimated_duration_min': 18,
      'fare': 77.7,
      'estimated_fare': 66.6,
      'final_fare': 88.8,
      'total_fare': 99.9,
      'grand_total': 99.9,
      'grand_total_fare': 99.9,
      'new_total': 99.9,
      'price': r'C$77.70',
      'fare_delta': 11.1,
      'fare_details': {'grand_total': 99.9},
      'waiting_per_minute': 0.55,
      'waiting_fee': 3.3,
      'platform_commission': 5.5,
      'commission_percent': 27.5,
      'driver_share_percent': 72.5,
      'service_fee': 4.44,
      'booking_fee': 2.22,
      'platform_fee': 6.06,
      'fare_split': {'platform_share': 6.06, 'driver_share': 72.5},
      ...extra,
    };

/// Every string on screen: Text data, rich text and editable text.
List<String> renderedTexts(WidgetTester tester) => [
      for (final r in tester.widgetList<RichText>(find.byType(RichText)))
        r.text.toPlainText(),
      for (final e in tester.widgetList<EditableText>(find.byType(EditableText)))
        e.controller.text,
    ];

/// Fails when any of [texts] shows a passenger-fare label or amount.
void expectNoPassengerFare(Iterable<String> texts, {String where = ''}) {
  for (final s in texts) {
    expect(passengerFareLabel.hasMatch(s), isFalse,
        reason: '$where: passenger-fare label in "$s"');
    for (final a in passengerAmounts) {
      expect(s.contains(a), isFalse,
          reason: '$where: passenger amount $a in "$s"');
    }
  }
}
