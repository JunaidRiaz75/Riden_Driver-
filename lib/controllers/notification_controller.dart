import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/utils/session_secrets.dart';

import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/lost_item.dart' show parseLostItemTime;
import 'package:riden_driver_app/utils/debug_log.dart';

/// A single entry in the driver's local activity log.
///
/// Everything the driver should be able to look back on — ride requests,
/// accepts, cancellations, passenger messages, going on/off duty — is recorded
/// as one of these and persisted to SharedPreferences. There is no notification
/// backend: this log is built entirely from events the app itself observes.
class AppNotificationModel {
  final String id;
  final String title;
  final String message;

  /// Drives the leading icon on the tile. See `_getIconData` in
  /// `home/notification.dart` for the mapping.
  final String icon;
  final DateTime timestamp;

  /// Optional idempotency key. Several of the event sources are pollers that
  /// re-observe the same state every few seconds, so without this a single ride
  /// request would be logged dozens of times. Persisted, so a restart doesn't
  /// re-log events the driver has already seen.
  final String? dedupeKey;

  /// The push payload the backend attached (ride_id, call_id, type, …). Used
  /// to route a tap through NotificationRouter, exactly as a real push would.
  final Map<String, dynamic> data;

  bool isRead;

  AppNotificationModel({
    required this.id,
    required this.title,
    required this.message,
    required this.icon,
    required this.timestamp,
    this.dedupeKey,
    this.isRead = false,
    this.data = const <String, dynamic>{},
  });

  /// Right-hand timestamp on the tile. Once the log persists across days a bare
  /// clock time is ambiguous, so older entries fall back to day/date.
  String get time {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(timestamp.year, timestamp.month, timestamp.day);
    final diff = today.difference(day).inDays;

    if (diff == 0) return _clock;
    if (diff == 1) return 'Yesterday';
    if (diff < 7) return _weekday;
    return '${timestamp.day} $_month';
  }

  String get _clock {
    var hour = timestamp.hour;
    final period = hour >= 12 ? 'pm' : 'am';
    if (hour == 0) {
      hour = 12;
    } else if (hour > 12) {
      hour -= 12;
    }
    final minute = timestamp.minute.toString().padLeft(2, '0');
    return '$hour:$minute $period';
  }

  String get _weekday =>
      const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][timestamp.weekday - 1];

  String get _month => const [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
      ][timestamp.month - 1];

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'message': message,
        'icon': icon,
        'ts': timestamp.millisecondsSinceEpoch,
        'read': isRead,
        if (dedupeKey != null) 'key': dedupeKey,
      };

  factory AppNotificationModel.fromJson(Map<String, dynamic> json) {
    return AppNotificationModel(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      message: json['message']?.toString() ?? '',
      icon: json['icon']?.toString() ?? 'notification',
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        (json['ts'] as num?)?.toInt() ?? 0,
      ),
      dedupeKey: json['key']?.toString(),
      isRead: json['read'] == true,
    );
  }

  /// Maps the backend's NotificationOut onto the same shape the log uses, so
  /// the sheet renders server and local entries identically.
  factory AppNotificationModel.fromServer(Map<String, dynamic> json) {
    final created = parseLostItemTime(json['created_at']);
    return AppNotificationModel(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      message: json['body']?.toString() ?? '',
      icon: json['type']?.toString() ?? 'notification',
      timestamp: (created ?? DateTime.now()).toLocal(),
      isRead: json['is_read'] == true,
      data: json['data'] is Map
          ? Map<String, dynamic>.from(json['data'] as Map)
          : const <String, dynamic>{},
    );
  }
}

/// Local, offline activity log. Owns the persisted list and the unread count
/// shown on the bell icon.
/// The bell's feed. Server-owned: every entry comes from GET /notifications,
/// and read state is written back to the backend so it is consistent across a
/// driver's devices.
///
/// This replaced a local, SharedPreferences-backed activity log built from
/// events the app observed itself. Notifications are managed centrally now, so
/// nothing is stored on the device and nothing is merged in locally — what the
/// backend returns is what the driver sees.
class NotificationController extends GetxController {
  /// Page size for the feed. The bell is a glance, not an archive.
  static const int pageLimit = 50;

  final RxList<AppNotificationModel> notifications = <AppNotificationModel>[].obs;
  final RxInt unreadCount = 0.obs;

  /// True while a fetch is in flight — the sheet shows a spinner.
  final RxBool isSyncing = false.obs;

  @override
  void onInit() {
    super.onInit();
    syncFromServer();
  }

  Future<String> _authToken() async {
    try {
      return await SessionSecrets.read(SessionSecrets.accessToken);
    } catch (_) {
      return '';
    }
  }

  /// Sign-out: empty the feed and the bell badge so the next driver on this
  /// phone starts with nothing of the previous one's.
  void reset() {
    notifications.clear();
    unreadCount.value = 0;
    isSyncing.value = false;
  }

