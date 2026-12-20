import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/services/route_traffic.dart';
import 'package:riden_driver_app/utils/route_gradient.dart';

String _encode(List<LatLng> pts) {
  final sb = StringBuffer();
  var pLat = 0, pLng = 0;
  void put(int v) {
    var n = v < 0 ? ~(v << 1) : (v << 1);
    while (n >= 0x20) {
      sb.writeCharCode((0x20 | (n & 0x1f)) + 63);
      n >>= 5;
    }
    sb.writeCharCode(n + 63);
  }

  for (final p in pts) {
    final la = (p.latitude * 1e5).round(), lo = (p.longitude * 1e5).round();
    put(la - pLat);
    put(lo - pLng);
    pLat = la;
    pLng = lo;
  }
  return sb.toString();
}

// A straight east-west road, ~100 m per step at 49.2N.
List<LatLng> _road(int n) =>
    [for (var i = 0; i < n; i++) LatLng(49.2, -123.1 + i * 0.0014)];

void main() {
  test('decodes the reference polyline from Google docs', () {
    final pts = RouteTraffic.decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@');
    expect(pts.length, 3);
    expect(pts[0].latitude, closeTo(38.5, 1e-5));
    expect(pts[0].longitude, closeTo(-120.2, 1e-5));
    expect(pts[2].latitude, closeTo(43.252, 1e-5));
    expect(pts[2].longitude, closeTo(-126.453, 1e-5));
  });

  RouteTraffic make(List<LatLng> g) => RouteTraffic.fromJson({
        'traffic_aware': true,
        'polyline': _encode(g),
        'delay_min': 4,
        'intervals': [
          {'start_polyline_point_index': 2, 'end_polyline_point_index': 5, 'traffic': 'SLOW'},
          {'start_polyline_point_index': 5, 'end_polyline_point_index': 7, 'traffic': 'TRAFFIC_JAM'},
        ],
      })!;

  test('maps intervals onto a different set of points on the same road', () {
    final g = _road(10);
    final t = make(g);
    expect(t.hasCongestion, isTrue);
    // Our route: same road, vertices at different places (every other half).
    final ours = [for (var i = 0; i < 19; i++) LatLng(49.2, -123.1 + i * 0.0007)];
    final lv = t.levelsFor(ours);
    expect(lv.length, ours.length - 1);
    // segment at x=0.0007*i, midpoint (i+0.5)*0.0007 = (i+.5)/2 google steps
    expect(lv.first, TrafficLevel.normal);
    expect(lv[5], TrafficLevel.slow); // mid ≈ 1.75 g-steps... check ranges below
  });

  test('segments away from the traffic route stay normal', () {
    final t = make(_road(10));
    final far = [for (var i = 0; i < 10; i++) LatLng(49.21, -123.1 + i * 0.0014)];
    expect(t.levelsFor(far).every((l) => l == TrafficLevel.normal), isTrue);
  });

  test('not traffic-aware / no polyline yields nothing', () {
    expect(RouteTraffic.fromJson({'traffic_aware': false, 'polyline': 'abc'}), isNull);
    expect(RouteTraffic.fromJson({'traffic_aware': true}), isNull);
  });

  test('runs never span two levels and cover the whole line', () {
    final pts = _road(40);
    final levels = [
      for (var i = 0; i < 39; i++)
        i < 10
            ? TrafficLevel.normal
            : i < 20
                ? TrafficLevel.slow
                : i < 25
                    ? TrafficLevel.jam
                    : TrafficLevel.normal
    ];
    final runs = RouteGradient.runs(pts, levels: levels);
    expect(runs.first.points.first, pts.first);
    expect(runs.last.points.last, pts.last);
    for (var i = 1; i < runs.length; i++) {
      expect(runs[i].points.first, runs[i - 1].points.last);
    }
    expect(runs.any((r) => r.level == TrafficLevel.slow), isTrue);
    expect(runs.any((r) => r.level == TrafficLevel.jam), isTrue);
    // every segment in a run has the run's level
    for (final r in runs) {
      for (var k = 0; k < r.points.length - 1; k++) {
        final idx = pts.indexOf(r.points[k]);
        expect(levels[idx], r.level);
      }
    }
  });

  test('build colours slow amber and jam red', () {
    final pts = _road(40);
    final levels = List<TrafficLevel>.filled(39, TrafficLevel.normal);
    for (var i = 10; i < 20; i++) {
      levels[i] = TrafficLevel.slow;
    }
    for (var i = 20; i < 30; i++) {
      levels[i] = TrafficLevel.jam;
    }
    final set = RouteGradient.build('t', pts, traffic: levels);
    final colors = set.map((p) => p.color).toSet();
    expect(colors.contains(RouteGradient.slowColor), isTrue);
    expect(colors.contains(RouteGradient.jamColor), isTrue);
  });
}
