import 'dart:convert';

import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/services/offline_action_queue.dart';
import 'package:riden_driver_app/utils/api_error.dart';

/// The answer to one replayed POST.
class ReplayPost {
  const ReplayPost({
    required this.status,
    this.body = '',
    this.networkError = false,
  });

  /// A request that never got an answer (no network, timeout).
  const ReplayPost.network() : status = 0, body = '', networkError = true;

  final int status;
  final String body;
  final bool networkError;

  bool get ok => status == 200 || status == 201;

  /// Worth trying again later rather than giving up on the item.
  bool get transient =>
      networkError || status >= 500 || status == 408 || status == 429;
}

/// Replays saved taps and location posts against the server, deciding for each
/// one whether to send it, skip it (the server is already past that step), or
/// drop it (the ride is over). The HTTP itself is injected, so this is plain
/// logic.
class RideActionReplayer {
  RideActionReplayer({
    required this.readStatus,
    required this.postAction,
    required this.postLocation,
    this.onActionSent,
    this.onPinRequired,
  });

  /// A replayed Start was refused for the pickup PIN: the booking layer stops
  /// saving offline Starts from then on.
  final void Function()? onPinRequired;

  /// The ride's current status, or null when the server answered but the
  /// status could not be read. Throws when there is no network.
  final Future<String?> Function(String rideId) readStatus;
  final Future<ReplayPost> Function(QueuedKind kind, String rideId) postAction;
  final Future<ReplayPost> Function(QueuedItem location) postLocation;

  /// After a tap the server took (its response body): the booking layer shows
  /// the earnings and refreshes the day's total after a replayed completion.
  final void Function(QueuedKind kind, String rideId, String body)?
  onActionSent;

  Future<ReplayOutcome> call(QueuedItem item) async {
    if (item.kind == QueuedKind.location) return _location(item);
    return _action(item);
  }

  Future<ReplayOutcome> _location(QueuedItem item) async {
    final r = await postLocation(item);
    if (r.ok) return ReplayOutcome.sent;
    return r.transient ? ReplayOutcome.retryLater : ReplayOutcome.rejected;
  }

  Future<ReplayOutcome> _action(QueuedItem item) async {
    final skip = await _alreadyThere(item);
    if (skip != null) return skip;

    final r = await postAction(item.kind, item.rideId);
    if (r.ok) {
      onActionSent?.call(item.kind, item.rideId, r.body);
      return ReplayOutcome.sent;
    }
    if (r.transient) return ReplayOutcome.retryLater;
    if (item.kind == QueuedKind.start && _isPinRefusal(r)) {
      onPinRequired?.call();
      return ReplayOutcome.needsDriver;
    }
    // The ride moved while the tap was waiting (a lost race, or an earlier
    // attempt landed): read it again and settle on what the server says.
    final again = await _alreadyThere(item);
    return again ?? ReplayOutcome.rejected;
  }

  /// Null: the server is behind this step, so send it. Otherwise the outcome
  /// that settles the item without sending. Network trouble while reading is
  /// [ReplayOutcome.retryLater].
  Future<ReplayOutcome?> _alreadyThere(QueuedItem item) async {
    final String? status;
    try {
      status = await readStatus(item.rideId);
    } catch (_) {
      return ReplayOutcome.retryLater;
    }
    final rank = rideStatusRank(status);
    if (rank == null) return null; // unreadable: let the POST decide
    if (rank < 0) return ReplayOutcome.rideEnded;
    if (rank >= item.kind.targetRank) return ReplayOutcome.alreadyAdvanced;
    return null;
  }

  bool _isPinRefusal(ReplayPost r) =>
      r.status == 403 &&
      ApiError.fromBody(r.body, '').message.toUpperCase().contains('PIN');

  /// The ride status inside a `GET /driver-rides/{id}/live` body.
  static String? statusFromLiveBody(String body) {
    try {
      final data = json.decode(body);
      if (data is! Map) return null;
      return BookingModel.normalizeLiveRidePayload(data)['status']?.toString();
    } catch (_) {
      return null;
    }
  }
}
