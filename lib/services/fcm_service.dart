import 'dart:convert';
import 'dart:io' show Platform;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart'
    show debugPrint, kDebugMode, visibleForTesting;
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/notification_controller.dart';
import 'package:riden_driver_app/services/driver_activation_push.dart';
import 'package:riden_driver_app/services/notification_router.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/session_secrets.dart';

/// Debug builds only: push payloads carry passenger, chat and SOS details
/// that must never reach a release build's device log.
void _log(String message) {
  if (kDebugMode) debugPrint(message);
}

/// The push's routing type (no content) for diagnostics.
String _type(RemoteMessage m) => (m.data['type'] ?? '').toString();

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await FCMService.handleBackgroundMessage(message);
}

class FCMService {
  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  static bool _localNotificationsInitialized = false;

  static const _attentionChannelId = 'riden_attention_channel_v1';
  static const _attentionChannel = AndroidNotificationChannel(
    _attentionChannelId,
    'Riden Attention Needed',
    description: 'Documents and other action-required alerts',
    importance: Importance.high,
    playSound: true,
    sound: RawResourceAndroidNotificationSound('riden_soft_alert'),
    enableVibration: true,
  );

  @visibleForTesting
  static Future<void> Function(String title, String body)
  showDocumentRejectionNotification = _showDocumentRejectionNotification;

  @visibleForTesting
  static bool shouldShowDocumentRejectionNotification(RemoteMessage message) {
    if (message.notification != null) return false;
    final kind = DriverActivationPush.kindOf(
      message.data,
      NotificationRouter.kindOf(message.data),
    );
    return kind == DriverActivationPush.documentRejected;
  }

  @visibleForTesting
  static Future<void> handleBackgroundMessage(RemoteMessage message) async {
    WidgetsFlutterBinding.ensureInitialized();
    _log('Handling a background message: ${message.messageId}');
    if (!shouldShowDocumentRejectionNotification(message)) return;

    final copy = DriverActivationPush.notificationCopy(
      DriverActivationPush.documentRejected,
      message.data,
      title: message.data['title']?.toString(),
      body: message.data['body']?.toString(),
    );
    try {
      await showDocumentRejectionNotification(copy.title, copy.message);
    } catch (e) {
      _log('Could not show document rejection notification: $e');
    }
  }

