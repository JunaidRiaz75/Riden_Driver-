import 'package:get/get.dart';
import 'package:riden_driver_app/Menu/Document/document_expiry_notice.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/services/document_check_service.dart';
import 'package:riden_driver_app/services/driver_activation_service.dart';
import 'package:riden_driver_app/services/lost_item_push.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

/// The review-decision pushes (K0-1), all sent by the API as inbox + FCM
/// with a routable `type`:
///
///   driver_activated              {type}
///   driver_application_rejected   {type}
///   driver_document_approved      {type, document_type?, scope, vehicle_id?, count?}
///   vehicle_approved              {type, vehicle_id}
///   driver_document_rejected      {type, action: "document_rejected",
///                                  document_type, scope, vehicle_id?}
///
///   vehicle_photo_approved        {type, action, vehicle_id}   (Phase K Item 4)
///   vehicle_photo_rejected        {type, action, vehicle_id}
///
/// Builds before `type` existed only had `action: document_rejected`; that
/// is still recognised (an old inbox row tapped in the bell).
///
/// Rules, for every delivery path (foreground, tap, cold start, bell):
///   * the activation status and the document checklist are refreshed
///     (Home's banner, the status screen, an open Documents sheet and the
///     cached "approved" flag follow);
///   * a status push tapped opens the Approval status screen; a document
///     decision naming its document opens Documents at that card (a
///     rejection without one opens Documents); a car-photo decision opens
///     Vehicle Settings;
///   * in the foreground it is a notice with an Open action;
///   * never a takeover while the driver is on a ride.
/// Side effects are static hooks so the routing is tested without a
/// navigator.
class DriverActivationPush {
  const DriverActivationPush._();

  static const activated = 'driver_activated';
  static const applicationRejected = 'driver_application_rejected';
  static const documentApproved = 'driver_document_approved';
  static const vehicleApproved = 'vehicle_approved';
  static const documentRejected = 'driver_document_rejected';
  static const legacyRejectedAction = 'document_rejected';
  static const vehiclePhotoApproved = 'vehicle_photo_approved';
  static const vehiclePhotoRejected = 'vehicle_photo_rejected';

  static const statusKinds = {
    activated,
    applicationRejected,
    documentApproved,
    vehicleApproved,
  };

  static const vehiclePhotoKinds = {vehiclePhotoApproved, vehiclePhotoRejected};

  /// The payload's kind: `type` when present, else the legacy rejection
  /// `action`. Empty when it's none of ours.
  static String kindOf(Map<String, dynamic> data, String routerKind) {
    if (statusKinds.contains(routerKind) ||
        routerKind == documentRejected ||
        vehiclePhotoKinds.contains(routerKind)) {
      return routerKind;
    }
    // The car-photo review push carried only `action` before it had `type`.
    final action = data['action']?.toString() ?? '';
    if (routerKind.isEmpty && vehiclePhotoKinds.contains(action)) return action;
    if (routerKind.isEmpty &&
        data['action']?.toString() == legacyRejectedAction) {
      return documentRejected;
    }
    return '';
  }

  static bool isKind(Map<String, dynamic> data, String routerKind) =>
      kindOf(data, routerKind).isNotEmpty;

  // ───────────────────────── hooks ─────────────────────────

  static bool Function() isBusy = () => LostItemPush.isBusy();

  /// Registered by HomeScreen: opens the Approval status screen. Returns
  /// false when it can't (Home isn't up, or a ride screen is).
  static bool Function()? openStatusHook;

  /// Registered by HomeScreen: opens the Documents sheet.
  static bool Function()? openDocumentsHook;

  /// Registered by HomeScreen: opens Documents scrolled to one document's
  /// card ([vehicleId] for a vehicle's paperwork), highlighted.
  static bool Function(String? documentKey, String? vehicleId)?
  openDocumentCardHook;

  /// Registered by HomeScreen: opens Vehicle Settings (the car photo).
  static bool Function(String? vehicleId)? openVehicleSettingsHook;

  static void Function(DocumentExpiryNotice notice) showNotice =
      DocumentExpiryNoticeView.show;

  /// Re-reads the activation status (never throws).
  static Future<void> Function() refreshStatus = () async {
    await DriverActivationService.I.refresh();
  };

