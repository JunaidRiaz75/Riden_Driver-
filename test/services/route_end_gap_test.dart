// Navigation must never end short of the drop-off silently. When the road
// route stops more than 60 m from the real pin (YWG: an unnamed service road
// ~0.5 km north of the departures curb) the app draws a dashed connector,
// keeps the distance and the arrival guidance aimed at the pin, says nothing
// like "arrive" until the car is within the arrival radius of the pin, and —
// past 300 m — asks once more with the last point held to 50 m.

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/map/mapbox_config.dart';
import 'package:riden_driver_app/services/nav_guidance.dart';
import 'package:riden_driver_app/services/route_end_gap.dart';
import 'package:riden_driver_app/services/smart_routing.dart';

// YWG: where the route used to end, and a curb ~500 m south of it.
const _routeEnd = LatLng(49.916236, -97.233832);
const _curb = LatLng(49.9117, -97.2338);

Map<String, dynamic> _step(String type, double dist, {String? modifier}) => {
  'distance': dist,
  'name': '',
  'maneuver': {'type': type, 'modifier': ?modifier},
};

/// 2 km: depart, a left turn at 1500 m, arrival at 2000 m.
List<NavStep> _steps() => NavGuidance.parseOsrm({
  'legs': [
    {
      'steps': [
        _step('depart', 1500),
        _step('turn', 500, modifier: 'left'),
        _step('arrive', 0, modifier: 'right'),
      ],
    },
  ],
}, lastLegLabel: 'destination');

