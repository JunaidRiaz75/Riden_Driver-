import 'package:riden_driver_app/utils/money_format.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/chat/incoming_call_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/controllers/complaint_controller.dart';
import 'package:riden_driver_app/controllers/earning_controller.dart';
import 'package:riden_driver_app/controllers/notification_controller.dart';
import 'package:riden_driver_app/models/tip_received.dart';
import 'package:riden_driver_app/screens/earnings/tip_received_screen.dart';
import 'package:riden_driver_app/services/document_expiry_push.dart';
import 'package:riden_driver_app/services/earnings_record_push.dart';
import 'package:riden_driver_app/services/driver_activation_push.dart';
import 'package:riden_driver_app/services/document_check_service.dart';
import 'package:riden_driver_app/services/driver_sos.dart';
import 'package:riden_driver_app/services/driver_rewards_push.dart';
import 'package:riden_driver_app/services/arsb_ws_service.dart';
import 'package:riden_driver_app/services/lost_found_service.dart';
import 'package:riden_driver_app/services/lost_item_push.dart';
import 'package:riden_driver_app/services/photo_verification_push.dart';
import 'package:riden_driver_app/services/ride_offer_inbox.dart';
import 'package:riden_driver_app/services/route_change_inbox.dart';
import 'package:riden_driver_app/services/scheduled_ride_push.dart';
import 'package:riden_driver_app/services/sos_alert_overlay.dart';
import 'package:riden_driver_app/services/staff_messages.dart';
import 'package:riden_driver_app/services/swap_offer_push.dart';
import 'package:riden_driver_app/services/trip_issue_push.dart';
import 'package:riden_driver_app/models/route_change_event.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

/// Single place that turns a push payload into an action.
///
/// All three delivery paths go through here so they behave identically:
///
///   * foreground            -> `FirebaseMessaging.onMessage`
///   * background tap        -> `FirebaseMessaging.onMessageOpenedApp`
///   * cold start (app dead) -> `FirebaseMessaging.getInitialMessage`
///
/// The cold-start case cannot act immediately: at the moment the message is
/// available the app is still on the splash screen with no navigator to push
/// onto, and the driver may not even be logged in yet. So it is held and
/// replayed by [dispatchPending] once a real screen exists.
class NotificationRouter {
  const NotificationRouter._();

  static RemoteMessage? _pending;

  /// The backend is not consistent about which key names the payload's kind:
  /// call pushes send `event` ("incoming_call") while ride pushes send neither.
  /// Reading only `type` — as the app did — matched nothing at all.
  static String kindOf(Map<String, dynamic> data) {
    final raw = (data['type'] ?? data['event'] ?? '').toString().trim();
    if (raw.isNotEmpty) return raw;
    // Ride pushes currently carry no kind at all, only ids. A payload naming a
    // ride is still a ride notification.
    if ((data['ride_id']?.toString() ?? '').isNotEmpty) return 'ride';
    return '';
  }

  static bool isCall(Map<String, dynamic> data) =>
      kindOf(data) == 'incoming_call' &&
      (data['call_id']?.toString() ?? '').isNotEmpty;

  static bool isTip(Map<String, dynamic> data) => kindOf(data) == 'tip_received';

  /// A push telling the driver a safety check-in is waiting (the check-in itself
  /// only travels over the socket, which a backgrounded app may not be
  /// listening on). Carries no challenge word — it would sit on the lock screen.
  static bool isArsbCheckin(Map<String, dynamic> data) => kindOf(data) == 'arsb_checkin';

  /// Opening the app from that push: make sure the check-in socket is up, so the
  /// open check-in (re-sent by the server on connect) appears on screen.
  static bool handleArsbCheckin(Map<String, dynamic> data) {
    if (!isArsbCheckin(data)) return false;
    try {
      ArsbWsService.I.onAppResumed();
    } catch (_) {}
    return true;
  }

  static bool isPassengerSos(Map<String, dynamic> data) =>
      kindOf(data) == 'passenger_sos_driver_alert';

  /// The safety team acted on the driver's own SOS (acknowledged, resolved,
  /// a note): `sos_followup`, sent by the API on dispatcher actions.
  static bool isSosFollowup(Map<String, dynamic> data) =>
      kindOf(data) == 'sos_followup';

