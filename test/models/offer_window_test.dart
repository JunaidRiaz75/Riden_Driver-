// The request card counts down to the server's offer expiry from the
// `ride_offer` socket frame (matching_service.py `_notify_match_offer`).

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/offer_window.dart';

void main() {
  final t0 = DateTime.utc(2026, 10, 8, 12, 0, 0);
  late DateTime now;
  late OfferWindows windows;

  setUp(() {
    now = t0;
    windows = OfferWindows(clock: () => now);
  });

  Map<String, dynamic> frame({Object? expiresAt, Object? timeout = 10}) => {
        'event': 'ride_offer',
        'ride_id': 'r1',
        'offer_expires_at': expiresAt,
        'offer_timeout_seconds': timeout,
      };

  test('no frame: the default 10 s from now', () {
    final w = windows.windowFor('r1');
    expect(w.deadline, t0.add(const Duration(seconds: 10)));
    expect(w.total, OfferWindows.defaultWindow);
    expect(w.secondsLeftAt(t0), 10);
    expect(windows.openWindowFor('r1'), isNull);
  });

  test('offer_timeout_seconds counts from when the frame arrived', () {
    windows.record(frame(timeout: 15));
    now = t0.add(const Duration(seconds: 3));
    final w = windows.windowFor('r1');
    expect(w.deadline, t0.add(const Duration(seconds: 15)));
    expect(w.total, const Duration(seconds: 15));
    expect(w.secondsLeftAt(now), 12);
    expect(w.progressAt(now), closeTo(12 / 15, 1e-9));
  });

  test('an earlier offer_expires_at (Python isoformat, +00:00) wins', () {
    windows.record(frame(
      expiresAt: t0.add(const Duration(seconds: 8)).toIso8601String().replaceAll('Z', '+00:00'),
    ));
    expect(windows.windowFor('r1').deadline, t0.add(const Duration(seconds: 8)));
  });

  test('a bare offer_expires_at is read as UTC', () {
    windows.record(frame(expiresAt: '2026-10-08T12:00:07.250000'));
    expect(windows.windowFor('r1').deadline,
        DateTime.utc(2026, 10, 8, 12, 0, 7, 250));
  });

  test('a later offer_expires_at (phone clock behind) does not stretch it',
      () {
    windows.record(frame(expiresAt: '2026-10-08T12:00:40+00:00'));
    expect(windows.windowFor('r1').deadline, t0.add(const Duration(seconds: 10)));
  });

  test('an offer_expires_at already past (phone clock ahead) is ignored', () {
    windows.record(frame(expiresAt: '2026-10-08T11:59:55+00:00'));
    expect(windows.windowFor('r1').deadline, t0.add(const Duration(seconds: 10)));
  });

  test('only offer_expires_at: the window runs to it', () {
    windows.record(frame(expiresAt: '2026-10-08T12:00:06Z', timeout: null));
    final w = windows.windowFor('r1');
    expect(w.deadline, t0.add(const Duration(seconds: 6)));
    expect(w.total, const Duration(seconds: 6));
  });

  test('frames without expiry fields or ride id are ignored', () {
    windows.record({'event': 'ride_assigned', 'ride_id': 'r1'});
    windows.record({'event': 'ride_offer', 'offer_timeout_seconds': 10});
    expect(windows.openWindowFor('r1'), isNull);
  });

  test('a closed window falls back to the default from now', () {
    windows.record(frame());
    now = t0.add(const Duration(seconds: 11));
    expect(windows.openWindowFor('r1'), isNull);
    final w = windows.windowFor('r1');
    expect(w.deadline, now.add(OfferWindows.defaultWindow));
  });

  test('forget drops it', () {
    windows.record(frame());
    windows.forget('r1');
    expect(windows.openWindowFor('r1'), isNull);
  });

  test('countdown values', () {
    final w = OfferWindow(
      deadline: t0.add(const Duration(seconds: 10)),
      total: const Duration(seconds: 10),
    );
    expect(w.secondsLeftAt(t0.add(const Duration(milliseconds: 9100))), 1);
    expect(w.secondsLeftAt(t0.add(const Duration(seconds: 10))), 0);
    expect(w.remainingAt(t0.add(const Duration(seconds: 12))), Duration.zero);
    expect(w.progressAt(t0.add(const Duration(seconds: 12))), 0);
    expect(w.progressAt(t0), 1);
  });

  test('remembers which rides were offered to this driver past the window', () {
    var now = DateTime.utc(2026, 10, 8, 12);
    final windows = OfferWindows(clock: () => now);
    windows.record({'ride_id': 'r1', 'offer_timeout_seconds': 10});

    now = now.add(const Duration(seconds: 30));
    expect(windows.openWindowFor('r1'), isNull); // the window is over…
    expect(windows.wasOffered('r1'), isTrue); // …but it was a real offer
    expect(windows.wasOffered('open-list-ride'), isFalse);

    windows.forget('r1');
    expect(windows.wasOffered('r1'), isFalse);
  });
}