void main() {
  group('RouteEndGap', () {
    test('measures the line\'s end to the target', () {
      final g = RouteEndGap.measure(const [LatLng(49.9, -97.2), _routeEnd], _curb)!;
      expect(g.routeEnd, _routeEnd);
      expect(g.meters, closeTo(504, 5));
      expect(g.isShort, isTrue);
      expect(g.worthRetry, isTrue);
      expect(g.connector, [_routeEnd, _curb]);
      expect(RouteEndGap.measure(const [], _curb), isNull);
    });

    test('thresholds: 60 m connector, 300 m retry', () {
      RouteEndGap gap(double m) =>
          RouteEndGap(routeEnd: _routeEnd, target: _curb, meters: m);
      expect(gap(60).isShort, isFalse);
      expect(gap(60).connector, isEmpty);
      expect(gap(61).isShort, isTrue);
      expect(gap(300).worthRetry, isFalse);
      expect(gap(301).worthRetry, isTrue);
      // A route that reaches its pin is not touched.
      final reached = RouteEndGap.measure(const [LatLng(49.9, -97.2), _curb], _curb)!;
      expect(reached.meters, closeTo(0, 1e-6));
      expect(reached.isShort, isFalse);
    });

    test('remaining distance aims at the pin and keeps counting down', () {
      const g = RouteEndGap(routeEnd: _routeEnd, target: _curb, meters: 500);
      // On the line: what is left of it plus the whole connector.
      expect(g.remainingM(routeLeftM: 1200, straightToTargetM: 1500), 1700);
      // Past the line's end: the car's own straight line to the pin.
      expect(g.remainingM(routeLeftM: 0, straightToTargetM: 220), 220);
      expect(g.remainingM(routeLeftM: -3, straightToTargetM: 0), 0);
      // Not short: the line's own figure.
      const near = RouteEndGap(routeEnd: _curb, target: _curb, meters: 20);
      expect(near.remainingM(routeLeftM: 900, straightToTargetM: 950), 900);
    });

    test('in the connector zone a reroute has nothing to offer', () {
      const g = RouteEndGap(routeEnd: _routeEnd, target: _curb, meters: 500);
      expect(g.inConnectorZone(300), isTrue);
      expect(g.inConnectorZone(800), isFalse);
      const near = RouteEndGap(routeEnd: _curb, target: _curb, meters: 30);
      expect(near.inConnectorZone(10), isFalse);
    });

    test('the retry is used only when it ends nearer', () {
      const first = RouteEndGap(routeEnd: _routeEnd, target: _curb, meters: 500);
      const nearer = RouteEndGap(routeEnd: _curb, target: _curb, meters: 25);
      const farther = RouteEndGap(routeEnd: _routeEnd, target: _curb, meters: 700);
      expect(RouteEndGap.better(nearer, first), isTrue);
      expect(RouteEndGap.better(farther, first), isFalse);
      expect(RouteEndGap.better(null, first), isFalse);
    });

    test('no premature arrival: only within the radius of the real pin', () {
      // Route ends 500 m short: not at its end, only at the pin.
      expect(
        RouteEndGap.arrivalAllowed(gapM: 500, straightToTargetM: 480, radiusM: 30),
        isFalse,
      );
      expect(
        RouteEndGap.arrivalAllowed(gapM: 500, straightToTargetM: 31, radiusM: 30),
        isFalse,
      );
      expect(
        RouteEndGap.arrivalAllowed(gapM: 500, straightToTargetM: 30, radiusM: 30),
        isTrue,
      );
      // A route that reaches its pin is unchanged.
      expect(
        RouteEndGap.arrivalAllowed(gapM: null, straightToTargetM: 400, radiusM: 30),
        isTrue,
      );
      expect(
        RouteEndGap.arrivalAllowed(gapM: 40, straightToTargetM: 400, radiusM: 30),
        isTrue,
      );
    });
  });

  group('NavGuidance with a route that ends short', () {
    test('without a gap nothing changes', () {
      final g = NavGuidance()..setRoute(_steps(), routeLengthM: 2000);
      expect(g.stateAt(1990)!.distanceM, closeTo(10, 1e-9));
      expect(g.stateAt(2020), isNull);
    });

    test('the arrival distance runs on to the pin, not the line\'s end', () {
      final g = NavGuidance()
        ..setRoute(_steps(), routeLengthM: 2000, endGapM: 500);
      // Before the left turn, the turn is next as before.
      expect(g.stateAt(1000, straightToTargetM: 1300)!.step.type, 'turn');
      // After it: the arrival, 490 m of line + 500 m of connector away.
      final s = g.stateAt(1510, straightToTargetM: 900)!;
      expect(s.step.isArrive, isTrue);
      expect(s.distanceM, closeTo(990, 1e-9));
      // At the line's end the banner still shows the 500 m to go…
      expect(g.stateAt(2000, straightToTargetM: 500)!.distanceM, 500);
      // …and keeps counting down while the car drives the connector.
      expect(g.stateAt(2000, straightToTargetM: 120)!.distanceM, 120);
      expect(g.stateAt(2030, straightToTargetM: 40)!.step.isArrive, isTrue);
    });

    test('"Arrive" is never said at the line\'s end; said at the pin', () {
      final g = NavGuidance()
        ..setRoute(_steps(), routeLengthM: 2000, endGapM: 500);
      bool allowed(double straight) => RouteEndGap.arrivalAllowed(
        gapM: 500,
        straightToTargetM: straight,
        radiusM: 30,
      );
      // At the line's end the old code said "Arrive at the destination".
      var st = g.stateAt(2000, straightToTargetM: 500)!;
      expect(g.announcement(st, arrivalAllowed: allowed(500)), isNull);
      // 35 m from the pin: still outside the 30 m arrival radius.
      st = g.stateAt(2000, straightToTargetM: 35)!;
      expect(g.announcement(st, arrivalAllowed: allowed(35)), isNull);
      // Inside it: said once.
      st = g.stateAt(2000, straightToTargetM: 25)!;
      expect(
        g.announcement(st, arrivalAllowed: allowed(25)),
        'Arrive at the destination, on the right',
      );
      st = g.stateAt(2000, straightToTargetM: 10)!;
      expect(g.announcement(st, arrivalAllowed: allowed(10)), isNull);
    });

    test('the far warning names the real distance', () {
      final g = NavGuidance()
        ..setRoute(_steps(), routeLengthM: 2000, endGapM: 500);
      // 400 m of line + 500 m connector = 900 m: too far for any prompt.
      var st = g.stateAt(1600, straightToTargetM: 850)!;
      expect(g.announcement(st, arrivalAllowed: false), isNull);
      // 150 m before the pin (on the connector): the 150 m warning.
      st = g.stateAt(2000, straightToTargetM: 150)!;
      expect(
        g.announcement(st, arrivalAllowed: false),
        'In 150 meters, arrive at the destination, on the right',
      );
    });

    test('a ride stop\'s arrival is not the final one', () {
      final steps = NavGuidance.parseOsrm({
        'legs': [
          {
            'steps': [_step('depart', 500), _step('arrive', 0)],
          },
          {
            'steps': [_step('depart', 500), _step('arrive', 0)],
          },
        ],
      });
      final g = NavGuidance()..setRoute(steps, routeLengthM: 1000, endGapM: 400);
      final stop = g.stateAt(490, straightToTargetM: 900)!;
      expect(stop.step.arriveLabel, 'stop');
      expect(g.isFinalArrival(stop), isFalse);
      expect(stop.distanceM, closeTo(10, 1e-9));
      expect(g.announcement(stop, arrivalAllowed: false), 'Arrive at your stop');
    });

    test('clear() forgets the gap', () {
      final g = NavGuidance()
        ..setRoute(_steps(), routeLengthM: 2000, endGapM: 500)
        ..clear()
        ..setRoute(_steps(), routeLengthM: 2000);
      expect(g.stateAt(2020, straightToTargetM: 300), isNull);
    });
  });

  group('the bounded re-request', () {
    const origin = LatLng(49.90, -97.20);
    setUp(MapboxConfig.enableForTests);
    tearDown(MapboxConfig.disableForTests);

    test('OSRM: last point 50 m from either side', () {
      final q = OsrmRouteQuery.build(
        origin: origin,
        destination: _curb,
        smart: false,
        destinationRadiusM: RouteEndGap.retryRadiusM,
        relaxDestination: true,
      ).queryParameters;
      expect(q['approaches'], 'unrestricted;unrestricted');
      expect(q['radiuses'], 'unlimited;50');
    });

    test('OSRM with a heading and a stop', () {
      final q = OsrmRouteQuery.build(
        origin: origin,
        waypoints: const [LatLng(49.905, -97.21)],
        destination: _curb,
        heading: 90,
        destinationRadiusM: 50,
        relaxDestination: true,
      ).queryParameters;
      expect(q['approaches'], 'unrestricted;curb;unrestricted');
      expect(q['radiuses'], '50;unlimited;50');
      expect(q['bearings'], '90,60;;');
    });

    test('Mapbox: same params', () {
      final q = MapboxRouteQuery.build(
        origin: origin,
        destination: _curb,
        destinationRadiusM: 50,
        relaxDestination: true,
      )!.queryParameters;
      expect(q['approaches'], 'unrestricted;unrestricted');
      expect(q['radiuses'], 'unlimited;50');
    });

    test('the normal request is unchanged (curb, unlimited)', () {
      final q = OsrmRouteQuery.build(
        origin: origin,
        destination: _curb,
        smart: false,
      ).queryParameters;
      expect(q['approaches'], 'unrestricted;curb');
      expect(q.containsKey('radiuses'), isFalse);
      final m = MapboxRouteQuery.build(
        origin: origin,
        destination: _curb,
        heading: 10,
      )!.queryParameters;
      expect(m['approaches'], 'unrestricted;curb');
      expect(m['radiuses'], '50;unlimited');
    });
  });
}