  /// A `sos_followup` push: the open SOS screen refreshes from the server
  /// (it shows "A Riden safety agent is on it" or closes itself); with no
  /// SOS screen up, a short notice. The push carries no names or places.
  static bool handleSosFollowup(Map<String, dynamic> data, {String? body}) {
    if (!isSosFollowup(data)) return false;
    final refreshed = DriverSos.I.onFollowup();
    debugPrint('[sos] follow-up push (incident ${data['incident_id'] ?? '?'}, '
        '${refreshed ? 'screen refreshed' : 'no screen'})');
    if (!refreshed) {
      final message = (body ?? '').trim();
      try {
        sosFollowupNotice(
          'Riden safety followed up',
          message.isNotEmpty ? message : 'The safety team has an update on your alert.',
        );
      } catch (_) {}
    }
    return true;
  }

  /// Shows the "Riden safety followed up" notice. Tests swap it.
  @visibleForTesting
  static void Function(String title, String message) sosFollowupNotice =
      _sosFollowupSnackbar;

  static void _sosFollowupSnackbar(String title, String message) =>
      RidenSnackbar.success(title: title, message: message);

  static bool isRouteChange(Map<String, dynamic> data) =>
      RouteChangeInbox.isRouteChangeKind(kindOf(data));

  /// A route-change push: through the same inbox as the socket frames, so
  /// one change is announced once.
  static bool handleRouteChange(Map<String, dynamic> data) {
    if (!isRouteChange(data)) return false;
    RouteChangeInbox.I.receive(data, RouteChangeSource.push);
    return true;
  }

  /// Staff changed the driver's account: a gated profile edit was approved
  /// or rejected (`profile_change_reviewed`), or support changed the name
  /// (`driver_name_updated`). Also the socket frame of the first.
  static const accountUpdateKinds = {
    'profile_change_reviewed',
    'driver_name_updated',
  };

  static bool isAccountUpdate(Map<String, dynamic> data) =>
      accountUpdateKinds.contains(kindOf(data));

  /// Support replied on a complaint, or staff changed its status.
  static const complaintUpdateKinds = {'complaint_message', 'complaint_status'};

  static bool isComplaintUpdate(Map<String, dynamic> data) =>
      complaintUpdateKinds.contains(kindOf(data));

  /// Re-reads what an account update changed. Tests swap it.
  @visibleForTesting
  static void Function(String kind) accountRefresher = _refreshAccount;

  /// Re-reads an open complaint thread and a loaded complaints list. Tests
  /// swap it.
  @visibleForTesting
  static void Function(String complaintId) complaintRefresher =
      ComplaintController.onComplaintChanged;

  static void _refreshAccount(String kind) {
    if (!Get.isRegistered<AuthController>()) return;
    final auth = Get.find<AuthController>();
    if (kind == 'profile_change_reviewed') {
      // Badges + rejection note, and the profile an approval changed.
      auth.onProfileChangeReviewed();
    } else {
      auth.refreshProfile();
    }
  }

  /// An account or complaint update (push or socket frame): refresh the
  /// affected data only. Returns false so a push still gets its usual
  /// banner and bell row; there is no screen to open for either.
  static bool refreshForUpdate(Map<String, dynamic> data) {
    try {
      if (isAccountUpdate(data)) {
        accountRefresher(kindOf(data));
      } else if (isComplaintUpdate(data)) {
        complaintRefresher(data['complaint_id']?.toString() ?? '');
      }
    } catch (e) {
      debugLog('[notif-router] update refresh failed: $e');
    }
    return false;
  }

  static bool isDocqcRetake(Map<String, dynamic> data) =>
      kindOf(data) == 'docqc_retake';

  static bool isStaffMessage(Map<String, dynamic> data) =>
      StaffMessages.isPushKind(kindOf(data));

  /// `{type: staff_message, message_id}`: the pop-up (see [StaffMessages]).
  static bool handleStaffMessage() {
    try {
      return StaffMessages.I.onPush();
    } catch (_) {
      return false;
    }
  }

  static bool isDocumentExpiring(Map<String, dynamic> data) =>
      DocumentExpiryPush.isDocumentExpiringKind(kindOf(data));

