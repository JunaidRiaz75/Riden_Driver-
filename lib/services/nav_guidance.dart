import 'dart:math' as math;

/// How a manoeuvre is drawn in the banner.
enum NavIcon {
  left,
  right,
  slightLeft,
  slightRight,
  sharpLeft,
  sharpRight,
  straight,
  uTurn,
  roundabout,
  merge,
  forkLeft,
  forkRight,
  rampLeft,
  rampRight,
  arrive,
}

/// One manoeuvre of a route.
class NavStep {
  const NavStep({
    required this.type,
    this.modifier,
    this.name = '',
    this.exit,
    required this.maneuverAtM,
    required this.lengthM,
    this.arriveLabel,
  });

  /// OSRM manoeuvre type: turn, new name, depart, arrive, merge, on ramp,
  /// off ramp, fork, end of road, continue, roundabout, rotary, …
  final String type;
  final String? modifier; // left, slight right, uturn, straight, …
  final String name; // the road this step turns ONTO
  final int? exit; // roundabout exit number
  /// Metres along the route where this manoeuvre happens.
  final double maneuverAtM;
  final double lengthM;
  final String? arriveLabel; // "pickup", "stop", "destination"

  bool get isArrive => type == 'arrive';

  /// "Continue straight onto X" / a road changing its name: worth showing,
  /// not worth three voice prompts.
  bool get isMinor =>
      (type == 'new name') ||
      (type == 'continue' && (modifier == null || modifier == 'straight'));

  /// Steps that are not manoeuvres a driver needs to hear about.
  bool get isSilent =>
      type == 'depart' ||
      type == 'notification' ||
      type == 'exit roundabout' ||
      type == 'exit rotary';

  NavIcon get icon {
    if (isArrive) return NavIcon.arrive;
    if (type == 'roundabout' || type == 'rotary') return NavIcon.roundabout;
    final m = modifier ?? 'straight';
    if (type == 'merge') return NavIcon.merge;
    if (type == 'fork') {
      if (m == 'straight' || m.isEmpty) return NavIcon.straight;
      return m.contains('left') ? NavIcon.forkLeft : NavIcon.forkRight;
    }
    if (type == 'on ramp' || type == 'off ramp') {
      return m.contains('left') ? NavIcon.rampLeft : NavIcon.rampRight;
    }
    switch (m) {
      case 'uturn':
        return NavIcon.uTurn;
      case 'sharp left':
        return NavIcon.sharpLeft;
      case 'sharp right':
        return NavIcon.sharpRight;
      case 'slight left':
        return NavIcon.slightLeft;
      case 'slight right':
        return NavIcon.slightRight;
      case 'left':
        return NavIcon.left;
      case 'right':
        return NavIcon.right;
      default:
        return NavIcon.straight;
    }
  }

  /// "Turn left onto Pender Street", "Continue straight", …
  String get instruction {
    final onto = name.isEmpty ? '' : ' onto $name';
    final m = modifier ?? '';
    String side() => m.contains('left')
        ? 'left'
        : m.contains('right')
            ? 'right'
            : '';
    if (isArrive) {
      final label = arriveLabel ?? 'destination';
      final where = label == 'stop' ? 'your stop' : 'the $label';
      final s = side();
      return s.isEmpty
          ? 'Arrive at $where'
          : 'Arrive at $where, on the $s';
    }
    switch (type) {
      case 'roundabout turn':
        // A normal turn made at a mini-roundabout: no exit number.
        final s = side();
        return s.isEmpty
            ? 'Go straight at the roundabout$onto'
            : 'Turn $s at the roundabout$onto';
      case 'roundabout':
      case 'rotary':
        final n = exit;
        final ex = n == null ? 'the exit' : 'the ${_ordinal(n)} exit';
        return 'At the roundabout, take $ex$onto';
      case 'merge':
        final s = side();
        return s.isEmpty ? 'Merge$onto' : 'Merge $s$onto';
      case 'fork':
        final s = side();
        return s.isEmpty ? 'Keep straight$onto' : 'Keep $s$onto';
      case 'on ramp':
        return 'Take the ramp$onto';
      case 'off ramp':
        final s = side();
        return s.isEmpty ? 'Take the exit$onto' : 'Take the exit on the $s$onto';
      case 'new name':
        return 'Continue$onto';
      case 'continue':
        if (m == 'straight' || m.isEmpty) return 'Continue straight$onto';
        if (m == 'uturn') return 'Make a U-turn$onto';
        if (m.startsWith('slight')) return 'Bear ${m.replaceFirst('slight ', '')}$onto';
        return 'Turn $m$onto';
      default:
        if (m == 'uturn') return 'Make a U-turn$onto';
        if (m == 'straight' || m.isEmpty) return 'Continue straight$onto';
        if (m.startsWith('slight')) return 'Bear ${m.replaceFirst('slight ', '')}$onto';
        return 'Turn $m$onto';
    }
  }

