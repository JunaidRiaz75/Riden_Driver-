import 'dart:convert';

import 'package:riden_driver_app/models/photo_verification_status.dart';

/// Where a "can't go online" answer can send the driver to fix it.
enum GoOnlineFix {
  none,
  viewVehicle,
  addVehicle,
  viewStatus,
  contactSupport,
  photoCheck,

  /// PROFILE_PHOTO_REQUIRED: the profile screen, where the photo is added.
  editProfilePhoto,

  /// DOCUMENT_EXPIRED: the Documents sheet, to upload a renewed copy.
  openDocuments,

  /// LOCATION_REQUIRED: the phone's location settings.
  openLocationSettings,
}

/// Why POST /driver-rides/presence/online refused (decision 3, API #210).
///
/// The server decides: a driver goes online only with an approved, active,
/// console-categorized primary vehicle whose class their market offers. A
/// 403 carries `detail: {code, message}`; the app shows the message
/// verbatim and, for the vehicle codes the driver can act on, offers a way
/// to the vehicle screens. An older server sends other codes (or a plain
/// string): those still show their message, with no action.
class GoOnlineRefusal {
  const GoOnlineRefusal(
    this.message, {
    this.code,
    this.verificationId,
    this.verificationStatus,
    this.expiresAt,
    this.reason,
  });

  /// The server's `detail.code`, or null (plain-string detail, local
  /// refusal, network failure).
  final String? code;

  /// What the driver is shown. The server's own words when it sent any.
  final String message;

  /// Photo verification (K3): the check's id, its status (PENDING only:
  /// `challenged` | `submitted`), when the selfie is due, and the lock's
  /// reason (SUSPENDED: `timeout` | `rejected`).
  final String? verificationId;
  final String? verificationStatus;
  final DateTime? expiresAt;
  final String? reason;

  static const vehicleNotApproved = 'VEHICLE_NOT_APPROVED';
  static const vehicleInactive = 'VEHICLE_INACTIVE';
  static const vehicleNotCategorized = 'VEHICLE_NOT_CATEGORIZED';
  static const vehicleCategoryNotOffered = 'VEHICLE_CATEGORY_NOT_OFFERED';
  static const noPrimaryVehicle = 'NO_PRIMARY_VEHICLE';
  static const profilePhotoRequired = 'PROFILE_PHOTO_REQUIRED';
  static const hosRestRequired = 'HOS_REST_REQUIRED';

  /// 70 h on duty in the last 7 days (2026-12-03): like HOS_REST_REQUIRED,
  /// the message plus when the driver can go online again.
  static const hosWeeklyLimit = 'HOS_WEEKLY_LIMIT';

  /// The driver's market has a licensed jurisdiction and they are outside
  /// it: the server's message (which names the area) as a snackbar, nothing
  /// to fix from the app.
  static const outsideJurisdiction = 'OUTSIDE_JURISDICTION';

  /// The market has a jurisdiction and the server got no position: a
  /// dialog with a way to the phone's location settings.
  static const locationRequired = 'LOCATION_REQUIRED';

  /// A required document expired (the expiry job restricted the account):
  /// the server's not-verified refusal with its own code.
  static const documentExpired = 'DOCUMENT_EXPIRED';

  /// K0-1: the account isn't activated yet (it used to be the bare string
  /// "Driver account is not verified." — a snackbar with no way forward).
  static const driverNotActivated = 'DRIVER_NOT_ACTIVATED';
  static const driverApplicationRejected = 'DRIVER_APPLICATION_REJECTED';

  /// K3 photo verification: a live selfie is needed (new check), the check
  /// is still open or under review, or going online is locked.
  static const photoVerificationRequired = 'PHOTO_VERIFICATION_REQUIRED';
  static const photoVerificationPending = 'PHOTO_VERIFICATION_PENDING';
  static const photoVerificationSuspended = 'PHOTO_VERIFICATION_SUSPENDED';

  /// The account's mobile number isn't SMS-verified (2026-12-05): the app
  /// opens the phone check instead of a dialog.
  static const phoneNotVerified = 'PHONE_NOT_VERIFIED';

  /// Go Online refused until the mobile number is verified.
  bool get needsPhoneVerification => code == phoneNotVerified;

  /// 409 on a double-tap race: just try again.
  static const photoVerificationBusy = 'PHOTO_VERIFICATION_BUSY';