  /// A review decision (K0-1): activated, application rejected, document /
  /// vehicle approved, document rejected (also the legacy
  /// `action: document_rejected` payload). See [DriverActivationPush].
  static bool isActivationDecision(Map<String, dynamic> data) =>
      DriverActivationPush.isKind(data, kindOf(data));

  static bool handleActivationDecision(
    Map<String, dynamic> data, {
    required bool opened,
    String? title,
    String? body,
  }) =>
      DriverActivationPush.handle(
        routerKind: kindOf(data),
        data: data,
        opened: opened,
        title: title,
        body: body,
      );

  /// Opens a finished trip's detail sheet. Registered by HomeScreen, which
  /// owns the screen state; null while it isn't on screen.
  static Future<bool> Function(String rideId)? openPastTrip;

  /// A lost & found update, or a chat message on a trip that's already over
  /// (support connected the driver and passenger). Foreground: refresh an
  /// open trip sheet and let the normal banner show. Tapped: open the trip,
  /// where the case — and Message / Call — live.
  static bool handleLostFound(Map<String, dynamic> data, {required bool opened}) {
    final kind = kindOf(data);
    if (kind == 'lost_found') LostFoundService.changes.value++;
    if (!opened || (kind != 'lost_found' && kind != 'chat')) return false;
    final rideId = data['ride_id']?.toString() ?? '';
    if (rideId.isEmpty || openPastTrip == null) return false;
    // A message on the ride in progress belongs to the live ride screen.
    try {
      final current = Get.find<BookingController>().currentBooking;
      if (kind == 'chat' && current?.stringId == rideId) return false;
    } catch (_) {}
    openPastTrip!(rideId);
    return true;
  }

  /// A lost-item chat push (LOST_ITEM, LOST_ITEM_MESSAGE, LOST_ITEM_RESOLVED).
  /// The routing rules — open the chat on a tap or cold start, a notice with an
  /// Open action in the foreground, never a takeover mid-ride, dedupe — live in
  /// [LostItemPush]. Returns true when the payload was consumed.
  static bool handleLostItem(
    Map<String, dynamic> data, {
    required bool opened,
    String? messageId,
  }) {
    final kind = kindOf(data);
    if (!LostItemPush.isLostItemKind(kind)) return false;
    return LostItemPush.handle(
      kind: kind,
      data: data,
      opened: opened,
      messageId: messageId,
    );
  }

  /// A document is about to expire (or has). The routing rules — open the
  /// Documents sheet on a tap or cold start, a notice with an Open action in
  /// the foreground, never a takeover mid-ride, dedupe — live in
  /// [DocumentExpiryPush]. Returns true when the payload was consumed.
  static bool handleDocumentExpiry(
    Map<String, dynamic> data, {
    required bool opened,
    String? messageId,
    String? title,
    String? body,
  }) {
    final kind = kindOf(data);
    if (!DocumentExpiryPush.isDocumentExpiringKind(kind)) return false;
    return DocumentExpiryPush.handle(
      kind: kind,
      data: data,
      opened: opened,
      messageId: messageId,
      title: title,
      body: body,
    );
  }

  /// The upload quality check asked for a retake: show WHAT to fix (the
  /// backend's driver_message names the one most fixable problem — glare,
  /// blur, too dark…) and point at Menu › Documents. The checklist polls
  /// pick up the row; fetching now makes the sheet current immediately.
  static bool handleDocqcRetake(Map<String, dynamic> data) {
    final message = data['message']?.toString() ??
        'One of your photos isn\'t clear enough to review. '
            'Please take it again.';
    final key = data['document_type']?.toString() ?? '';
    final label = key.isEmpty ? 'your document' : key.replaceAll('_', ' ');
    RidenSnackbar.warning(
        title: 'Please retake: $label',
        message: '$message Open Menu › Documents to upload a new photo.',
        playFeedback: false);
    RidenSnackbar.playAttentionSound();
    try {
      Get.find<BookingController>().fetchDocumentRequestsNow();
    } catch (_) {}
    // An open Documents sheet shows the new QC message (Phase K Item 4).
    DocumentChecklistSignal.bump();
    return true;
  }

  /// Passenger pressed SOS: a persistent banner the driver cannot dismiss
  /// for 60 s ("I've checked on them"), auto-clearing after 5 minutes.
  static bool handlePassengerSos(Map<String, dynamic> data) {
    if (!isPassengerSos(data)) return false;
    SosAlertOverlay.show(rideId: data['ride_id']?.toString());
    return true;
  }