  /// Re-reads the document checklist / requests: Home's request banner and
  /// any open Documents sheet ([DocumentChecklistSignal]).
  static void Function() refreshDocuments = () {
    DocumentChecklistSignal.bump();
    if (Get.isRegistered<BookingController>()) {
      Get.find<BookingController>().fetchDocumentRequestsNow();
    }
  };

  // ───────────────────────── copy ─────────────────────────

  static String _title(String kind) => switch (kind) {
    activated => "You're approved to drive",
    applicationRejected => 'Update on your application',
    documentApproved => 'Document approved',
    vehicleApproved => 'Vehicle approved',
    vehiclePhotoApproved => 'Car photo approved',
    vehiclePhotoRejected => 'Car photo needs a retake',
    _ => 'Document needs a new upload',
  };

  static String _message(String kind, Map<String, dynamic> data) {
    final doc = data['document_type']?.toString() ?? '';
    final name = doc.isEmpty
        ? 'document'
        : doc.replaceAll(RegExp(r'[_-]+'), ' ').trim();
    return switch (kind) {
      activated => 'Tap Go Online whenever you are ready.',
      applicationRejected =>
        "We couldn't approve your application. Open it for details.",
      documentApproved => doc.isEmpty
          ? 'Your documents were approved.'
          : 'Your $name was approved.',
      vehicleApproved => 'Your vehicle passed review.',
      vehiclePhotoApproved => 'Riders will now see your car photo.',
      vehiclePhotoRejected =>
        'Please take a new photo of the front of your car in Vehicle Settings.',
      documentRejected => 'Retake and upload it from Approval Status.',
      _ => 'Your $name needs a new upload. You can do it from Documents.',
    };
  }

  static ({String title, String message}) notificationCopy(
    String kind,
    Map<String, dynamic> data, {
    String? title,
    String? body,
  }) => (
    title: title != null && title.isNotEmpty ? title : _title(kind),
    message: body != null && body.isNotEmpty ? body : _message(kind, data),
  );

  // ───────────────────────── routing ─────────────────────────

  /// Where a tap on this payload goes (returns whether it could open).
  static bool Function() target(String kind, Map<String, dynamic> data) {
    final doc = data['document_type']?.toString() ?? '';
    final vehicleId = data['vehicle_id']?.toString();
    final vid = (vehicleId == null || vehicleId.isEmpty) ? null : vehicleId;
    final scopedVehicle = data['scope']?.toString() == 'vehicle' || vid != null;
    bool card() {
      final hook = openDocumentCardHook;
      if (hook != null) return hook(doc, scopedVehicle ? vid : null);
      return openDocumentsHook?.call() ?? false;
    }

    return switch (kind) {
      documentRejected => () =>
          openStatusHook?.call() ?? openDocumentsHook?.call() ?? false,
      documentApproved => doc.isNotEmpty
          ? card
          : () => openStatusHook?.call() ?? false,
      vehiclePhotoApproved || vehiclePhotoRejected =>
        () => openVehicleSettingsHook?.call(vid) ?? false,
      _ => () => openStatusHook?.call() ?? false,
    };
  }

  /// Acts on one of these payloads. [opened]: a tap on the system
  /// notification, a cold start, or a tap in the bell. Returns true when the
  /// payload was consumed.
  static bool handle({
    required String routerKind,
    required Map<String, dynamic> data,
    required bool opened,
    String? title,
    String? body,
  }) {
    final kind = kindOf(data, routerKind);
    if (kind.isEmpty) return false;

    // Always: the status and the document checklist are stale.
    try {
      refreshStatus();
    } catch (_) {}
    try {
      refreshDocuments();
    } catch (_) {}

    bool open() => target(kind, data)();

    final shownTitle =
        (title != null && title.isNotEmpty) ? title : _title(kind);
    final shownMessage =
        (body != null && body.isNotEmpty) ? body : _message(kind, data);
    final busy = isBusy();

    if (opened) {
      if (!busy && open()) return true;
      showNotice(DocumentExpiryNotice(
        title: shownTitle,
        message: busy ? '$shownMessage You can check it after your ride.' : shownMessage,
        sound: RidenSnackbar.playStatusChangeSound,
      ));
      return true;
    }

    showNotice(DocumentExpiryNotice(
      title: shownTitle,
      message: busy ? '$shownMessage You can check it after your ride.' : shownMessage,
      onOpen: busy
          ? null
          : () {
              if (!isBusy()) open();
            },
      sound: RidenSnackbar.playStatusChangeSound,
    ));
    return true;
  }
}