  static const photoCodes = <String>{
    photoVerificationRequired,
    photoVerificationPending,
    photoVerificationSuspended,
  };

  /// The go-online gate codes (decision 3), the profile-photo one, and the
  /// activation ones (K0-1).
  static const gateCodes = <String>{
    vehicleNotApproved,
    vehicleInactive,
    vehicleNotCategorized,
    vehicleCategoryNotOffered,
    noPrimaryVehicle,
    profilePhotoRequired,
    documentExpired,
    driverNotActivated,
    driverApplicationRejected,
    locationRequired,
    ...photoCodes,
  };

  /// The server said this driver isn't activated (either code, or an
  /// expired document restricting them): the app's cached "approved" flag
  /// must be dropped.
  bool get isActivationRefusal =>
      code == driverNotActivated ||
      code == driverApplicationRejected ||
      code == documentExpired;

  /// Any of the three photo-verification refusals.
  bool get isPhotoVerification => code != null && photoCodes.contains(code);

  /// The selfie is under review: nothing for the driver to do but wait.
  bool get isPhotoUnderReview =>
      code == photoVerificationPending && verificationStatus == 'submitted';

  /// A check is waiting for the selfie: open the Photo check screen.
  bool get needsSelfie =>
      code == photoVerificationRequired ||
      (code == photoVerificationPending && !isPhotoUnderReview);

  /// The dialog's title (only the photo codes differ from the default).
  String get dialogTitle {
    if (isPhotoUnderReview) return "We're reviewing your photo";
    if (code == photoVerificationSuspended) return 'Going online is paused';
    return "You can't go online yet";
  }

  /// Only used when the server sent a gate code with no message.
  static const _fallbacks = <String, String>{
    vehicleNotApproved: 'Your vehicle is waiting for approval.',
    vehicleInactive: 'Your vehicle is not active.',
    vehicleNotCategorized: 'Your vehicle has not been assigned a class yet.',
    vehicleCategoryNotOffered:
        "Your vehicle's class isn't offered in your market.",
    noPrimaryVehicle: 'Add a vehicle before going online.',
    profilePhotoRequired: 'Add a profile photo before going online.',
    documentExpired:
        'A required document has expired. Upload a renewed copy in '
        'Documents to go online again.',
    driverNotActivated:
        "Your account isn't activated yet. Check your approval status to "
        "see what's left.",
    driverApplicationRejected:
        "Your driver application wasn't approved. Contact support if you "
        'have questions.',
    outsideJurisdiction:
        "You're outside your licensed area. Go online once you're back "
        'inside.',
    locationRequired: 'Turn on location to go online.',
    phoneNotVerified: 'Verify your mobile number to go online.',
  };

  static const generic = "You can't go online right now.";

  /// True for the go-online gate codes: shown as a dialog, not a snackbar.
  bool get isGate => code != null && gateCodes.contains(code);

  GoOnlineFix get fix {
    switch (code) {
      case vehicleNotApproved:
      case vehicleNotCategorized:
      // Inactive: the vehicle list is where a vehicle is made active.
      case vehicleInactive:
        return GoOnlineFix.viewVehicle;
      case profilePhotoRequired:
        return GoOnlineFix.editProfilePhoto;
      case documentExpired:
        return GoOnlineFix.openDocuments;
      case locationRequired:
        return GoOnlineFix.openLocationSettings;
      case noPrimaryVehicle:
        return GoOnlineFix.addVehicle;
      case driverNotActivated:
        return GoOnlineFix.viewStatus;
      case driverApplicationRejected:
      case photoVerificationSuspended:
        return GoOnlineFix.contactSupport;
      case photoVerificationRequired:
      case photoVerificationPending:
        return needsSelfie ? GoOnlineFix.photoCheck : GoOnlineFix.none;
      default:
        return GoOnlineFix.none;
    }
  }

  /// The dialog's action button, or null when there is nothing to open.
  String? get fixLabel => switch (fix) {
    GoOnlineFix.viewVehicle => 'View vehicle',
    GoOnlineFix.addVehicle => 'Add vehicle',
    GoOnlineFix.viewStatus => 'View status',
    GoOnlineFix.contactSupport => 'Contact support',
    GoOnlineFix.photoCheck => 'Take selfie',
    GoOnlineFix.editProfilePhoto => 'Add profile photo',
    GoOnlineFix.openDocuments => 'Open Documents',
    GoOnlineFix.openLocationSettings => 'Open location settings',
    GoOnlineFix.none => null,
  };