  /// A rider tipped after a ride. Returns true when handled; the earnings
  /// figures are refreshed so the tip shows wherever they are open.
  ///
  /// With [FeatureFlags.tipCelebration] on this opens the "You got a tip!"
  /// screen (the amount big, a thank-you, closing itself after 10 s).
  /// [showOverlay] false refreshes the figures only. A tip that merely arrives
  /// while the driver has a ride on screen (a request to answer, a trip to
  /// drive) shows a snackbar instead — a full-screen takeover must not cover
  /// navigation. [userInitiated] (the driver tapped the notification, or its
  /// row in the bell) always opens the screen: they asked to see it.
  ///
  /// With the flag off (the default) the screen never opens and the push gets
  /// the snackbar it always did.
  static bool handleTip(
    Map<String, dynamic> data, {
    bool showOverlay = true,
    bool userInitiated = false,
  }) {
    if (!isTip(data)) return false;
    if (showOverlay) {
      if (FeatureFlags.tipCelebration) {
        final tip = TipReceived.fromData(data);
        var shown = false;
        if (userInitiated || !_driverHasRideOnScreen()) {
          shown = TipReceivedScreen.show(tip);
        }
        if (!shown) _tipSnackbar(tip);
      } else {
        _legacyTipSnackbar(data);
      }
    }
    try {
      if (Get.isRegistered<EarningController>()) {
        Get.find<EarningController>().fetchEarnings();
      }
    } catch (e) {
      // ignore: avoid_print
      debugLog('[notif-router] could not refresh earnings: $e');
    }
    return true;
  }

  /// The driver has a ride request or a trip in front of them.
  static bool _driverHasRideOnScreen() {
    try {
      return Get.isRegistered<BookingController>() &&
          Get.find<BookingController>().currentBooking != null;
    } catch (_) {
      return false;
    }
  }

  static void _tipSnackbar(TipReceived tip) {
    final label = tip.amountLabel;
    try {
      RidenSnackbar.success(
        title: label == null ? '🎉 You received a tip!' : '🎉 +$label tip received!',
        message: 'A rider tipped you for your recent ride.',
        playFeedback: false,
      );
      RidenSnackbar.playTipSound();
    } catch (e) {
      // ignore: avoid_print
      debugLog('[notif-router] tip snackbar failed: $e');
    }
  }

  /// "🎉 +$X tip received!" exactly as the app showed it before the
  /// celebration screen existed (used while the flag is off).
  static void _legacyTipSnackbar(Map<String, dynamic> data) {
    final raw = data['amount']?.toString() ?? '';
    final amount = double.tryParse(raw);
    final label = amount != null
        ? formatMoney(amount, data['currency']?.toString())
        : raw;
    try {
      RidenSnackbar.success(
        title: '🎉 +$label tip received!',
        message: 'A rider tipped you for your recent ride.',
        playFeedback: false,
      );
      RidenSnackbar.playTipSound();
    } catch (e) {
      // ignore: avoid_print
      debugLog('[notif-router] tip snackbar failed: $e');
    }
  }

  /// Remembers the notification that launched the app from a terminated state.
  static void holdLaunchMessage(RemoteMessage? message) {
    if (message == null) return;
    _pending = message;
  }

  static bool get hasPending => _pending != null;

  /// Replays a held cold-start notification. Safe to call more than once —
  /// the message is consumed on the first call.
  static void dispatchPending() {
    final message = _pending;
    _pending = null;
    if (message == null) return;
    handle(message, coldStart: true);
  }

