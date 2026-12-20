import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/utils/nav_zoom.dart';

void main() {
  test('speed zoom: close when stopped, pulled back when fast, linear between', () {
    final z = NavZoom();
    expect(z.targetForSpeed(0), 18.0);
    expect(z.targetForSpeed(25), closeTo(16.6, 1e-9));
    expect(z.targetForSpeed(40), closeTo(16.6, 1e-9)); // capped
    expect(z.targetForSpeed(12.5), closeTo(17.3, 1e-9));
  });

  test('noisy speed does not make the zoom pulse', () {
    final z = NavZoom();
    // 14 m/s cruise with the car-follower's 0 / 28 flicker around it.
    final zooms = <double>[];
    for (var i = 0; i < 400; i++) {
      zooms.add(z.update(i.isEven ? 0 : 28));
    }
    final settled = zooms.skip(200).toList();
    final range = settled.reduce((a, b) => a > b ? a : b) -
        settled.reduce((a, b) => a < b ? a : b);
    expect(range, lessThan(0.3), reason: 'zoom stays steady (was swinging ~1.4)');
  });

  test('the dead band ignores tiny speed changes', () {
    final z = NavZoom(speedEase: 1); // follow raw speed exactly
    final a = z.update(10);
    final b = z.update(10.4); // 0.4 m/s ≈ 0.02 zoom
    expect(b, a);
    final c = z.update(20); // a real change
    expect(c, lessThan(a));
  });

  test('the driver\'s zoom sticks while speed changes', () {
    final z = NavZoom(speedEase: 1);
    final base = z.update(0); // 18
    z.adoptUserZoom(base + 1.5); // pinched in
    expect(z.update(0), closeTo(base + 1.5, 1e-9));
    expect(z.update(25), closeTo(16.6 + 1.5, 1e-9)); // still 1.5 closer than the speed zoom
  });

  test('zoom is clamped and recenter forgets the driver\'s zoom', () {
    final z = NavZoom(speedEase: 1);
    z.update(0);
    z.adoptUserZoom(40);
    expect(z.update(0), lessThanOrEqualTo(20.0));
    z.adoptUserZoom(-40);
    expect(z.update(0), greaterThanOrEqualTo(12.0));
    z.reset();
    expect(z.update(0), 18.0);
  });
}
