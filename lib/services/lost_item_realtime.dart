import 'package:riden_driver_app/models/lost_item.dart';

/// A live, read-only view of one lost-item thread. Pure Dart so the chat
/// controller can be tested against a fake; the Firebase implementation is in
/// lost_item_firebase.dart.
///
/// Streams may emit errors (permission denied, listener cancelled by the
/// server) — the owner decides whether to retry or fall back to polling.
abstract class LostItemFeed {
  /// Every message in the thread, each once: the existing ones first, then new
  /// ones as they arrive. Unordered across the initial burst — callers sort.
  Stream<LostItemMessage> get messages;

  /// The thread's status ("open" / "resolved") whenever it changes, including
  /// its current value on subscribe.
  Stream<String> get status;

  /// Whether the realtime connection is up. False means messages are not
  /// being delivered and the owner should poll instead.
  Stream<bool> get connected;

  /// Detaches every listener.
  Future<void> close();
}

/// Opens [LostItemFeed]s and owns their authentication.
abstract class LostItemRealtime {
  /// Starts listening to `lost_items/{rideId}`. [forceReauth] discards any
  /// cached sign-in and mints a fresh token first (after a permission error).
  /// Throws [LostItemRealtimeUnavailable] when realtime can't be used — Firebase
  /// not configured, not initialised, or sign-in failed — and the owner should
  /// poll instead.
  Future<LostItemFeed> open(
    String rideId, {
    String? databaseUrl,
    bool forceReauth = false,
  });

  /// Drops the cached sign-in (logout).
  Future<void> signOut();
}

class LostItemRealtimeUnavailable implements Exception {
  final String reason;
  const LostItemRealtimeUnavailable(this.reason);

  @override
  String toString() => 'Realtime unavailable: $reason';
}