  /// One short line for the CarPlay / Android Auto status row, which has no
  /// room for the full reason and no way to fix it there.
  String get carNotice => switch (code) {
    vehicleNotApproved => "Can't go online: vehicle not approved yet",
    vehicleInactive => "Can't go online: vehicle not active",
    vehicleNotCategorized => "Can't go online: vehicle class not confirmed",
    vehicleCategoryNotOffered =>
      "Can't go online: vehicle class not offered here",
    noPrimaryVehicle => "Can't go online: add a vehicle on your phone",
    profilePhotoRequired => "Can't go online: add a profile photo",
    documentExpired => "Can't go online: a document expired",
    driverNotActivated => "Can't go online: account not activated yet",
    driverApplicationRejected => "Can't go online: application not approved",
    outsideJurisdiction => "Can't go online: outside your licensed area",
    locationRequired => "Can't go online: turn on location",
    phoneNotVerified => "Can't go online: verify your mobile number on your phone",
    // No selfie in the car: the phone takes it once parked.
    photoVerificationRequired => "Can't go online: take a quick selfie on your phone",
    photoVerificationPending => isPhotoUnderReview
        ? "Can't go online: your photo is being reviewed"
        : "Can't go online: finish the selfie on your phone",
    photoVerificationSuspended => "Can't go online: photo check, contact support",
    _ => message,
  };

  /// The server's own "…go online again at <time>." sentence: replaced by
  /// the app's local-time one.
  static final _serverWhen =
      RegExp(r'\s*You can go online again at .*$');

  /// The 403 body as a refusal. [formatTime] renders HOS_REST_REQUIRED's
  /// `can_go_online_at` (it returns null when the time is missing/bad);
  /// [formatDayTime] HOS_WEEKLY_LIMIT's, which can be days away (falls back
  /// to [formatTime]).
  factory GoOnlineRefusal.forbidden(
    String body, {
    String? Function(Object? at)? formatTime,
    String? Function(Object? at)? formatDayTime,
  }) {
    dynamic detail;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) detail = decoded['detail'];
    } catch (_) {}
    if (detail is String && detail.trim().isNotEmpty) {
      return GoOnlineRefusal(detail.trim());
    }
    if (detail is Map) {
      final code = detail['code']?.toString();
      final raw = detail['message']?.toString().trim() ?? '';
      if (code == hosRestRequired) {
        final when = formatTime?.call(detail['can_go_online_at']);
        final text = raw.isEmpty ? generic : raw;
        return GoOnlineRefusal(
          when == null ? text : '$text You can go online at $when.',
          code: code,
        );
      }
      if (code == hosWeeklyLimit) {
        final when =
            (formatDayTime ?? formatTime)?.call(detail['can_go_online_at']);
        final text = raw.isEmpty
            ? "You've reached the weekly on-duty limit."
            : raw;
        if (when == null) return GoOnlineRefusal(text, code: code);
        final head = text.replaceFirst(_serverWhen, '');
        return GoOnlineRefusal(
          '$head You can go online again at $when.',
          code: code,
        );
      }
      if (code == photoVerificationSuspended) {
        // Our own words by reason (the server's are one generic line).
        final reason = detail['reason']?.toString();
        return GoOnlineRefusal(
          reason == 'timeout' || reason == 'rejected' || raw.isEmpty
              ? photoSuspendedMessage(reason)
              : raw,
          code: code,
          reason: reason,
        );
      }
      final message = raw.isNotEmpty ? raw : (_fallbacks[code] ?? generic);
      if (code == photoVerificationRequired ||
          code == photoVerificationPending) {
        final id = detail['verification_id']?.toString() ?? '';
        final status = detail['status']?.toString() ?? '';
        return GoOnlineRefusal(
          message,
          code: code,
          verificationId: id.isEmpty ? null : id,
          verificationStatus: status.isEmpty
              ? (code == photoVerificationRequired ? 'challenged' : null)
              : status,
          expiresAt: DateTime.tryParse(
            detail['expires_at']?.toString() ?? '',
          )?.toUtc(),
        );
      }
      return GoOnlineRefusal(message, code: code);
    }
    return const GoOnlineRefusal(generic);
  }

  @override
  String toString() => 'GoOnlineRefusal($code: $message)';
}
