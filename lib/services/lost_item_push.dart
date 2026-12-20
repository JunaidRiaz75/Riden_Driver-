import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/screens/lost_item/lost_item_chat_controller.dart';
import 'package:riden_driver_app/screens/lost_item/lost_item_chat_screen.dart';
import 'package:riden_driver_app/screens/lost_item/lost_item_notice.dart';
import 'package:riden_driver_app/services/lost_item_inbox.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

/// What the three lost-item pushes do.
///
///   LOST_ITEM           a passenger may have left something in the car
///   LOST_ITEM_MESSAGE   the passenger wrote in the chat
///   LOST_ITEM_RESOLVED  the case was closed
///
/// NotificationRouter hands every lost-item payload here from all of its
/// delivery paths (foreground, background tap, cold start, bell tap).
///
/// The one hard rule: a lost-item chat NEVER takes over the screen while the
/// driver is busy with a ride (an offer on the table, heading to a pickup,
/// carrying a passenger, rating). Then the push only raises a dismissible
/// notice and parks the chat in [LostItemInbox], and the home banner offers
/// it once the ride is over.
///
/// Everything with a side effect is a static hook, so the routing is tested
/// without a navigator.
class LostItemPush {
  const LostItemPush._();

  static const String kindNew = 'LOST_ITEM';
  static const String kindMessage = 'LOST_ITEM_MESSAGE';
  static const String kindResolved = 'LOST_ITEM_RESOLVED';

  static bool isLostItemKind(String kind) =>
      kind == kindNew || kind == kindMessage || kind == kindResolved;

  // ───────────────────────── hooks ─────────────────────────

  /// True while the driver is mid-ride. Defaults to "the booking controller
  /// holds a ride that isn't finished", plus whatever [homeBusy] adds.
  static bool Function() isBusy = _defaultBusy;

  /// Registered by HomeScreen: true while its state machine is on a ride
  /// screen (including the post-ride review/rating, which has no live booking).
  static bool Function()? homeBusy;

  /// Opens the chat screen for a ride (full-screen route).
  static void Function(String rideId) openChat = _defaultOpenChat;

  /// Shows a notice.
  static void Function(LostItemNotice notice) showNotice =
      LostItemNoticeView.show;

  static DateTime Function() now = DateTime.now;

  static bool _defaultBusy() {
    try {
      if (Get.isRegistered<BookingController>()) {
        final b = Get.find<BookingController>().currentBooking;
        if (b != null && !b.isFinished) return true;
      }
    } catch (_) {}
    return homeBusy?.call() ?? false;
  }

  static void _defaultOpenChat(String rideId) {
    Get.to(() => LostItemChatScreen(rideId: rideId));
  }

  // ───────────────────────── dedupe ─────────────────────────

  static final Map<String, DateTime> _seen = {};

  /// Resets the dedupe memory (tests).
  static void resetForTest() => _seen.clear();

  /// True when [key] was already acted on within [window]; records it
  /// otherwise. The same push can arrive twice (both `onMessage` and the
  /// opened-app event, or a cold start replay), and a chatty passenger sends
  /// bursts — neither should stack notices or push the screen twice.
  static bool _duplicate(String key, Duration window) {
    final t = now();
    _seen.removeWhere(
      (_, at) => t.difference(at) > const Duration(minutes: 15),
    );
    final previous = _seen[key];
    if (previous != null && t.difference(previous) < window) return true;
    _seen[key] = t;
    return false;
  }

  static const Duration _openWindow = Duration(seconds: 4);
  static const Duration _noticeWindow = Duration(seconds: 15);
  static const Duration _sameMessageWindow = Duration(minutes: 10);

  // ───────────────────────── routing ─────────────────────────

  /// Acts on a lost-item payload. [opened] is true for a tap on the system
  /// notification, a cold start, or a tap in the bell. [messageId] is the FCM
  /// message id, when there is one. Returns true when the payload was
  /// consumed (the caller must not also show a generic snackbar); false when
  /// it names no ride, so there is nothing to do.
  static bool handle({
    required String kind,
    required Map<String, dynamic> data,
    required bool opened,
    String? messageId,
  }) {
    if (!isLostItemKind(kind)) return false;
    final rideId = data['ride_id']?.toString().trim() ?? '';
    if (rideId.isEmpty) return false;
    final caseId = data['case_id']?.toString().trim() ?? '';

    switch (kind) {
      case kindResolved:
        return _resolved(rideId, opened: opened);
      case kindMessage:
        return _message(rideId, caseId, opened: opened, messageId: messageId);
      default:
        return _reported(rideId, caseId, opened: opened, messageId: messageId);
    }
  }