  static String _ordinal(int n) {
    const w = {1: 'first', 2: 'second', 3: 'third', 4: 'fourth', 5: 'fifth', 6: 'sixth'};
    return w[n] ?? '${n}th';
  }
}

/// What the banner shows right now.
class NavState {
  const NavState({required this.step, required this.distanceM, required this.index});
  final NavStep step;
  final double distanceM; // to the manoeuvre, along the route
  final int index;
}

/// Turn-by-turn from a route's steps: which manoeuvre is next, how far away,
/// and what to say (once) as the car approaches it.
class NavGuidance {
  List<NavStep> _steps = const [];
  double _scale = 1;

  /// Metres from the route's end to the real target when the route ends
  /// short of it (RouteEndGap), else 0.
  double _endGapM = 0;
  int _finalArrive = -1;
  final Set<int> _spoken = {}; // stepIndex * 10 + level
  /// Distances (m) at which a manoeuvre is announced, far to near.
  static const List<double> announceAt = [400, 150, 40];

  bool get hasRoute => _steps.isNotEmpty;

  /// Parses OSRM's `route` object (requested with `steps=true`).
  ///
  /// [lastLegLabel] names the final arrival ("pickup" / "destination"); an
  /// arrival that ends an earlier leg (a ride stop) is called "stop".
  static List<NavStep> parseOsrm(Map route, {String lastLegLabel = 'destination'}) {
    final out = <NavStep>[];
    var at = 0.0;
    final legs = route['legs'];
    if (legs is! List) return out;
    for (var li = 0; li < legs.length; li++) {
      final leg = legs[li];
      final steps = leg is Map ? leg['steps'] : null;
      if (steps is! List) continue;
      final lastLeg = li == legs.length - 1;
      for (final s in steps) {
        if (s is! Map) continue;
        final man = s['maneuver'];
        if (man is! Map) continue;
        final len = (s['distance'] as num?)?.toDouble() ?? 0;
        final type = man['type']?.toString() ?? 'turn';
        out.add(NavStep(
          type: type,
          modifier: man['modifier']?.toString(),
          name: s['name']?.toString() ?? '',
          exit: (man['exit'] as num?)?.toInt(),
          maneuverAtM: at,
          lengthM: len,
          arriveLabel: type == 'arrive' ? (lastLeg ? lastLegLabel : 'stop') : null,
        ));
        at += len;
      }
    }
    return out;
  }

  /// [routeLengthM] is the drawn polyline's length — the step distances are
  /// scaled to it so the two agree. [endGapM]: the route ends this many
  /// metres short of the real target (0 = it reaches it); the final
  /// arrival is then measured to the target, not to the route's end.
  void setRoute(
    List<NavStep> steps, {
    required double routeLengthM,
    double endGapM = 0,
  }) {
    _steps = steps;
    final total = steps.isEmpty ? 0.0 : steps.last.maneuverAtM + steps.last.lengthM;
    _scale = (total > 0 && routeLengthM > 0) ? routeLengthM / total : 1;
    _endGapM = endGapM > 0 ? endGapM : 0;
    _finalArrive = steps.lastIndexWhere((s) => s.isArrive);
    _spoken.clear();
  }

