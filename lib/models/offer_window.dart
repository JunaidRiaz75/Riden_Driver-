/// How long a ride offer stays open, from the server's `ride_offer` socket
/// frame (`offer_expires_at` + `offer_timeout_seconds`, matching_service.py).
///
/// `GET /driver-rides/available` carries no expiry, so the socket frame is the
/// only source: it is recorded here when it arrives and read when the request
/// card starts its countdown.
class OfferWindow {
  const OfferWindow({required this.deadline, required this.total});

  /// When the offer closes, on this phone's clock.
  final DateTime deadline;

  /// The full length of the window (for the progress bar).
  final Duration total;

  /// Time left at [now]; zero once the window has closed.
  Duration remainingAt(DateTime now) {
    final left = deadline.difference(now);
    return left.isNegative ? Duration.zero : left;
  }

  /// Fraction of the window still left at [now], 0..1.
  double progressAt(DateTime now) {
    if (total.inMilliseconds <= 0) return 0;
    return (remainingAt(now).inMilliseconds / total.inMilliseconds)
        .clamp(0.0, 1.0);
  }

  /// Whole seconds left at [now], rounded up (the pill shows 0:1 until the
  /// last instant, then the card goes).
  int secondsLeftAt(DateTime now) =>
      (remainingAt(now).inMilliseconds / 1000).ceil();
}

/// Offer windows by ride id, recorded from `ride_offer` socket frames.
class OfferWindows {
  OfferWindows({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  /// Used when no frame was received for an offer (socket down, or a ride
  /// from the open list that nobody holds). Matches the backend's
  /// `MatchingService.OFFER_TIMEOUT_SECONDS`.
  static const Duration defaultWindow = Duration(seconds: 10);

  /// Ignore absurd values a bad frame might carry.
  static const Duration _maxWindow = Duration(minutes: 5);

  final DateTime Function() _clock;
  final Map<String, OfferWindow> _byRide = {};

  /// Rides the server offered to THIS driver (a `ride_offer` frame came in),
  /// kept past the window's end — unlike [_byRide], which is pruned once a
  /// deadline passes — so the expiry handler can still tell a targeted offer
  /// (decline it on the server) from a ride on the open list (just hide it).
  final Set<String> _offered = {};

  /// Whether [rideId] was offered to this driver by the server.
  bool wasOffered(String rideId) => _offered.contains(rideId);

  /// Records the window from a `ride_offer` frame. Frames without a ride id
  /// or any expiry field are ignored.
  ///
  /// The frame is pushed the moment the server makes the offer, so
  /// "received + `offer_timeout_seconds`" is the deadline and needs no clock
  /// agreement with the server. `offer_expires_at` (server clock) tightens it
  /// when it is earlier, but only if it is still in the future on this
  /// phone's clock: a phone running fast would otherwise see an offer that
  /// is already over.
  void record(Map<String, dynamic> frame) {
    final rideId = frame['ride_id']?.toString().trim() ?? '';
    if (rideId.isEmpty) return;
    final now = _clock();
    _prune(now);

    final secs = frame['offer_timeout_seconds'];
    final timeout = secs is num && secs > 0
        ? Duration(milliseconds: (secs * 1000).round())
        : null;
    final expiresAt = _parseUtc(frame['offer_expires_at']);
    if (timeout == null && expiresAt == null) return;
    // Only a real offer frame carries a window (not ride_assigned etc.).
    _offered.add(rideId);

    DateTime deadline = now.add(timeout ?? defaultWindow);
    if (expiresAt != null &&
        expiresAt.isAfter(now) &&
        expiresAt.isBefore(deadline)) {
      deadline = expiresAt;
    }
    if (deadline.difference(now) > _maxWindow) deadline = now.add(_maxWindow);

    final total = timeout ?? deadline.difference(now);
    _byRide[rideId] = OfferWindow(
      deadline: deadline,
      total: total > _maxWindow ? _maxWindow : total,
    );
  }

  /// The server's window for [rideId] while it is still open, else null
  /// (the caller then uses [defaultWindow] from now).
  OfferWindow? openWindowFor(String rideId) {
    final w = _byRide[rideId];
    if (w == null) return null;
    if (!w.deadline.isAfter(_clock())) {
      _byRide.remove(rideId);
      return null;
    }
    return w;
  }

  /// The window [rideId]'s card should count down: the server's while still
  /// open, else [defaultWindow] starting now.
  OfferWindow windowFor(String rideId) =>
      openWindowFor(rideId) ??
      OfferWindow(deadline: _clock().add(defaultWindow), total: defaultWindow);

  /// Drops [rideId]'s window (accepted, declined or expired).
  void forget(String rideId) {
    _byRide.remove(rideId);
    _offered.remove(rideId);
  }

  void clear() {
    _byRide.clear();
    _offered.clear();
  }

  void _prune(DateTime now) =>
      _byRide.removeWhere((_, w) => !w.deadline.isAfter(now));

  /// `offer_expires_at` is a Python `isoformat()` of a UTC datetime, which
  /// may or may not carry an offset; a bare value is UTC.
  static DateTime? _parseUtc(Object? v) {
    if (v == null) return null;
    final s = v.toString().trim();
    if (s.isEmpty) return null;
    final hasZone = RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(s);
    return DateTime.tryParse(hasZone ? s : '${s}Z');
  }
}
