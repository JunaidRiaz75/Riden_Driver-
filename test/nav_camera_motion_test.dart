// 2026-12-16 owner: camera bearing follows the heading, pitch rises with
// speed to show more road ahead, and every change is eased (no jumps).
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/utils/nav_camera_motion.dart';

void main() {
  group('pitch by speed', () {
    test('flatter in town, leaning toward the horizon at highway speed', () {
      expect(NavCameraMotion.pitchForSpeed(0), NavCameraMotion.slowPitch);
      expect(NavCameraMotion.pitchForSpeed(3), NavCameraMotion.slowPitch);
      expect(NavCameraMotion.pitchForSpeed(25), NavCameraMotion.fastPitch);
      expect(NavCameraMotion.pitchForSpeed(40), NavCameraMotion.fastPitch);
    });

    test('rises steadily with speed, with no jump anywhere', () {
      var last = NavCameraMotion.pitchForSpeed(0);
      for (var v = 0.1; v <= 30; v += 0.1) {
        final p = NavCameraMotion.pitchForSpeed(v);
        expect(p, greaterThanOrEqualTo(last));
        expect(p - last, lessThan(0.25), reason: 'jump at $v m/s');
        last = p;
      }
    });
  });

  test('a steeper view aims further ahead, so the car keeps its place', () {
    expect(NavCameraMotion.lookAheadScale(NavCameraMotion.basePitch),
        closeTo(1, 1e-9));
    expect(NavCameraMotion.lookAheadScale(NavCameraMotion.fastPitch),
        greaterThan(1.3));
    expect(NavCameraMotion.lookAheadScale(NavCameraMotion.slowPitch),
        lessThan(1));
  });

  group('bearing follows the heading', () {
    test('eases toward it the shorter way round', () {
      final b = NavCameraMotion.turnToward(350, 10, 0.1, 0.05);
      expect(b, closeTo(352, 1e-9)); // 20° gap, 10% of it, through north
    });

    test('a sharp corner turns the map steadily, never whipping round', () {
      var b = 0.0;
      var t = 0.0;
      while (((90 - b + 540) % 360) - 180 > 0.5 && t < 10) {
        final next = NavCameraMotion.turnToward(b, 90, 0.12, 0.016);
        expect(next - b,
            lessThanOrEqualTo(NavCameraMotion.maxTurnDegPerSec * 0.016 + 1e-9));
        b = next;
        t += 0.016;
      }
      expect(t, greaterThan(90 / NavCameraMotion.maxTurnDegPerSec - 0.05));
      expect(t, lessThan(4), reason: 'still gets round promptly');
    });
  });
}