  /// Replace the feed with the backend's current view of it.
  Future<void> syncFromServer({int limit = pageLimit}) async {
    final token = await _authToken();
    if (token.isEmpty) return; // Not signed in yet.

    isSyncing.value = true;
    try {
      final uri = Uri.parse('${ApiConstants.notificationsEndpoint}?page=1&limit=$limit');
      final res = await http.get(uri, headers: {
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      }).timeout(const Duration(seconds: 12));

      if (res.statusCode != 200) {
        // ignore: avoid_print
        debugLog('[notifications] GET -> ${res.statusCode} ${res.body}');
        return;
      }

      final body = json.decode(res.body);
      final rows = (body is Map ? body['notifications'] as List? : body as List?) ?? const [];
      final fetched = <AppNotificationModel>[];
      for (final row in rows.whereType<Map>()) {
        try {
          fetched.add(AppNotificationModel.fromServer(Map<String, dynamic>.from(row)));
        } catch (_) {
          // One malformed row must not lose the rest of the feed.
        }
      }
      fetched.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      notifications.assignAll(fetched);

      // Prefer the server's own count — it covers unread entries beyond this
      // page, which counting the fetched rows would miss.
      final serverUnread = body is Map ? body['unread_count'] : null;
      unreadCount.value =
          serverUnread is num ? serverUnread.toInt() : _localUnread();
    } catch (e) {
      // Offline or the call failed: keep whatever is already on screen.
      // ignore: avoid_print
      debugLog('[notifications] sync failed: $e');
    } finally {
      isSyncing.value = false;
    }
  }

  int _localUnread() => notifications.where((n) => !n.isRead).length;

  Future<void> _postRead(String url) async {
    final token = await _authToken();
    if (token.isEmpty) return;
    try {
      final res = await http.post(Uri.parse(url), headers: {
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      }).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200 && res.statusCode != 204) {
        // ignore: avoid_print
        debugLog('[notifications] $url -> ${res.statusCode} ${res.body}');
      }
    } catch (e) {
      // ignore: avoid_print
      debugLog('[notifications] read call failed: $e');
    }
  }

  /// Marked on screen first so the badge responds immediately; the server call
  /// follows, and the next sync corrects the display if it failed.
  ///
  /// The badge is the server's unread_count, which covers rows beyond the
  /// loaded page — so a page that is all read does not mean nothing is
  /// left to clear.
  void markAllAsRead() {
    if (unreadCount.value <= 0 && notifications.every((n) => n.isRead)) return;
    for (final n in notifications) {
      n.isRead = true;
    }
    notifications.refresh();
    unreadCount.value = 0;
    _postRead(ApiConstants.markAllNotificationsReadEndpoint);
  }

  void markAsRead(String id) {
    for (final n in notifications) {
      if (n.id == id && !n.isRead) {
        n.isRead = true;
        notifications.refresh();
        // One fewer than the server's count (which includes off-page rows);
        // recounting the page would drop those.
        unreadCount.value = unreadCount.value > 0 ? unreadCount.value - 1 : 0;
        _postRead(ApiConstants.markNotificationReadEndpoint(n.id));
        return;
      }
    }
  }
}

/// Former entry point for the on-device activity log.
///
/// The bell is server-owned now: notifications are created by the backend and
/// fetched through GET /notifications, so recording events on the device would
/// put entries in front of the driver that no other device or admin can see.
/// These calls are therefore no-ops.
///
/// The call sites are deliberately left in place. They mark exactly which
/// events used to reach the driver — ride requests, accepts, cancellations,
/// passenger messages, on/off duty — and so name the pushes the backend needs
/// to emit for the bell to cover the same ground. Delete them once it does.
class AppNotify {
  const AppNotify._();

  /// Tests: sees every log call (title, message, type, dedupeKey).
  @visibleForTesting
  static void Function(String title, String message, String type, String? key)?
  debugSink;

  static void log(
    String title,
    String message, {
    String type = 'notification',
    String? dedupeKey,
  }) {
    debugSink?.call(title, message, type, dedupeKey);
    // Otherwise intentionally does nothing — see the class doc.
  }

  static void rideRequest(String rideId, String message) => log(
        'New Ride Request',
        message,
        type: 'ride_request',
        dedupeKey: 'ride_request_$rideId',
      );

  static void rideAccepted(String rideId, String message) => log(
        'Ride Accepted',
        message,
        type: 'ride_accepted',
        dedupeKey: 'ride_accepted_$rideId',
      );

  static void rideCancelled(
    String rideId,
    String message, {
    String title = 'Ride Cancelled',
  }) =>
      log(
        title,
        message,
        type: 'ride_cancelled',
        dedupeKey: 'ride_cancelled_$rideId',
      );

  static void rideStatus(String rideId, String status, String message) => log(
        'Ride ${status[0].toUpperCase()}${status.substring(1)}',
        message,
        type: status == 'completed' ? 'ride_completed' : 'ride_status',
        dedupeKey: 'ride_${status}_$rideId',
      );

  static void message(String from, String text) => log(
        'New Message',
        text.isEmpty ? 'New message from $from' : '$from: $text',
        type: 'message',
      );

  static void duty(bool online) => log(
        online ? 'You are Online' : 'You are Offline',
        online
            ? 'You are now visible to passengers and can receive ride requests.'
            : 'You have stopped receiving ride requests.',
        type: online ? 'online' : 'offline',
      );
}