  static bool _reported(
    String rideId,
    String caseId, {
    required bool opened,
    String? messageId,
  }) {
    final onScreen = LostItemChatController.openFor(rideId);
    if (onScreen != null) {
      onScreen.onPush(kindNew);
      return true;
    }
    LostItemInbox.I.add(rideId, caseId: caseId, at: now());
    if (opened) return _openIfIdle(rideId, caseId);
    return _notify(
      rideId,
      caseId,
      kind: kindNew,
      messageId: messageId,
      title: 'Lost item reported',
      message: 'A passenger may have left something in your vehicle.',
    );
  }

  static bool _message(
    String rideId,
    String caseId, {
    required bool opened,
    String? messageId,
  }) {
    final onScreen = LostItemChatController.openFor(rideId);
    if (onScreen != null) {
      // The chat is on screen: its listener shows the message; this just
      // makes sure it is current. No notice, no navigation.
      onScreen.onPush(kindMessage);
      return true;
    }
    LostItemInbox.I.add(rideId, caseId: caseId, hasNewMessage: true, at: now());
    if (opened) return _openIfIdle(rideId, caseId);
    return _notify(
      rideId,
      caseId,
      kind: kindMessage,
      messageId: messageId,
      title: 'New message about a lost item',
      message: 'The passenger replied in your lost-item chat.',
    );
  }

  static bool _resolved(String rideId, {required bool opened}) {
    final onScreen = LostItemChatController.openFor(rideId);
    LostItemInbox.I.remove(rideId);
    if (onScreen != null) {
      onScreen.onPush(kindResolved);
      return true;
    }
    if (opened) return _openIfIdle(rideId, '');
    // Nothing is open and nothing needs doing; a quiet note, never mid-ride.
    if (!isBusy() &&
        !_duplicate('$kindResolved|$rideId|notice', _noticeWindow)) {
      showNotice(
        _notice(
          rideId,
          'Lost item case closed',
          'This lost-item chat has been marked resolved.',
          canOpen: false,
        ),
      );
    }
    return true;
  }

  /// The driver tapped through (system notification, cold start, bell):
  /// open the chat, unless a ride is in progress.
  static bool _openIfIdle(String rideId, String caseId) {
    if (_duplicate('open|$rideId', _openWindow)) return true;
    if (isBusy()) {
      showNotice(_busyNotice(rideId));
      return true;
    }
    LostItemInbox.I.remove(rideId);
    openChat(rideId);
    return true;
  }

  /// A push that arrived while the app is open.
  static bool _notify(
    String rideId,
    String caseId, {
    required String kind,
    required String title,
    required String message,
    String? messageId,
  }) {
    final key = (messageId != null && messageId.isNotEmpty)
        ? 'notice|$messageId'
        : 'notice|$kind|$rideId|$caseId';
    final window = (messageId != null && messageId.isNotEmpty)
        ? _sameMessageWindow
        : _noticeWindow;
    if (_duplicate(key, window)) return true;
    final busy = isBusy();
    showNotice(
      _notice(
        rideId,
        title,
        busy ? '$message You can open it after your ride.' : message,
        canOpen: !busy,
        // A report or a reply both need the driver's action (check the
        // vehicle, reply) — distinct from the "case closed" notice below.
        sound: RidenSnackbar.playAttentionSound,
      ),
    );
    return true;
  }

  static LostItemNotice _busyNotice(String rideId) => _notice(
    rideId,
    'Lost item chat',
    'A passenger asked about a lost item. '
        'You can open the chat after your ride.',
    canOpen: false,
  );

  static LostItemNotice _notice(
    String rideId,
    String title,
    String message, {
    required bool canOpen,
    Future<void> Function()? sound,
  }) => LostItemNotice(
    title: title,
    message: message,
    rideId: rideId,
    onOpen: canOpen ? () => requestOpen(rideId) : null,
    sound: sound ?? RidenSnackbar.playSound,
  );

  /// The "Open" action on a notice or the home banner. Re-checks that the
  /// driver is still idle — a ride may have started since it was shown.
  static void requestOpen(String rideId) {
    if (LostItemChatController.openFor(rideId) != null) return;
    if (isBusy()) {
      showNotice(_busyNotice(rideId));
      return;
    }
    LostItemInbox.I.remove(rideId);
    openChat(rideId);
  }
}
