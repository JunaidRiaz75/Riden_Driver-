import 'package:flutter/foundation.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

/// Pushes (and frames) about the driver's own trip-issue reports:
/// `trip_issue_resolved` when Riden reviewed one, `trip_issue_updated` when
/// its status changed. An open "My reports" list refreshes; a resolved report
/// gets a short notice, and a tap opens the list. Logs ids only.
class TripIssuePush {
  const TripIssuePush._();

  static bool isKind(String kind) =>
      kind == 'trip_issue_resolved' || kind == 'trip_issue_updated';

  /// Bumped on every report update; "My reports" listens and re-reads.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  /// Opens the "My reports" list. Registered by HomeScreen while it is on
  /// screen; null otherwise.
  static void Function()? openMyReports;

  /// Shows the notice. Tests swap it.
  @visibleForTesting
  static void Function(String title, String message) notice = _snackbar;

  static void _snackbar(String title, String message) {
    RidenSnackbar.success(title: title, message: message, playFeedback: false);
    RidenSnackbar.playStatusChangeSound();
  }

  static final Map<String, DateTime> _seen = {};

  /// Returns true when [data] was one of these. [opened] is a tap on the
  /// notification (or a cold start from it). [body] is the push's own text.
  static bool handle(
    Map<String, dynamic> data, {
    required bool opened,
    String? body,
  }) {
    final kind = (data['type'] ?? data['event'] ?? '').toString().trim();
    if (!isKind(kind)) return false;
    final id = (data['issue_id'] ?? data['id'] ?? '').toString();
    final status =
        (data['status'] ?? (kind == 'trip_issue_resolved' ? 'resolved' : ''))
            .toString();
    debugPrint(
      '[trip-issue] $kind ${id.isEmpty ? '?' : id} '
      '${opened ? '(opened)' : ''}',
    );
    changes.value++;
    if (opened) {
      openMyReports?.call();
      return true;
    }
    if (status != 'resolved') return true;
    // A push and a frame for the same resolution: one notice.
    final now = DateTime.now();
    _seen.removeWhere(
      (_, at) => now.difference(at) > const Duration(minutes: 2),
    );
    final key = '$id|$status';
    if (id.isNotEmpty && _seen.containsKey(key)) return true;
    _seen[key] = now;
    final message =
        (data['message'] ?? data['resolution_message'] ?? body ?? '')
            .toString()
            .trim();
    try {
      notice(
        'Your report was reviewed',
        message.isNotEmpty ? message : 'See Menu › Support › My reports.',
      );
    } catch (_) {}
    return true;
  }

  @visibleForTesting
  static void resetForTests() {
    _seen.clear();
    openMyReports = null;
    notice = _snackbar;
  }
}