  void clear() {
    _steps = const [];
    _endGapM = 0;
    _finalArrive = -1;
    _spoken.clear();
  }

  /// [s] is the route's final arrival (not a ride stop's).
  bool isFinalArrival(NavState s) => s.index == _finalArrive;

  /// The next manoeuvre ahead of [progressM] (metres along the route).
  ///
  /// When the route ends short ([setRoute]'s endGapM), the final arrival's
  /// distance runs on past the line's end to the real target: the rest of
  /// the line plus the connector, never more of it than the car's straight
  /// line to the target ([straightToTargetM]). It stays on the banner until
  /// the car is there, instead of vanishing where the road route stopped.
  NavState? stateAt(double progressM, {double? straightToTargetM}) {
    for (var i = 0; i < _steps.length; i++) {
      final s = _steps[i];
      if (s.isSilent) continue;
      var d = s.maneuverAtM * _scale - progressM;
      if (i == _finalArrive && _endGapM > 0) {
        final straight = straightToTargetM ?? _endGapM;
        d = math.max(0.0, d) + math.min(_endGapM, math.max(0.0, straight));
      }
      if (d > -8) {
        // Not passed yet (8 m of slack for GPS / polyline rounding).
        return NavState(step: s, distanceM: math.max(0, d), index: i);
      }
    }
    return null;
  }

  /// What to say now (at most one phrase), marking it as said.
  ///
  /// [arrivalAllowed] false (RouteEndGap.arrivalAllowed: the route ended
  /// short and the car is not yet within the arrival radius of the real
  /// target) holds back the final "Arrive at …" until it is.
  String? announcement(NavState s, {bool arrivalAllowed = true}) {
    final d = s.distanceM;
    for (var level = announceAt.length - 1; level >= 0; level--) {
      if (d > announceAt[level]) continue;
      final key = s.index * 10 + level;
      if (_spoken.contains(key)) return null;
      if (!arrivalAllowed &&
          level == announceAt.length - 1 &&
          isFinalArrival(s)) {
        return null; // not marked: said once the car is really there
      }
      // Minor steps are only said at the last moment.
      if (s.step.isMinor && level != announceAt.length - 1) {
        for (var l = 0; l <= level; l++) {
          _spoken.add(s.index * 10 + l);
        }
        return null;
      }
      // This level and every farther one are now behind us.
      for (var l = 0; l <= level; l++) {
        _spoken.add(s.index * 10 + l);
      }
      final what = s.step.instruction;
      if (level == announceAt.length - 1) return what; // "Turn left onto X"
      return 'In ${spokenDistance(d)}, ${_lower(what)}';
    }
    return null;
  }

  static String _lower(String s) => s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);

  /// "300 m", "1.2 km" — for the banner.
  /// The metre distance is rounded (to 10 m under 100 m, else 50 m) BEFORE
  /// the km/m choice, so 975–999 m reads "1.0 km", never "1000 m".
  static String shortDistance(double m) {
    final r = _roundMeters(m);
    if (r >= 1000) {
      final km = m / 1000;
      return '${km.toStringAsFixed(_kmTenths(km) >= 100 ? 0 : 1)} km';
    }
    return '$r m';
  }

  /// "300 meters", "1 kilometer" — for the voice.
  static String spokenDistance(double m) {
    final r = _roundMeters(m);
    if (r >= 1000) {
      final km = m / 1000;
      return _kmTenths(km) >= 100
          ? '${km.round()} kilometers'
          : '${km.toStringAsFixed(1)} kilometers';
    }
    return '$r meters';
  }

  static int _roundMeters(double m) =>
      math.max(m < 100 ? (m / 10).round() * 10 : (m / 50).round() * 50, 10);

  /// km in tenths as shown with one decimal (9.96 km → 100, i.e. "10").
  static int _kmTenths(double km) => (km * 10).round();
}
