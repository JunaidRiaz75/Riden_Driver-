// Shared fixtures for the scheduled-reservations tests: a fixed clock, a
// contract-shaped ScheduledRow, and an in-memory repository for the screen.

import 'package:riden_driver_app/models/scheduled_row.dart';
import 'package:riden_driver_app/services/scheduled_rides_repository.dart';

/// A fixed "now" for every test (UTC).
final DateTime scheduledNow = DateTime.utc(2026, 11, 12, 18, 0);

Map<String, dynamic> scheduledRowJson({
  String id = 'r1',
  Duration inFuture = const Duration(hours: 5),
  bool airport = false,
  bool mine = false,
  Object? onlineBy,
}) {
  final at = scheduledNow.add(inFuture);
  return {
    'ride_id': id,
    'scheduled_at': at.toIso8601String(),
    'online_by':
        onlineBy ?? at.subtract(const Duration(minutes: 30)).toIso8601String(),
    'pickup': {'area': 'Kitsilano', 'lat': 49.26, 'lng': -123.16},
    'dropoff': {'area': 'YVR Airport', 'lat': 49.19, 'lng': -123.18},
    'estimated_distance_km': 14.26,
    'estimated_duration_min': 23.6,
    'estimated_driver_earning': 31.5,
    'currency': 'CAD',
    'requested_product_name': 'Standard',
    'stop_count': 0,
    'is_airport': airport,
    'reserved_by_me': mine,
  };
}

/// Answers the screen from memory, recording calls.
class FakeScheduledRepo extends ScheduledRidesRepository {
  FakeScheduledRepo({
    this.board = const ScheduledBoard(),
    this.mineRows = const [],
  });

  ScheduledBoard board;
  List<ScheduledRow> mineRows;
  ScheduledResult<ScheduledRelease> releaseResult = const ScheduledResult.ok(
    ScheduledRelease(strike: false),
  );
  ScheduledResult<ScheduledRow?> reserveResult = const ScheduledResult.ok(null);
  final List<String> calls = [];

  @override
  Future<ScheduledResult<ScheduledBoard>> available({DateTime? day}) async {
    calls.add(
      'available ${day == null ? '' : ScheduledRidesRepository.dayParam(day)}',
    );
    return ScheduledResult.ok(board);
  }

  @override
  Future<ScheduledResult<List<ScheduledRow>>> mine() async {
    calls.add('mine');
    return ScheduledResult.ok(mineRows);
  }

  @override
  Future<ScheduledResult<ScheduledRow?>> reserve(
    String rideId, {
    DateTime? pausedUntil,
  }) async {
    calls.add('reserve $rideId');
    return reserveResult;
  }

  @override
  Future<ScheduledResult<ScheduledRelease>> release(String rideId) async {
    calls.add('release $rideId');
    return releaseResult;
  }
}
