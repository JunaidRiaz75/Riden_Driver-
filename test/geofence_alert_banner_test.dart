import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/arsb_message.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/geofence_alert_banner.dart';

ArsbGeofenceAlert alert({
  String zone = 'Richardson Airport',
  String restriction = 'airport_tnc',
  double? distance = 120,
  String? severity,
}) =>
    ArsbGeofenceAlert(zoneName: zone, restriction: restriction, distanceM: distance, severity: severity);

void main() {
  group('restriction wording', () {
    test('the zone library\'s types read naturally', () {
      expect(geofenceRestrictionLabel('no_stopping'), 'No stopping');
      expect(geofenceRestrictionLabel('school'), 'School zone — keep to the limit');
      expect(geofenceRestrictionLabel('hospital'), 'Hospital emergency access');
      expect(geofenceRestrictionLabel('airport_tnc'), 'Airport pickup zone');
      expect(geofenceRestrictionLabel('construction'), 'Construction zone');
      expect(geofenceRestrictionLabel('custom_restricted'), 'Restricted area');
    });

    test('pickup and drop-off restrictions', () {
      expect(geofenceRestrictionLabel('no_pickup'), 'No pickups here');
      expect(geofenceRestrictionLabel('no_dropoff'), 'No drop-offs here');
    });

    test('matching ignores case and padding', () {
      expect(geofenceRestrictionLabel('  NO_STOPPING '), 'No stopping');
    });

    test('an unknown restriction is tidied, never shown as a raw code', () {
      expect(geofenceRestrictionLabel('speed_limit_30'), 'Speed limit 30');
      expect(geofenceRestrictionLabel('loading-zone'), 'Loading zone');
      expect(geofenceRestrictionLabel('Bus lane'), 'Bus lane');
    });

    test('a restriction with nothing readable in it does not crash', () {
      // Used to throw a RangeError on spaced[0] of an empty string.
      for (final r in ['_', '__', '-', '_-_', ' _ ']) {
        expect(geofenceRestrictionLabel(r), '', reason: 'restriction="$r"');
      }
      expect(geofenceTitle(alert(zone: '', restriction: '_')), 'Restricted zone');
    });

    test('nothing in, nothing out', () {
      expect(geofenceRestrictionLabel(''), '');
      expect(geofenceRestrictionLabel('   '), '');
    });
  });

  group('title', () {
    test('is the zone name', () {
      expect(geofenceTitle(alert(zone: 'Seven Oaks Hospital')), 'Seven Oaks Hospital');
    });

    test('falls back to the restriction, then to a generic title', () {
      expect(geofenceTitle(alert(zone: '', restriction: 'no_stopping')), 'No stopping');
      expect(geofenceTitle(alert(zone: '', restriction: '')), 'Restricted zone');
    });
  });

  group('distance to the boundary', () {
    test('metres below a kilometre', () {
      expect(geofenceDistanceLabel(120), '120 m to the boundary');
      expect(geofenceDistanceLabel(120.6), '121 m to the boundary');
      expect(geofenceDistanceLabel(5), '5 m to the boundary');
      expect(geofenceDistanceLabel(999), '999 m to the boundary');
    });

    test('kilometres from 1000 m', () {
      expect(geofenceDistanceLabel(1000), '1.0 km to the boundary');
      expect(geofenceDistanceLabel(2450), '2.5 km to the boundary');
    });

    test('at or inside the boundary', () {
      expect(geofenceDistanceLabel(0), 'You\'re in the zone now');
      expect(geofenceDistanceLabel(3), 'You\'re in the zone now');
    });

    test('unknown distance shows nothing', () {
      expect(geofenceDistanceLabel(null), isNull);
    });
  });

  group('severity', () {
    test('only "critical" is urgent', () {
      expect(geofenceIsUrgent(alert(severity: 'critical')), isTrue);
      expect(geofenceIsUrgent(alert(severity: 'warning')), isFalse);
      expect(geofenceIsUrgent(alert(severity: 'info')), isFalse);
      expect(geofenceIsUrgent(alert()), isFalse);
    });

    test('amber by default, cyan for info, brand red only for critical', () {
      expect(geofenceAccent(alert()), const Color(0xFFF5A623));
      expect(geofenceAccent(alert(severity: 'warning')), const Color(0xFFF5A623));
      expect(geofenceAccent(alert(severity: 'info')), RidenColors.accentCyan);
      expect(geofenceAccent(alert(severity: 'critical')), RidenColors.brandRed);
    });
  });
}
