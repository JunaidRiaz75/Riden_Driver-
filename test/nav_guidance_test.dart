import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/nav_guidance.dart';

// Shaped like OSRM's /route/v1/driving/...?steps=true response: each step's
// maneuver is the one at the START of that step.
Map<String, dynamic> _step(String type, double dist,
        {String? modifier, String name = '', int? exit}) =>
    {
      'distance': dist,
      'name': name,
      'maneuver': {
        'type': type,
        'modifier': ?modifier,
        'exit': ?exit,
        'location': [-123.1, 49.2],
      },
    };

Map<String, dynamic> _route() => {
      'legs': [
        {
          'steps': [
            _step('depart', 500, name: 'Main Street'),
            _step('turn', 800, modifier: 'left', name: 'Pender Street'),
            _step('roundabout', 300, name: 'Beach Avenue', exit: 2),
            _step('turn', 400, modifier: 'slight right', name: 'Burrard Street'),
            _step('arrive', 0, modifier: 'right'),
          ]
        }
      ]
    };

void main() {
  final steps = NavGuidance.parseOsrm(_route(), lastLegLabel: 'pickup');

  test('maneuver positions are the running total of the step lengths', () {
    expect(steps.map((s) => s.maneuverAtM).toList(), [0, 500, 1300, 1600, 2000]);
    expect(steps.last.arriveLabel, 'pickup');
  });

  test('the next manoeuvre and its distance', () {
    final g = NavGuidance()..setRoute(steps, routeLengthM: 2000);
    var s = g.stateAt(0)!; // depart is silent
    expect(s.step.type, 'turn');
    expect(s.distanceM, 500);
    s = g.stateAt(450)!;
    expect(s.distanceM, closeTo(50, 1e-9));
    s = g.stateAt(520)!; // just past the left turn → the roundabout is next
    expect(s.step.type, 'roundabout');
    expect(s.distanceM, closeTo(780, 1e-9));
    expect(g.stateAt(1999)!.step.isArrive, isTrue);
    expect(g.stateAt(2020), isNull); // past the arrival
  });

  test('step distances are scaled to the drawn route length', () {
    final g = NavGuidance()..setRoute(steps, routeLengthM: 2200); // polyline 10% longer
    expect(g.stateAt(0)!.distanceM, closeTo(550, 1e-9));
  });

  test('wording', () {
    expect(steps[1].instruction, 'Turn left onto Pender Street');
    expect(steps[2].instruction, 'At the roundabout, take the second exit onto Beach Avenue');
    expect(steps[3].instruction, 'Bear right onto Burrard Street');
    expect(steps[4].instruction, 'Arrive at the pickup, on the right');
    final stop = NavGuidance.parseOsrm({
      'legs': [
        {'steps': [_step('depart', 100), _step('arrive', 0)]},
        {'steps': [_step('depart', 100), _step('arrive', 0)]},
      ]
    });
    expect(stop.where((s) => s.isArrive).map((s) => s.arriveLabel).toList(),
        ['stop', 'destination']);
    expect(NavStep(type: 'turn', modifier: 'uturn', maneuverAtM: 0, lengthM: 0).instruction,
        'Make a U-turn');
    expect(NavStep(type: 'continue', modifier: 'straight', maneuverAtM: 0, lengthM: 0).instruction,
        'Continue straight');
    expect(NavStep(type: 'turn', modifier: 'right', maneuverAtM: 0, lengthM: 0).icon, NavIcon.right);
  });

  test('distances read well for the banner and the voice', () {
    expect(NavGuidance.shortDistance(34), '30 m');
    expect(NavGuidance.shortDistance(260), '250 m');
    expect(NavGuidance.shortDistance(1240), '1.2 km');
    expect(NavGuidance.spokenDistance(380), '400 meters');
    expect(NavGuidance.spokenDistance(2000), '2.0 kilometers');
  });

  test('each manoeuvre is announced at 400 m, 150 m and at the turn — once', () {
    final g = NavGuidance()..setRoute(steps, routeLengthM: 2000);
    final said = <String>[];
    for (var p = 0.0; p <= 520; p += 10) {
      final s = g.stateAt(p);
      if (s == null) continue;
      final a = g.announcement(s);
      if (a != null) said.add(a);
    }
    // The left turn is at 500 m, so the 400 m prompt fires after 100 m driven.
    expect(said, [
      'In 400 meters, turn left onto Pender Street',
      'In 150 meters, turn left onto Pender Street',
      'Turn left onto Pender Street',
    ]);
  });

  test('far announcements come first when there is room, and never repeat', () {
    final long = NavGuidance.parseOsrm({
      'legs': [
        {'steps': [_step('depart', 3000), _step('turn', 100, modifier: 'right', name: 'A St'), _step('arrive', 0)]}
      ]
    });
    final g = NavGuidance()..setRoute(long, routeLengthM: 3100);
    final said = <String>[];
    for (var p = 0.0; p <= 3000; p += 5) {
      final s = g.stateAt(p);
      final a = s == null ? null : g.announcement(s);
      if (a != null && a.contains('A St')) said.add(a);
    }
    expect(said.length, 3);
    expect(said[0], startsWith('In 400 meters'));
    expect(said[1], startsWith('In 150 meters'));
    expect(said[2], 'Turn right onto A St');
  });

  test('a new route resets what has been said', () {
    final g = NavGuidance()..setRoute(steps, routeLengthM: 2000);
    final s = g.stateAt(495)!;
    expect(g.announcement(s), 'Turn left onto Pender Street');
    expect(g.announcement(s), isNull);
    g.setRoute(steps, routeLengthM: 2000);
    expect(g.announcement(g.stateAt(495)!), isNotNull);
  });

  test('mini-roundabout turns and U-turns read correctly', () {
    expect(
        NavStep(type: 'roundabout turn', modifier: 'left', name: 'Oak St', maneuverAtM: 0, lengthM: 0).instruction,
        'Turn left at the roundabout onto Oak St');
    expect(NavStep(type: 'continue', modifier: 'uturn', maneuverAtM: 0, lengthM: 0).instruction,
        'Make a U-turn');
    expect(NavStep(type: 'continue', modifier: 'left', name: 'A St', maneuverAtM: 0, lengthM: 0).instruction,
        'Turn left onto A St');
    expect(NavStep(type: 'fork', modifier: 'straight', maneuverAtM: 0, lengthM: 0).icon, NavIcon.straight);
    expect(NavStep(type: 'end of road', modifier: 'right', name: 'B St', maneuverAtM: 0, lengthM: 0).instruction,
        'Turn right onto B St');
  });

  test('a road changing name is only announced at the last moment', () {
    final r = NavGuidance.parseOsrm({
      'legs': [
        {'steps': [_step('depart', 1000), _step('new name', 800, name: 'Main St'), _step('arrive', 0)]}
      ]
    });
    final g = NavGuidance()..setRoute(r, routeLengthM: 1800);
    final said = <String>[];
    for (var p = 0.0; p <= 1010; p += 5) {
      final s = g.stateAt(p);
      final a = s == null ? null : g.announcement(s);
      if (a != null) said.add(a);
    }
    expect(said, ['Continue onto Main St']);
  });
}
