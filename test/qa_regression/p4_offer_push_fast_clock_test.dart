// P4-03: a fresh ride_offer push is dropped as "already expired" when the
// phone's clock runs >10 s fast, although OfferWindows deliberately avoids
// trusting server-vs-device clock agreement.
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/ride_offer_inbox.dart';

void main() {
  test('fresh offer push (server: 10 s left) on a phone 15 s fast is acted on', () {
    final server = DateTime.utc(2026, 10, 10, 12);
    final phone = server.add(const Duration(seconds: 15));
    final inbox = RideOfferInbox(clock: () => phone);
    var refreshed = 0;
    inbox.recordHook = (_) {};
    inbox.refreshHook = () => refreshed++;
    final push = <String, dynamic>{
      'type': 'ride_offer',
      'ride_id': 'r1',
      'offer_expires_at': server.add(const Duration(seconds: 10)).toIso8601String(),
      'offer_timeout_seconds': '10',
    };
    inbox.receive(push, source: OfferSignal.push);
    expect(refreshed, 1, reason: 'push was dropped as expired by device clock');
  });
}
