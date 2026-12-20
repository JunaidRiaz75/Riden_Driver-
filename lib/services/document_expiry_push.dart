import 'package:riden_driver_app/Menu/Document/document_expiry_notice.dart';
import 'package:riden_driver_app/services/lost_item_push.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

/// What the `document_expiring` push does.
///
/// The backend sends it as a driver's document nears (or passes) its expiry:
///
///   `{"type": "document_expiring", "action": "open_documents",
///    "doc": "drivers_license", "days_left": "7"}`   (negative once expired)
///
/// NotificationRouter hands every such payload here from all of its delivery
/// paths (foreground, background tap, cold start, bell tap). The rules:
///
///   * a tap / cold start opens the Documents sheet;
///   * while the app is open it only raises a dismissible notice with an
///     "Open" action;
///   * it NEVER takes over the screen while the driver is busy with a ride
///     (an offer on the table, heading to a pickup, carrying a passenger,
///     rating) — then it is the notice only, with no Open action.
///
/// Everything with a side effect is a static hook, so the routing is tested
/// without a navigator.
class DocumentExpiryPush {
  const DocumentExpiryPush._();

  static const String kind = 'document_expiring';
  static const String actionOpenDocuments = 'open_documents';

  static bool isDocumentExpiringKind(String kind) =>
      kind == DocumentExpiryPush.kind;

  // ───────────────────────── hooks ─────────────────────────

  /// True while the driver is mid-ride — the same definition the lost-item
  /// chat uses (live booking not finished, or HomeScreen on a ride screen).
  static bool Function() isBusy = () => LostItemPush.isBusy();

  /// Registered by HomeScreen, which owns the screen state: opens the
  /// Documents sheet and returns true, or false when it can't (it isn't on
  /// screen, or the driver is on a ride screen). Null while HomeScreen is
  /// not mounted.
  static bool Function()? openDocumentsHook;

  /// Shows a notice.
  static void Function(DocumentExpiryNotice notice) showNotice =
      DocumentExpiryNoticeView.show;

  static DateTime Function() now = DateTime.now;

  // ───────────────────────── dedupe ─────────────────────────

  static final Map<String, DateTime> _seen = {};

  /// Resets the dedupe memory (tests).
  static void resetForTest() => _seen.clear();

  /// True when [key] was already acted on within [window]; records it
  /// otherwise. The same push can arrive twice (`onMessage` and the opened-app
  /// event, or a cold-start replay) — neither should stack notices or open
  /// the sheet twice.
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

  // ───────────────────────── copy ─────────────────────────

  /// "drivers_license" -> "Drivers license". The push carries only the key;
  /// the server-written notification body (which has the proper label) is
  /// preferred whenever the platform hands it over.
  static String documentName(String key) {
    final text = key.replaceAll(RegExp(r'[_-]+'), ' ').trim();
    if (text.isEmpty) return 'document';
    return text[0].toUpperCase() + text.substring(1);
  }

  static String _title(int? days) =>
      (days != null && days < 0) ? 'Document expired' : 'Document reminder';

  static String _message(String key, int? days) {
    final name = key.isEmpty ? 'A document' : 'Your ${documentName(key)}';
    if (days == null) return '$name is expiring soon.';
    if (days < 0) {
      return '$name has expired. Please upload a renewed copy.';
    }
    if (days == 0) return '$name expires today.';
    if (days == 1) return '$name expires in 1 day.';
    return '$name expires in $days days.';
  }

  // ───────────────────────── routing ─────────────────────────

  /// Acts on a `document_expiring` payload. [opened] is true for a tap on the
  /// system notification, a cold start, or a tap in the bell. [title] / [body]
  /// are the notification's own text when there is one. Returns true when the
  /// payload was consumed (the caller must not also show a generic snackbar).
  static bool handle({
    required String kind,
    required Map<String, dynamic> data,
    required bool opened,
    String? messageId,
    String? title,
    String? body,
  }) {
    if (!isDocumentExpiringKind(kind)) return false;

    final key = data['doc']?.toString().trim() ?? '';
    final days = int.tryParse(data['days_left']?.toString().trim() ?? '');
    final action = data['action']?.toString().trim() ?? actionOpenDocuments;
    final canOpenDocuments = action == actionOpenDocuments;
    final shownTitle = (title != null && title.isNotEmpty)
        ? title
        : _title(days);
    final shownMessage = (body != null && body.isNotEmpty)
        ? body
        : _message(key, days);

    if (opened) {
      if (_duplicate('open|$key|$days', _openWindow)) return true;
      if (canOpenDocuments &&
          !isBusy() &&
          (openDocumentsHook?.call() ?? false)) {
        return true;
      }
      // Busy (never take over a ride screen), or nothing to open on: the
      // driver still learns about it, without a way to jump away.
      showNotice(
        DocumentExpiryNotice(
          title: shownTitle,
          message: isBusy()
              ? '$shownMessage You can review it after your ride.'
              : shownMessage,
          sound: RidenSnackbar.playAttentionSound,
        ),
      );
      return true;
    }

    // A push that arrived while the app is open.
    final dedupeKey = (messageId != null && messageId.isNotEmpty)
        ? 'notice|$messageId'
        : 'notice|$key|$days';
    final window = (messageId != null && messageId.isNotEmpty)
        ? _sameMessageWindow
        : _noticeWindow;
    if (_duplicate(dedupeKey, window)) return true;
    final busy = isBusy();
    showNotice(
      DocumentExpiryNotice(
        title: shownTitle,
        message: busy
            ? '$shownMessage You can review it after your ride.'
            : shownMessage,
        onOpen: (canOpenDocuments && !busy) ? requestOpen : null,
        sound: RidenSnackbar.playAttentionSound,
      ),
    );
    return true;
  }

  /// The "Open" action on a notice. Re-checks that the driver is still idle —
  /// a ride may have started since the notice was shown.
  static void requestOpen() {
    if (isBusy()) {
      showNotice(
        const DocumentExpiryNotice(
          title: 'Document reminder',
          message: 'You can review your documents after your ride.',
        ),
      );
      return;
    }
    openDocumentsHook?.call();
  }
}
