/// How a ride ended, from the driver's point of view.
///
/// The passenger has two different ways to end a ride, and they set different
/// statuses on the backend:
///
///   * `POST /rides/{id}/cancel`     -> status 'cancelled'
///   * `POST /rides/{id}/end-early`  -> status 'ended_early'
///     ("End Ride Early Passenger", with `early_end_role` naming who did it)
///
/// The driver app only ever checked for 'cancelled'. A passenger ending a ride
/// that was already under way therefore produced no sound, no alert and no
/// notification — the ride simply went dead on the driver's screen.
///
/// A cancelled ride also says WHO cancelled it: RideResponse.cancelled_by and
/// the `ride_cancelled` socket frame carry "passenger" | "driver" | "system",
/// plus `no_show` (a passenger no-show, closed as cancelled_by "system") and,
/// on the frame, a `reason` ("stale" for the stale-ride sweep, "no_show").
/// Older servers send neither field; a bare 'cancelled' then reads as the
/// passenger's, exactly as before.
///
/// Staff actions from the admin console arrive as cancelled_by "admin": a
/// plain staff cancel, or (frame `reason` "reassigned") support moving the
/// trip to another driver. Either way it is never worded as the passenger's.
class RideEnding {
  final String title;
  final String message;

  const RideEnding({required this.title, required this.message});

  static const passengerCancelled = RideEnding(
    title: 'Ride Cancelled',
    message: 'The passenger cancelled this ride.',
  );

  static const noShow = RideEnding(
    title: 'Marked as no-show',
    message: 'This ride was closed as a passenger no-show.',
  );

  static const cancelledByRiden = RideEnding(
    title: 'Ride Cancelled',
    message: 'Ride cancelled by Riden.',
  );

  static const staleCancelledByRiden = RideEnding(
    title: 'Ride Cancelled',
    message: 'Ride cancelled by Riden: it was no longer active.',
  );

  /// Staff cancelled the ride from the admin console.
  static const cancelledBySupport = RideEnding(
    title: 'Ride Cancelled',
    message: 'Riden support cancelled this ride.',
  );

  /// Support moved the trip to another driver.
  static const reassignedBySupport = RideEnding(
    title: 'Trip Reassigned',
    message:
        "Support reassigned this trip to another driver. You're free to take new rides.",
  );

  static const cancelledByDriver = RideEnding(
    title: 'Ride Cancelled',
    message: 'You cancelled this ride.',
  );

  /// What the driver sees after reporting a no-show themselves.
  static const noShowRecorded = RideEnding(
    title: 'No-show recorded',
    message: "The ride is closed. You're back online for new requests.",
  );

  static String _docReason(Map<dynamic, dynamic> ride) =>
      (ride['cancellation_reason'] ?? ride['reason'] ?? '')
          .toString()
          .trim()
          .toLowerCase();

  static bool _truthy(dynamic v) =>
      v == true || v?.toString().toLowerCase() == 'true';

  /// A 'cancelled' ride, worded by who cancelled it.
  static RideEnding cancelled({
    String? cancelledBy,
    bool noShow = false,
    String? reason,
  }) {
    final by = (cancelledBy ?? '').trim().toLowerCase();
    final why = (reason ?? '').trim().toLowerCase();
    if (noShow || why == 'no_show') return RideEnding.noShow;
    // Only staff reassign a trip; trust the reason even without "admin".
    if (why == 'reassigned') return RideEnding.reassignedBySupport;
    switch (by) {
      case 'system':
        return why == 'stale'
            ? RideEnding.staleCancelledByRiden
            : RideEnding.cancelledByRiden;
      case 'admin':
      case 'staff':
      case 'support':
        return RideEnding.cancelledBySupport;
      case 'driver':
        return RideEnding.cancelledByDriver;
      default:
        // "passenger", or an older server that doesn't say.
        return RideEnding.passengerCancelled;
    }
  }

  /// The `ride_cancelled` socket frame:
  /// `{event, ride_id, status: "cancelled", cancelled_by, no_show, reason}`.
  static RideEnding fromCancelledFrame(Map<dynamic, dynamic> frame) =>
      cancelled(
        cancelledBy: frame['cancelled_by']?.toString(),
        noShow: _truthy(frame['no_show']),
        reason: frame['reason']?.toString(),
      );

  /// Returns null while the ride is still live, or when the DRIVER ended it
  /// early.
  static RideEnding? detect(Map<dynamic, dynamic> ride) {
    final status = ride['status']?.toString() ?? '';
    final role = (ride['early_end_role']?.toString() ?? '').toLowerCase();

    if (status == 'cancelled') {
      return cancelled(
        cancelledBy: ride['cancelled_by']?.toString(),
        noShow: _truthy(ride['no_show']),
        // Only "reassigned" is taken from the doc: its free-text reason
        // (a rider's pick from a list) must not change any other wording.
        // When the doc doesn't say, a reassign reads as the staff cancel.
        reason: _docReason(ride) == 'reassigned' ? 'reassigned' : null,
      );
    }
    // Legacy status a few code paths still look for; today's server closes a
    // no-show as 'cancelled' + no_show.
    if (status == 'no_show') return RideEnding.noShow;

    final endedEarly = status == 'ended_early' || ride['ended_early'] == true;
    // A driver ending their own ride also lands here. That path already stops
    // the watcher, but the role check makes sure we never tell drivers the
    // passenger ended a ride they ended themselves.
    if (endedEarly && !role.contains('driver')) {
      final reason = ride['early_end_reason']?.toString().trim() ?? '';
      return RideEnding(
        title: 'Ride Ended',
        message: reason.isEmpty
            ? 'The passenger ended this ride early.'
            : 'The passenger ended this ride early: $reason',
      );
    }

    return null;
  }
}