  static Future<void> _showDocumentRejectionNotification(
    String title,
    String body,
  ) async {
    await _initializeLocalNotifications();
    await _localNotifications.show(
      id: DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _attentionChannelId,
          'Riden Attention Needed',
          channelDescription: 'Documents and other action-required alerts',
          importance: Importance.high,
          priority: Priority.high,
          playSound: true,
          sound: RawResourceAndroidNotificationSound('riden_soft_alert'),
          enableVibration: true,
        ),
        iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
      ),
    );
  }

  static Future<void> _initializeLocalNotifications() async {
    if (_localNotificationsInitialized) return;
    if (!Platform.isAndroid && !Platform.isIOS) return;
    await _localNotifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_riden'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    if (Platform.isAndroid) {
      await _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(_attentionChannel);
    }
    _localNotificationsInitialized = true;
  }

  static Future<void> captureLaunchMessage() async {
    try {
      // Capture the cold-start tap before the first route can be shown.
      final initial = await _messaging.getInitialMessage();
      if (initial == null) return;
      _log(
        '[notif-router] cold start from push: ${initial.messageId} '
        'type=${_type(initial)}',
      );
      NotificationRouter.holdLaunchMessage(initial);
    } catch (e) {
      _log('Could not capture launch notification: $e');
    }
  }

  static Future<void> initialize() async {
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
    try {
      await _initializeLocalNotifications();
    } catch (e) {
      _log('Local notification initialization failed: $e');
    }
    _messaging.onTokenRefresh.listen(_sendToken);
    FirebaseMessaging.onMessage.listen(onForegroundMessage);
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      _log('onMessageOpenedApp: ${message.messageId} type=${_type(message)}');
      NotificationRouter.handle(message, opened: true);
    });

    // Request permission
    NotificationSettings settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    _log('User granted permission: ${settings.authorizationStatus}');

    // Without this, a push that arrives while the app is OPEN shows no system
    // banner on iOS — it is delivered silently to onMessage only. The driver
    // would see nothing unless they happened to be looking at the screen.
    await _messaging.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      // Foreground alerts play their app-selected asset through
      // RidenSnackbar. Let iOS present the banner, but don't also play its
      // default notification tone over the custom sound.
      sound: false,
    );

    // Register this device's token with the backend (covers returning users
    // who are already logged in) and keep it fresh on rotation.
    await registerToken();
  }

  /// A push that arrives while the app is open.
  @visibleForTesting
  static void onForegroundMessage(RemoteMessage message) {
    _log('Foreground push: ${message.messageId} type=${_type(message)}');

    // Incoming call takes priority — show the ringing screen.
    if (NotificationRouter.handle(message)) {
      // A push the router handled (a tip, a call, an SOS…) still created a
      // row in the bell's feed. This early return used to skip the refresh
      // below, so the row only appeared on the next poll.
      _syncBell();
      return;
    }

    if (message.notification != null) {
      final title = message.notification?.title ?? 'New Notification';
      final body = _driverMessage(message.notification?.body ?? '');

      // The bell's feed is server-owned, so a push means the backend has a
      // new row for us — refetch rather than inserting a local copy, which
      // would show an entry with no id and no read state.
      _syncBell();

      // Show in-app notification
      RidenSnackbar.success(title: title, message: body, playFeedback: false);
      RidenSnackbar.playStatusChangeSound();
    }
  }

  static void _syncBell() {
    try {
      Get.find<NotificationController>().syncFromServer();
    } catch (e) {
      _log('Could not refresh notifications: $e');
    }
  }

  /// Ride-request pushes must use driver language. The system notification
  /// shown while the app is backgrounded is created by the backend, but this
  /// keeps the foreground in-app message correct for older payloads.
  static String _driverMessage(String body) {
    final normalized = body.toLowerCase();
    if (normalized.contains('ride request has been sent') ||
        normalized.contains('looking for a driver')) {
      return 'A new ride request is available nearby.';
    }
    return body;
  }

  /// Fetch the current FCM token and register it with the backend.
  /// Safe to call multiple times (e.g. after login).
  static Future<void> registerToken() async {
    try {
      final token = await (tokenReader?.call() ?? _messaging.getToken())
          .timeout(const Duration(seconds: 5));
      if (token != null && token.isNotEmpty) await _sendToken(token);
    } catch (e) {
      _log('FCM getToken failed: $e');
    }
  }

  /// Test seams: Firebase is not initialised in unit tests.
  @visibleForTesting
  static Future<String?> Function()? tokenReader;
  @visibleForTesting
  static Future<void> Function()? tokenDeleter;

  /// Logout, step 1 — while the session is still valid: have the backend stop
  /// pushing this account (lost-item chat, SOS alerts, ride offers) to this
  /// phone. Best effort: never throws, bounded in time, so it can neither fail
  /// nor hold up the logout. An already-expired session simply gets a 401;
  /// [deleteLocalToken] still makes the old token undeliverable.
  static Future<void> unregisterFromBackend({
    required String accessToken,
  }) async {
    if (accessToken.isEmpty) return;
    try {
      final token = await (tokenReader?.call() ?? _messaging.getToken())
          .timeout(const Duration(seconds: 2));
      if (token == null || token.isEmpty) return;
      final res = await http
          .post(
            Uri.parse(ApiConstants.fcmUnregisterEndpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $accessToken',
            },
            body: json.encode({'token': token}),
          )
          .timeout(const Duration(seconds: 3));
      _log('Device token unregister -> ${res.statusCode}');
    } catch (e) {
      _log('Device token unregister failed: $e');
    }
  }

  /// Logout, step 2 — AFTER the saved session is wiped: delete this phone's
  /// FCM token so whatever the server still has for it is undeliverable, and
  /// the next account on the phone starts with a fresh one. Done last because
  /// FCM may hand out a replacement straight away and [_sendToken] would
  /// register it against the account that is signing out if the session were
  /// still stored. Never throws.
  static Future<void> deleteLocalToken() async {
    try {
      await (tokenDeleter?.call() ?? _messaging.deleteToken()).timeout(
        const Duration(seconds: 3),
      );
    } catch (e) {
      _log('FCM deleteToken failed: $e');
    }
  }

  static Future<void> _sendToken(String token) async {
    try {
      final jwt = await SessionSecrets.read(SessionSecrets.accessToken);
      if (jwt.isEmpty) return; // not logged in yet — will register after login
      final res = await http
          .post(
            Uri.parse(ApiConstants.deviceTokenEndpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $jwt',
            },
            // Was hardcoded to 'android', so every iPhone registered itself as an
            // Android device.
            body: json.encode({
              'token': token,
              'device_type': Platform.isIOS ? 'ios' : 'android',
            }),
          )
          .timeout(const Duration(seconds: 10));
      _log('Device token register -> ${res.statusCode}');
    } catch (e) {
      _log('Device token register failed: $e');
    }
  }
}
