import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/offline_action_queue.dart';
import 'package:riden_driver_app/services/ride_action_replayer.dart';

void main() {
  test('a replayed Start refused for the pickup PIN tells the booking layer', () async {
    var told = 0;
    final replayer = RideActionReplayer(
      readStatus: (_) async => 'driver_arrived',
      postAction: (kind, id) async => const ReplayPost(
          status: 403, body: '{"detail":"Pickup PIN required"}'),
      postLocation: (_) async => const ReplayPost(status: 200, body: '{}'),
      onPinRequired: () => told++,
    );
    final out = await replayer(QueuedItem(seq: 1, kind: QueuedKind.start, rideId: 'r1', at: DateTime.now()));
    expect(out, ReplayOutcome.needsDriver);
    expect(told, 1);
  });
}