  /// Acts on [message]. Returns true when it navigated somewhere. [opened]
  /// is a tap on the system notification (a cold start is one too).
  static bool handle(RemoteMessage message, {bool coldStart = false, bool opened = false}) {
    final data = message.data;
    final kind = kindOf(data);

    // A cold start never ran the foreground handler, so the notification would
    // otherwise be missing from the activity log entirely.
    if (coldStart) _record(message, kind);

    if (isTip(data)) {
      if (FeatureFlags.tipCelebration) {
        // Foreground, background tap and cold start all open the celebration;
        // a tap (opened / cold start) is the driver asking to see it.
        return handleTip(data, userInitiated: opened || coldStart);
      }
      // Foreground gets the snackbar; a cold-start tap just refreshes the
      // figures (the driver already read the notification).
      return handleTip(data, showOverlay: !coldStart);
    }

    // Ships dark: with the flag off an arsb_checkin push is not recognised, so
    // it falls through to the generic handling exactly as it did before.
    if (FeatureFlags.arsbVoiceCheckin && isArsbCheckin(data)) {
      return handleArsbCheckin(data);
    }

    if (isPassengerSos(data)) return handlePassengerSos(data);

    // Wrong-car swap: the other car's rider is offered to this driver. Shown
    // on the swap offer card (or read from the server when the push is
    // incomplete / the app was cold-started by it).
    if (SwapOfferPush.isKind(kind)) {
      return SwapOfferPush.I.handle(data, coldStart: coldStart);
    }

    // A ride offer (Phase K Item 9 F1). Foreground: the same path as the
    // socket frame, deduped by ride id, and no generic snackbar on top of the
    // request card. A tap (background / cold start): re-read /available.
    // An offer that is already over is ignored. No inbox row exists for it.
    if (RideOfferInbox.isKind(data)) {
      return RideOfferInbox.I.receive(data,
          source: (opened || coldStart)
              ? OfferSignal.pushOpened
              : OfferSignal.push);
    }

    if (isSosFollowup(data)) {
      return handleSosFollowup(data, body: message.notification?.body);
    }

    if (isDocqcRetake(data)) return handleDocqcRetake(data);

    // Profile change approved/rejected, name changed by staff, complaint
    // reply or status: refresh, then fall through to the usual banner.
    if (isAccountUpdate(data) || isComplaintUpdate(data)) {
      return refreshForUpdate(data);
    }

    // A message from Riden staff: read the open messages and show the
    // oldest as a pop-up (any delivery path; a tap opens the app to it).
    // Never over a ride — StaffMessages waits for the trip to end.
    if (isStaffMessage(data)) return handleStaffMessage();

    // The rider changed the route (`ride_route_updated`, kind stop_added |
    // stop_removed | destination_changed). Foreground: the same banner as
    // the socket frame, once (the inbox drops the copy). A tap after the app
    // was in the background: re-read the ride and say what changed, unless
    // the socket already did.
    if (isRouteChange(data)) {
      if (!coldStart && !opened) _record(message, kind);
      return handleRouteChange(data);
    }

    // One of the driver's trip-issue reports was reviewed / updated.
    if (TripIssuePush.isKind(kind)) {
      if (!coldStart && !opened) _record(message, kind);
      return TripIssuePush.handle(data,
          opened: opened || coldStart, body: message.notification?.body);
    }

    // A reserved scheduled ride: go online soon, lost, time changed,
    // cancelled. Foreground: a notice; a tap opens Scheduled rides. An open
    // Scheduled rides screen re-reads either way.
    // (The foreground path's caller already syncs the bell.)
    if (ScheduledRidePush.isKind(kind)) {
      return ScheduledRidePush.handle(data,
          opened: opened || coldStart,
          title: message.notification?.title,
          body: message.notification?.body);
    }

    // Driver Referral / Ride Bonus: re-read the rewards; a tap opens the
    // Driver Referral screen. Before the ride-prefix check below, which
    // would otherwise swallow `ride_bonus_*`.
    if (DriverRewardsPush.isKind(kind)) {
      return DriverRewardsPush.handle(data,
          opened: opened || coldStart,
          title: message.notification?.title,
          body: message.notification?.body);
    }

    // Phase K 7b: a plain-language adjustment to the driver's earnings.
    if (EarningsRecordPush.isAdjustment(data)) {
      if (!coldStart && !opened) _record(message, kind);
      return EarningsRecordPush.handle(
        data,
        opened: opened || coldStart,
        body: message.notification?.body,
        messageId: message.messageId,
      );
    }

    // A statement is ready / a cancellation was compensated: both carry a
    // `deep_link` into the earnings screens.
    if (EarningsRecordPush.isLinkKind(data)) {
      if (!coldStart && !opened) _record(message, kind);
      return EarningsRecordPush.handleLink(
        data,
        opened: opened || coldStart,
        title: message.notification?.title,
        body: message.notification?.body,
        messageId: message.messageId,
      );
    }

    // "Trip Completed" now carries driver_earning / tip: the records and
    // figures refresh, and a tap opens the trip's record (unless another
    // ride is already on screen). The ride refresh below still runs.
    if (EarningsRecordPush.isCompletion(data)) {
      EarningsRecordPush.handle(data,
          opened: (opened || coldStart) && !_driverHasRideOnScreen());
    }

    if (isActivationDecision(data)) {
      if (!coldStart && !opened) _record(message, kind);
      // A document needing a new upload doesn't auto-navigate on cold start
      // (unlike a live tap, or every other review decision here): the
      // driver should land on Home first and see the same red banner
      // there, not get pulled straight into Documents before Home ever
      // shows. The status/checklist refresh above still runs, so the
      // banner is accurate the moment Home mounts.
      final isDocRejected =
          DriverActivationPush.kindOf(data, kind) == DriverActivationPush.documentRejected;
      return handleActivationDecision(
        data,
        opened: opened || (coldStart && !isDocRejected),
        title: message.notification?.title,
        body: message.notification?.body,
      );
    }

    // Photo verification (K3): a challenge opens the selfie screen (never
    // mid-ride), decisions are a notice. See [PhotoVerificationPush].
    if (PhotoVerificationPush.isKind(kind)) {
      if (!coldStart && !opened) _record(message, kind);
      return PhotoVerificationPush.handle(
        kind: kind,
        data: data,
        opened: opened || coldStart,
      );
    }

    if (isDocumentExpiring(data)) {
      // Consumed here, so the generic snackbar never stacks on top; the bell's
      // feed is pulled for the row the backend wrote for this push.
      if (!coldStart && !opened) _record(message, kind);
      return handleDocumentExpiry(
        data,
        opened: opened || coldStart,
        messageId: message.messageId,
        title: message.notification?.title,
        body: message.notification?.body,
      );
    }

    if (LostItemPush.isLostItemKind(kind)) {
      // The foreground path never reaches the generic snackbar below (the
      // handler consumes the push), so the bell's feed is pulled here.
      if (!coldStart && !opened) _record(message, kind);
      if (handleLostItem(data,
          opened: opened || coldStart, messageId: message.messageId)) {
        return true;
      }
    }

    if (handleLostFound(data, opened: opened || coldStart)) return true;

    if (isCall(data)) {
      try {
        // The poll, the socket and FCM all announce the same call — never
        // stack a second ringing screen for one already showing.
        if (IncomingCallScreen.isShowing(data['call_id']?.toString() ?? '')) {
          return true;
        }
        // The missed-call badge is counted once the call is actually missed
        // (IncomingCallScreen's dispose/reject path), not just on arrival —
        // counting it here too would double it for any call that's missed.
        Get.to(() => IncomingCallScreen(
              callId: data['call_id'].toString(),
              callerName: data['caller_name']?.toString() ?? 'Passenger',
              rideId: data['ride_id']?.toString() ?? '',
            ));
        return true;
      } catch (e) {
        // ignore: avoid_print
        debugLog('[notif-router] could not open call screen: $e');
        return false;
      }
    }

    // Ops asked for a document (console → document_request push). Surface
    // it immediately; the Documents sheet's 30 s poll picks up the row.
    if (kind == 'document_request') {
      final label = data['label']?.toString() ?? 'a document';
      RidenSnackbar.warning(
          title: 'Document requested',
          message: 'Riden needs $label — open Menu › Documents to upload it.',
          playFeedback: false);
      RidenSnackbar.playAttentionSound();
      try {
        Get.find<BookingController>().fetchDocumentRequestsNow();
      } catch (_) {}
      return true;
    }

    // Everything ride-shaped resolves to the same place: the driver app has no
    // named routes, and its home screen already renders the correct state for
    // whatever ride is current. Refreshing is what puts it on the right screen.
    if (kind == 'ride' || kind.startsWith('ride') || kind == 'new_booking') {
      try {
        Get.find<BookingController>().fetchAvailableRides();
        return true;
      } catch (e) {
        // ignore: avoid_print
        debugLog('[notif-router] could not refresh rides: $e');
      }
    }

    return false;
  }

