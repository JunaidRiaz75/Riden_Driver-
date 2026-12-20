import 'package:get/get.dart';

/// A lost-item chat the driver hasn't opened yet.
class LostItemAlert {
  final String rideId;
  final String caseId;

  /// True when the latest push was a new message rather than the first report.
  final bool hasNewMessage;
  final DateTime receivedAt;

  const LostItemAlert({
    required this.rideId,
    required this.caseId,
    required this.hasNewMessage,
    required this.receivedAt,
  });
}

/// Lost-item chats waiting for the driver. A push that arrives mid-ride must
/// not take over the screen, so it parks here; the home banner offers the
/// chat once the ride is over. Opening the chat, dismissing the banner, or
/// the case closing removes the entry. In memory only — the chat itself is
/// always reachable from the trip in Menu › Activities.
class LostItemInbox {
  LostItemInbox._();

  static final LostItemInbox I = LostItemInbox._();

  /// Newest first, one per ride.
  final RxList<LostItemAlert> alerts = <LostItemAlert>[].obs;

  void add(
    String rideId, {
    String caseId = '',
    bool hasNewMessage = false,
    DateTime? at,
  }) {
    if (rideId.isEmpty) return;
    final previous = alerts.firstWhereOrNull((a) => a.rideId == rideId);
    alerts.removeWhere((a) => a.rideId == rideId);
    alerts.insert(
      0,
      LostItemAlert(
        rideId: rideId,
        caseId: caseId.isNotEmpty ? caseId : (previous?.caseId ?? ''),
        // A first report stays a first report until a message follows it.
        hasNewMessage: hasNewMessage || (previous?.hasNewMessage ?? false),
        receivedAt: at ?? DateTime.now(),
      ),
    );
  }

  void remove(String rideId) => alerts.removeWhere((a) => a.rideId == rideId);

  bool contains(String rideId) => alerts.any((a) => a.rideId == rideId);

  void clear() => alerts.clear();
}