  /// Acts on a tap in the notification sheet. The backend attaches the same
  /// payload it puts on a push, so an in-app tap lands in exactly the same
  /// place as tapping the system notification would.
  static bool openFromData(Map<String, dynamic> data) {
    if (data.isEmpty) return false;

    if (isTip(data)) {
      // Off: refresh the figures only, as before. On: opening the notification
      // (or its bell row) shows the celebration.
      return handleTip(data, showOverlay: FeatureFlags.tipCelebration, userInitiated: true);
    }
    if (isPassengerSos(data)) return handlePassengerSos(data);
    if (SwapOfferPush.isKind(kindOf(data))) {
      return SwapOfferPush.I.handle(data, coldStart: true);
    }
    if (RideOfferInbox.isKind(data)) {
      return RideOfferInbox.I.receive(data, source: OfferSignal.pushOpened);
    }
    if (isSosFollowup(data)) return handleSosFollowup(data);
    if (FeatureFlags.arsbVoiceCheckin && isArsbCheckin(data)) return handleArsbCheckin(data);
    if (isDocqcRetake(data)) return handleDocqcRetake(data);
    if (isAccountUpdate(data) || isComplaintUpdate(data)) {
      return refreshForUpdate(data);
    }
    if (isStaffMessage(data)) return handleStaffMessage();
    if (isRouteChange(data)) return handleRouteChange(data);
    if (TripIssuePush.isKind(kindOf(data))) {
      return TripIssuePush.handle(data, opened: true);
    }
    if (ScheduledRidePush.isKind(kindOf(data))) {
      return ScheduledRidePush.handle(data, opened: true);
    }
    if (DriverRewardsPush.isKind(kindOf(data))) {
      return DriverRewardsPush.handle(data, opened: true);
    }
    if (EarningsRecordPush.isAdjustment(data)) {
      return EarningsRecordPush.handle(data, opened: true);
    }
    if (EarningsRecordPush.isLinkKind(data)) {
      return EarningsRecordPush.handleLink(data, opened: true);
    }
    // A finished trip's bell row: its earnings record.
    if (EarningsRecordPush.isCompletion(data) &&
        EarningsRecordPush.handle(data, opened: !_driverHasRideOnScreen())) {
      return true;
    }
    if (isDocumentExpiring(data)) {
      return handleDocumentExpiry(data, opened: true);
    }
    if (isActivationDecision(data)) {
      return handleActivationDecision(data, opened: true);
    }
    if (PhotoVerificationPush.isKind(kindOf(data))) {
      return PhotoVerificationPush.handle(
        kind: kindOf(data),
        data: data,
        opened: true,
      );
    }
    if (handleLostItem(data, opened: true)) return true;
    if (handleLostFound(data, opened: true)) return true;

    if (isCall(data)) {
      try {
        // The poll, the socket and FCM all announce the same call — never
        // stack a second ringing screen for one already showing.
        if (IncomingCallScreen.isShowing(data['call_id']?.toString() ?? '')) {
          return true;
        }
        // The missed-call badge is counted once the call is actually missed
        // (IncomingCallScreen's dispose/reject path), not just on arrival —
        // counting it here too would double it for any call that's missed.
        Get.to(() => IncomingCallScreen(
              callId: data['call_id'].toString(),
              callerName: data['caller_name']?.toString() ?? 'Passenger',
              rideId: data['ride_id']?.toString() ?? '',
            ));
        return true;
      } catch (e) {
        // ignore: avoid_print
        debugLog('[notif-router] could not open call screen: $e');
        return false;
      }
    }

    final kind = kindOf(data);
    if (kind == 'ride' || kind.startsWith('ride') || kind == 'new_booking') {
      try {
        Get.find<BookingController>().fetchAvailableRides();
        return true;
      } catch (e) {
        // ignore: avoid_print
        debugLog('[notif-router] could not refresh rides: $e');
      }
    }
    return false;
  }

  /// A cold-start tap never ran the foreground handler, so pull the feed to
  /// pick up the row the backend created for this push.
  static void _record(RemoteMessage message, String kind) {
    try {
      if (!Get.isRegistered<NotificationController>()) return;
      Get.find<NotificationController>().syncFromServer();
    } catch (_) {
      // Never let the bell interfere with handling the notification.
    }
  }
}
