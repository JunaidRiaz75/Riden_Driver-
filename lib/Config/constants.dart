// API Configuration

class ApiConstants {
  // Python FastAPI Backend - Update this URL to your server
  //
  // ⚠️  Cloud Run returns 403 if "Allow unauthenticated" is NOT enabled.
  //     Fix: gcloud run services add-iam-policy-binding ridenapi \
  //            --region=northamerica-northeast1 \
  //            --member="allUsers" \
  //            --role="roles/run.invoker"
  //
  // --- OPTION A: Google Cloud Run (staging) ---
  // static const String baseUrl =
  //     'https://driver-passenger-api-staging-900179683499.northamerica-northeast1.run.app/auth';

  // ARSB (AI Ride Supervisor Bot) — M-01 live telemetry ingest. One JSON
  // frame per second while a ride is active (arsb_telemetry_service.dart).
  // Build-time override: --dart-define=RIDEN_ARSB_TELEMETRY_WS=… ; an EMPTY
  // value turns ARSB telemetry off (staging/test builds must never stream
  // test rides into the live supervisor).
  static const String arsbTelemetryWs = String.fromEnvironment(
    'RIDEN_ARSB_TELEMETRY_WS',
    defaultValue: 'wss://arsb-m01-jlctkquvna-nn.a.run.app/ws/telemetry',
  );
  // ARSB M-02 — voice interface. The check-in socket is opened per ride as
  // `…/ws/checkin?ride_id=<id>` with the driver's access JWT in an
  // `Authorization: Bearer` header (never in the URL); CHECK_IN_REQUEST /
  // NUDGE / COACHING / GEOFENCE_ALERT come down it and the driver's spoken
  // reply goes up (arsb_ws_service.dart).
  // --dart-define=RIDEN_ARSB_CHECKIN_WS=… ; empty = voice check-ins off.
  static const String arsbM02CheckinWs = String.fromEnvironment(
    'RIDEN_ARSB_CHECKIN_WS',
    defaultValue: 'wss://arsb-m02-jlctkquvna-nn.a.run.app/ws/checkin',
  );
  //
  // --- OPTION B: Riden Nexus backend (local dev) ---
  // Host per platform: iOS simulator/desktop → 127.0.0.1 · Android emulator →
  // 10.0.2.2 · physical device → your Mac's LAN IP (e.g. 192.168.x.x).
  //
  // Currently active: Google Cloud Run (production). Keep the /auth suffix —
  // auth endpoints use it directly; /driver, /stripe, /otp, /complaints strip it
  // via baseUrl.replaceAll('/auth', '').
  //
  // Server host, chosen at build time (default: production). For a staging
  // build: --dart-define=RIDEN_API_HOST=https://driver-passenger-api-staging-900179683499.northamerica-northeast1.run.app
  // (no /auth). Everything else — REST, the driver socket, file URLs — is
  // derived from baseUrl. A trailing "/" in the define is dropped: a build
  // made with ".../" sent "//ws/driver/…" and its socket was refused
  // (2026-12-04), so the address is normalised here rather than trusted.
  static const String _apiHostDefine = String.fromEnvironment(
    'RIDEN_API_HOST',
    defaultValue:
        'https://driver-passenger-api-900179683499.northamerica-northeast1.run.app',
  );
  static final String apiHost = normaliseApiHost(_apiHostDefine);
  static final String baseUrl = '$apiHost/auth';

  /// Trims spaces and any trailing slashes ("https://x/" → "https://x").
  static String normaliseApiHost(String host) =>
      host.trim().replaceFirst(RegExp(r'/+$'), '');

  /// True when this build talks to a server other than production.
  static bool get isNonProduction => !apiHost.contains(
    'driver-passenger-api-900179683499.northamerica-northeast1',
  );

  // Auth & Registration
  static final String registerEndpoint = '$baseUrl/register';
  static final String loginEndpoint = '$baseUrl/login';
  static final String logoutEndpoint = '$baseUrl/logout';
  // GET ?email=... -> {methods: [password, google, apple, phone_otp]}
  // (empty for no account). Public, unauthenticated — lets sign-in hide the
  // password field for an account that has none, before a login attempt ever
  // fails with a confusing "Invalid credentials".
  static String get loginMethodsEndpoint => '$baseUrl/login-methods';
  // POST /auth/refresh {refresh_token} → {access_token, refresh_token, expires_in}.
  // (Was /auth/token/refresh, which never existed → 404 → the app re-logged in
  // with a password it had saved in plain SharedPreferences.)
  static String get refreshTokenEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/auth/refresh';
  // Password reset step 2: the emailed code → a short-lived reset_token.
  static String get verifyResetOtpEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/auth/verify-reset-otp';
  // Driver-scoped live snapshot of one ride (status, passenger, vehicle, eta).
  static String driverRideLiveEndpoint(String rideId) =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/$rideId/live';
  // Phase K Item 5: which pickup route the driver picked (fastest vs avoid
  // U-turn) — enums and minutes only, never coordinates.
  static String driverRouteOptionEndpoint(String rideId) =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/$rideId/route-option';
  // The route the driver's app drew for the live leg (shared with the rider).
  static String driverRideRouteEndpoint(String rideId) =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/$rideId/route';
  // Google's live traffic along a route (for colouring the driver's line).
  static String get driverRouteTrafficEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/route-traffic';
  // Driver cancels an accepted / arrived ride (backend re-matches the rider).
  // Driver passes on an offer; the matcher re-offers it immediately.
  static String declineRideEndpoint(String rideId) =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/$rideId/decline';
  // Extra stops on a ride: mark arrival at / departure from stop [index].
  static String driverStopArriveEndpoint(String rideId, int index) =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/$rideId/stops/$index/arrive';
  static String driverStopDepartEndpoint(String rideId, int index) =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/$rideId/stops/$index/depart';
  // Id-based twins (API feat/trip-stops-issues): arrive | depart | skip
  // ({reason}). An older server answers 404/405 here and the app falls back
  // to the index routes above (skip has no index route on older servers).
  static String driverStopByIdEndpoint(
    String rideId,
    String stopId,
    String action,
  ) =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/$rideId/stops/by-id/$stopId/$action';
  static String driverStopSkipEndpoint(String rideId, int index) =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/$rideId/stops/$index/skip';
  // In-trip issue reports: POST {category, description?, urgent?, latitude?,
  // longitude?} -> TripIssueView; GET lists this driver's reports on the ride.
  static String driverRideIssuesEndpoint(String rideId) =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/$rideId/issues';
  // GET ?role=driver -> [{value, label, severity}]
  static String get tripIssueCategoriesEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/trip-issues/categories';
  // GET ?limit=20 -> {items: [TripIssueView]}
  static String get myTripIssuesEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/trip-issues/mine';
  // Scheduled rides drivers can reserve (404 while the server has
  // SCHEDULED_RESERVATIONS_ENABLED off). GET ?day=YYYY-MM-DD ->
  // {items: [ScheduledRow], paused_until?, strikes, max_reservations}.
  static String get driverScheduledRidesEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/scheduled';
  // GET -> {items: [ScheduledRow]}: this driver's upcoming reservations.
  static String get driverScheduledMineEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/scheduled/mine';
  // POST -> ScheduledRow (409 {code, message}); DELETE -> {released, strike}.
  static String driverReserveRideEndpoint(String rideId) =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/$rideId/reserve';
  // Ride Bonus + Driver Referral (404 on older servers): GET ->
  // {ride_bonus: {...}|null, referral: {...}|null}.
  static String get driverRewardsEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/drivers/rewards';
  // Messages from Riden staff (2026-12-10; 404 on older servers): GET ->
  // {items: [message]} unresolved, oldest first.
  static String get driverStaffMessagesEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/drivers/me/staff-messages';
  // POST {result: shown|later|action|reply} -> message.
  static String driverStaffMessageAckEndpoint(String id) =>
      '${baseUrl.replaceAll('/auth', '')}/drivers/me/staff-messages/${Uri.encodeComponent(id)}/ack';
  // POST {code} -> {ok: true}; errors detail {code: REFERRAL_*, message}.
  static String get driverReferralClaimEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/drivers/referral/claim';
  // Ask the rider to meet nearby (Part D): POST {lat,lng,road,reason,note}.
  static String driverPickupMoveEndpoint(String rideId) =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/$rideId/pickup-move';
  // The server's hazards + safer spot for the ride's pickup.
  static String driverPickupMoveSuggestEndpoint(String rideId) =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/$rideId/pickup-move/suggest';
  static String driverCancelRideEndpoint(String rideId) =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/$rideId/cancel';
  // Passenger no-show after the wait at the pickup (404 while the server has
  // NO_SHOW_ENABLED off; 409 no_show_too_early {seconds_left}).
  static String driverNoShowEndpoint(String rideId) =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/$rideId/no-show';
  // Idle-driver position for the matcher while online and not on a trip.
  static String get presenceHeartbeatEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/presence/heartbeat';
  // Driver-wide realtime channel (ride offers, calls, chat nudges).
  static String driverWsUrl(String driverId, String token) =>
      '${baseUrl.replaceFirst('https://', 'wss://').replaceFirst('http://', 'ws://').replaceAll('/auth', '')}/ws/driver/$driverId?token=$token';
  static final String forgotPasswordEndpoint = '$baseUrl/forgot-password';
  static final String resetPasswordEndpoint = '$baseUrl/reset-password';
  static final String changePasswordEndpoint = '$baseUrl/change-password';

  // Account recovery (pre-login, no JWT): a driver locked out of their
  // phone/email reaches these from the sign-in screen, not a session. Email
  // is verified first — POST .../email/send {email} then .../email/verify
  // {email, code} -> {recovery_token, expires_in: 1800} — then phone is an
  // optional extra step that needs that token — POST .../phone/verify
  // {recovery_token, phone, id_token} -> a refreshed {recovery_token,
  // expires_in, phone}. The request form always works, with or without a
  // token, and always ends in a human reviewing it (admin panel), never an
  // automatic login.
  static String get accountRecoveryBaseUrl =>
      '${baseUrl.replaceAll('/auth', '')}/auth/recovery';
  static String get recoveryEmailSendEndpoint =>
      '$accountRecoveryBaseUrl/email/send';
  static String get recoveryEmailVerifyEndpoint =>
      '$accountRecoveryBaseUrl/email/verify';
  static String get recoveryPhoneVerifyEndpoint =>
      '$accountRecoveryBaseUrl/phone/verify';
  static String get recoveryRequestsEndpoint =>
      '$accountRecoveryBaseUrl/requests';

  // OTP Endpoints
  static String get otpBaseUrl => '${baseUrl.replaceAll('/auth', '')}/otp';
  static String get sendOtpEndpoint => '$otpBaseUrl/send';
  static String get verifyOtpEndpoint => '$otpBaseUrl/verify';
  static String get socialLoginEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/auth/social-login';
  // A Google/Apple sign-in answered `phone_registration_required` (an account
  // with no mobile number): POST {phone_registration_token, phone, id_token}
  // with a Firebase phone-auth ID token for that number returns the session.
  static String get completePhoneRegistrationEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/auth/complete-phone-registration';
  // MFA step-up after a login answered {mfa_required, mfa_token, mfa_type}
  // or {mfa_required, mfa_token, mfa_methods}. Phone OTP submits a Firebase
  // phone-auth id_token; device metadata also identifies trusted devices.
  static String get verifyDeviceEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/auth/verify-device';
  // Email fallback is sent only after the driver selects it for this challenge.
  static String get sendDeviceEmailEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/auth/send-device-email';
  // Verification also records this device as trusted.
  static String get verifyDeviceEmailEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/auth/verify-device-email';
  // One-time city + photo for a driver profile created by cross-role
  // auto-enrol (a sign-in said needs_driver_onboarding): POST {city,
  // profile_picture}.
  static String get completeDriverEnrollmentEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/auth/complete-driver-enrollment';
  // Public, unauthenticated privacy switches (behavioral_analytics_enabled).
  // DeviceController reads it before collecting any device signal.
  static String get clientFlagsEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/config/client-flags';
  // Email verification — driver clicks a Firebase-emailed link, then the app
  // sends the refreshed Firebase ID token here to confirm it server-side.
  static String get verifyEmailEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/auth/verify-email';
  // Backend generates the Firebase verification link itself (Admin SDK) and
  // mails it via its own SMTP instead of Firebase's default sender — no
  // body; the address is whatever this account already has on file.
  static String get sendVerificationEmailEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/auth/send-verification-email';

  // Driver Profile & Bank Management (Consolidated)
  // Real profile fetch — shared across driver/passenger, scoped by JWT.
  static String get getDriverProfileEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/users/me';
  // POST /users/me/phone {phone, id_token}: sets AND verifies the account's
  // mobile number with the Firebase ID token of a phone-auth sign-in for it.
  static String get usersMePhoneEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/users/me/phone';
  // PUT /drivers/profile {first_name, last_name, email, phone, gender, profile_picture}
  static String get updateDriverProfileEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/drivers/profile';
  // Gated fields (name/email/phone/license/market) go into a pending request
  // instead of applying immediately: GET lists outstanding ones, DELETE cancels one.
  static String get driverProfileChangeRequestsEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/drivers/profile/change-requests';
  static String get profilePhotoUploadEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/uploads/profile-photo';
  // One-use ticket the signup photo upload carries (404 on older APIs).
  static String get profilePhotoTicketEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/uploads/profile-photo/ticket';
  static String get driverDocumentsUploadEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/drivers/documents';
  // Per-driver upload checklist with review status: GET /drivers/documents/checklist
  static String get driverDocumentsChecklistEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/drivers/documents/checklist';
  // Instant photo-quality check for one slot, before the upload (Phase K
  // Item 4): POST /drivers/documents/check (multipart file + document_type).
  static String get driverDocumentCheckEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/drivers/documents/check';
  // A server path such as `/uploads/...?exp=&sig=` (signed, no auth header
  // needed) as a full URL; absolute URLs are returned as they are.
  static String fileUrl(String path) => path.startsWith('http')
      ? path
      : '${baseUrl.replaceAll('/auth', '')}${path.startsWith('/') ? '' : '/'}$path';
  // Admin-issued ad-hoc (re-)upload requests, e.g. after a document is
  // rejected or expires: GET /drivers/documents/requests
  static String get driverDocumentRequestsEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/drivers/documents/requests';

  // Account deletion — step 1 re-authenticates (password or a fresh Firebase
  // phone id_token) and returns a 10-minute deletion_token; step 2 confirms
  // with that token, starting a 30-day grace period during which any
  // successful login cancels it.
  static String get deleteAccountVerifyEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/users/me/delete/verify';
  static String get deleteAccountEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/users/me/delete';

  // Markets (public, unauthenticated — used pre-signup for the city picker
  // and its document-requirements preview).
  // In-app notification feed (the bell). Server-owned and paginated; the
  // local activity log in NotificationController is merged on top of it.
  static String get notificationsEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/notifications';
  static String get markAllNotificationsReadEndpoint =>
      '$notificationsEndpoint/read-all';
  static String markNotificationReadEndpoint(String id) =>
      '$notificationsEndpoint/$id/read';

  static String get marketsEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/markets';
  static String marketDocumentRequirementsEndpoint(String marketId) =>
      '$marketsEndpoint/$marketId/document-requirements';

  // Jurisdictions (public, unauthenticated): the provinces/states open for
  // driver sign-up, and the paperwork each one asks for. Older servers
  // answer 404 here; sign-up then falls back to the city picker.
  static String get jurisdictionsEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/jurisdictions';
  static String jurisdictionDocumentsEndpoint(String jurisdictionId) =>
      '$jurisdictionsEndpoint/$jurisdictionId/document-requirements';

  // Complaint Endpoints (FastAPI /driver/complaints)
  static String get complaintsBaseUrl =>
      '${baseUrl.replaceAll('/auth', '')}/driver/complaints';
  static String get createComplaintEndpoint => complaintsBaseUrl;
  static String get listComplaintsEndpoint => complaintsBaseUrl;
  static String complaintDetailsEndpoint(String id) => '$complaintsBaseUrl/$id';
  static String updateComplaintEndpoint(String id) => '$complaintsBaseUrl/$id';
  static String deleteComplaintEndpoint(String id) => '$complaintsBaseUrl/$id';
  static String uploadComplaintAttachmentEndpoint(String id) =>
      '$complaintsBaseUrl/$id/attachments';
  static String complaintMessagesEndpoint(String id) =>
      '$complaintsBaseUrl/$id/messages';

  // Vehicle Endpoints
  static String get driverVehicleEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/driver/vehicle';
  // DELETE removes exactly this vehicle (the bare route removes the primary).
  static String driverVehicleByIdEndpoint(String id) =>
      '${baseUrl.replaceAll('/auth', '')}/driver/vehicle/$id';
  static String get activateVehicleEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/driver/vehicle/activate';
  static String get deactivateVehicleEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/driver/vehicle/deactivate';
  // Per-vehicle garage actions (the bare routes above only ever touch the
  // primary car). PUT driverVehicleByIdEndpoint edits one car.
  static String activateVehicleByIdEndpoint(String id) =>
      '${baseUrl.replaceAll('/auth', '')}/driver/vehicle/$id/activate';
  static String deactivateVehicleByIdEndpoint(String id) =>
      '${baseUrl.replaceAll('/auth', '')}/driver/vehicle/$id/deactivate';
  // Driver SOS (raises the Riden safety team, not just 911): on a ride
  // POST /driver-rides/{id}/sos, else POST /sos/report.
  static String driverRideSosEndpoint(String rideId) =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides/$rideId/sos';
  static String get sosReportEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/sos/report';
  // Driver SOS program (DESIGN.md §3.1): one incident the driver can follow,
  // cancel as a false alarm, mark safe and stream their location into. Older
  // servers answer 404/405 here; the app then falls back to the two above.
  static String get driverSosEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/driver/sos';
  static String get driverSosActiveEndpoint => '$driverSosEndpoint/active';
  static String driverSosLocationEndpoint(String id) =>
      '$driverSosEndpoint/$id/location';
  static String driverSosCancelEndpoint(String id) =>
      '$driverSosEndpoint/$id/cancel';
  static String driverSosSafeEndpoint(String id) =>
      '$driverSosEndpoint/$id/safe';
  static String driverSosEmergencyCallEndpoint(String id) =>
      '$driverSosEndpoint/$id/emergency-call';
  // A phone number for Riden support, if one is configured for this build
  // (--dart-define=RIDEN_SUPPORT_PHONE=+1...). None is published today, so the
  // SOS screen's "Call Riden support" button only appears when this is set.
  static const String supportPhone = String.fromEnvironment(
    'RIDEN_SUPPORT_PHONE',
    defaultValue: '',
  );
  // The driver's own insurance record + certificate PDF.
  static String get driverInsuranceCertificateEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/drivers/insurance-certificate';
  static String makePrimaryVehicleEndpoint(String id) =>
      '${baseUrl.replaceAll('/auth', '')}/driver/vehicle/$id/make-primary';
  // Driver's personal "Primary Car" preference — cosmetic only, independent
  // of make-primary above (which drives ride dispatch).
  static String makePreferredVehicleEndpoint(String id) =>
      '${baseUrl.replaceAll('/auth', '')}/driver/vehicle/$id/make-preferred';
  // Multi-vehicle garage + per-vehicle paperwork (vehicle documents are
  // requested per vehicle, only once one exists — see the backend's
  // VehicleDocumentService).
  static String get myVehiclesAllEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/driver/vehicle/all';
  static String vehicleDocumentsChecklistEndpoint(String vehicleId) =>
      '${baseUrl.replaceAll('/auth', '')}/driver/vehicle/$vehicleId/documents/checklist';
  static String vehicleDocumentUploadEndpoint(
    String vehicleId,
    String docType,
  ) =>
      '${baseUrl.replaceAll('/auth', '')}/driver/vehicle/$vehicleId/documents/$docType';
  // Public catalog of ride types (Economy, SUV, …) — drives the add-vehicle
  // car-type dropdown. Shared with the passenger app's car-select sheet.
  static String get rideTypesEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/rides/products';
  // Driver Rides Endpoints
  static String get driverRidesBaseUrl =>
      '${baseUrl.replaceAll('/auth', '')}/driver-rides';
  static String get availableRidesEndpoint => '$driverRidesBaseUrl/available';
  static String acceptRideEndpoint(String rideId) =>
      '$driverRidesBaseUrl/$rideId/accept';
  // Wrong-car swap: the driver who typed another rider's PIN takes that trip
  // (confirm); the driver whose rider left is offered the other car's rider
  // (accept / decline).
  // The server-fed ARSB cards for the driver (next ride / Thrust / brief /
  // anomaly): `{"cards": [...]}`.
  static String get driverCardsEndpoint =>
      '${baseUrl.replaceAll('/auth', '')}/drivers/me/cards';
  static String get swapOfferEndpoint => '$driverRidesBaseUrl/swap-offer';
  static String swapConfirmEndpoint(String rideId) =>
      '$driverRidesBaseUrl/$rideId/swap/confirm';
  static String swapAcceptEndpoint(String rideId) =>
      '$driverRidesBaseUrl/$rideId/swap/accept';
  static String swapDeclineEndpoint(String rideId) =>
      '$driverRidesBaseUrl/$rideId/swap/decline';
  static String arrivedRideEndpoint(String rideId) =>
      '$driverRidesBaseUrl/$rideId/arrived';
  static String startRideEndpoint(String rideId) =>
      '$driverRidesBaseUrl/$rideId/start';
  static String completeRideEndpoint(String rideId) =>
      '$driverRidesBaseUrl/$rideId/complete';
  static String endRideEarlyEndpoint(String rideId) =>
      '$driverRidesBaseUrl/$rideId/end-early';
  // Real Activities-sheet data source: GET ?filter=all|active|completed|cancelled&page&limit
  static String get driverActivitiesEndpoint =>
      '$driverRidesBaseUrl/activities';
  static String get driverRatingEndpoint => '$driverRidesBaseUrl/rating';
  // Way Bill sheet data source: ride + driver + passenger details for one ride.
  static String driverWaybillEndpoint(String rideId) =>
      '$driverRidesBaseUrl/$rideId/waybill';
  // Earnings sheet data source: GET ?period=weekly|monthly&offset=
  static String get driverEarningsEndpoint => '$driverRidesBaseUrl/earnings';
  // Home-header earning card data source: GET ?tz=<IANA timezone> — one call
  // returning today/weekly/monthly/yearly totals together, instead of one
  // request per period.
  static String get driverEarningsOverviewEndpoint =>
      '$driverRidesBaseUrl/earnings/overview';
  // Payout History data source: GET ?sort&start_date&end_date&status&page&limit
  static String get driverPayoutsBaseUrl =>
      '${baseUrl.replaceAll('/auth', '')}/driver-payouts';
  static String driverPayoutDetailEndpoint(String payoutId) =>
      '$driverPayoutsBaseUrl/$payoutId';
  // Live tracking: driver pushes GPS pings during the ride.
  static String driverLocationEndpoint(String rideId) =>
      '$driverRidesBaseUrl/$rideId/location';
  // Live ETA and distance from the driver's current position to the next
  // target (pickup while approaching, destination after pickup).
  static String driverLiveRideEndpoint(String rideId) =>
      '$driverRidesBaseUrl/$rideId/live';
  // Global driver-location store (not ride-scoped): POST /tracking/driver-location {lat,lng}
  static String get trackingDriverLocationEndpoint =>
      '$_apiRoot/tracking/driver-location';
  // GET /rides/{ride_id} — used to detect passenger-side cancellation while
  // a ride is accepted/in progress (RideResponse.status == 'cancelled').
  static String rideDetailEndpoint(String rideId) => '$_apiRoot/rides/$rideId';

  // Ride Chat (REST) — base has no /auth prefix
  static String get _apiRoot => baseUrl.replaceAll('/auth', '');
  static String rideMessagesEndpoint(String rideId) =>
      '$_apiRoot/rides/$rideId/messages';
  static String rideMessagesReadEndpoint(String rideId) =>
      '$_apiRoot/rides/$rideId/messages/read';
  static String rideMessagesTypingEndpoint(String rideId) =>
      '$_apiRoot/rides/$rideId/messages/typing';

  // Lost & found on a finished trip: GET/POST, and /photo for a picture.
  static String lostFoundEndpoint(String rideId) =>
      '$_apiRoot/rides/$rideId/lost-found';

  // Lost-item chat (a passenger reported something left in the car; the
  // driver and passenger chat in-app, no phone numbers): GET the thread,
  // POST a message, POST resolve. Messages are SENT here and RECEIVED over
  // Firebase Realtime Database (read-only for clients).
  static String lostItemEndpoint(String rideId) =>
      '$_apiRoot/rides/$rideId/lost-item';
  static String lostItemMessageEndpoint(String rideId) =>
      '$_apiRoot/rides/$rideId/lost-item/message';
  static String lostItemResolveEndpoint(String rideId) =>
      '$_apiRoot/rides/$rideId/lost-item/resolve';
  // Mints a Firebase CUSTOM token (uid = platform user id) for the RTDB listener.
  static String get lostItemFirebaseTokenEndpoint =>
      '$_apiRoot/lost-item/firebase-token';

  // ARSB voice check-ins are opt-in (PIPEDA): GET returns the driver's answer,
  // POST {given, locale} records it. Nothing is recorded or sent to M-02
  // until it says given:true.
  static String get voiceConsentEndpoint =>
      '$_apiRoot/drivers/me/voice-consent';

  // Phase J class-upgrade opt-out (API #211): GET → {accept_class_upgrades,
  // class_upgrade_fallback_enabled}; PUT {accept_class_upgrades}. 404 on
  // servers that predate it (the Settings row is then hidden).
  static String get dispatchPreferencesEndpoint =>
      '$_apiRoot/drivers/me/dispatch-preferences';

  // Pickup-PIN preference: GET/PUT → {enabled: bool}. 404 on servers that
  // predate it (the Settings row is then hidden).
  static String get pickupPinPreferenceEndpoint =>
      '$_apiRoot/drivers/me/pickup-pin';

  // K0-1 driver activation (the app's only source for "approved"): GET →
  // {verification_status, can_go_online, steps[], next_step, message,
  // rejection_reason?}. 404 on servers that predate it: treated as not
  // approved — never inferred from /users/me.is_verified.
  static String get driverActivationStatusEndpoint =>
      '$_apiRoot/drivers/me/activation-status';

  // Post-drive safety report (ARSB M-05): GET → {ready, retry_after_s, …}.
  static String driveReportEndpoint(String rideId) =>
      '$_apiRoot/rides/$rideId/drive-report';

  // Ride Chat realtime WebSocket: wss://<host>/ws/rides/{id}?token=<jwt>
  static String get _wsRoot => baseUrl
      .replaceFirst('https://', 'wss://')
      .replaceFirst('http://', 'ws://')
      .replaceAll('/auth', '');
  static String rideChatWsUrl(String rideId, String token) =>
      '$_wsRoot/ws/rides/$rideId?token=$token';

  /// The JWT as an `Authorization: Bearer` header for the main-API sockets
  /// (/ws/driver, /ws/rides), sent ALONGSIDE the `?token=` query parameter:
  /// servers from before the header change read only the query, newer ones
  /// take the header first. dart:io WebSocket.connect sends headers on iOS
  /// and Android. Drop ?token= once every server reads the header.
  static Map<String, dynamic> wsAuthHeaders(String token) =>
      token.isEmpty ? const {} : {'Authorization': 'Bearer $token'};

  // Support Chat (REST) — ticket-based, resolved from the JWT, NOT
  // ride-scoped. This is what the admin support portal actually reads from.
  static String get supportTicketEndpoint => '$_apiRoot/support/ticket';
  static String get supportMessagesEndpoint => '$_apiRoot/support/messages';
  static String get supportMessagesReadEndpoint =>
      '$_apiRoot/support/messages/read';
  static String get supportRequestHumanEndpoint =>
      '$_apiRoot/support/request-human';
  static String get supportMessagesTypingEndpoint =>
      '$_apiRoot/support/messages/typing';

  // Calls (REST): start with {ride_id}; accept/reject/end with {call_id}
  static String get callStartEndpoint => '$_apiRoot/calls/start';
  static String get callAcceptEndpoint => '$_apiRoot/calls/accept';
  static String get callRejectEndpoint => '$_apiRoot/calls/reject';
  static String get callEndEndpoint => '$_apiRoot/calls/end';
  // Callee polls this for a ringing call (backend must add GET /calls/incoming).
  static String get callIncomingEndpoint => '$_apiRoot/calls/incoming';
  // Mute/speaker toggle sync: POST {muted?, speaker?} — omit a field to leave as-is.
  static String callStateEndpoint(String callId) =>
      '$_apiRoot/calls/$callId/state';
  // Mints a short-lived Agora RTC token scoped to this call's channel
  // (backend must add POST /calls/{call_id}/rtc-token — see CallAudioService).
  static String callRtcTokenEndpoint(String callId) =>
      '$_apiRoot/calls/$callId/rtc-token';

  /// Agora App ID (safe to ship client-side — unlike the App Certificate,
  /// this alone can't authenticate a channel join once token auth is on).
  static const String agoraAppId = 'e78ebde76c9d42eb918607c0df582146';

  // FCM: register this device's push token so the backend can send pushes.
  static String get deviceTokenEndpoint =>
      '$_apiRoot/notifications/device-token';
  // Logout: POST {token} drops this phone's token for the signed-in account.
  static String get fcmUnregisterEndpoint => '$_apiRoot/fcm/unregister';

  // Terms & Conditions: GET status (gate check) / POST accept.
  static String get termsStatusEndpoint => '$_apiRoot/users/me/terms-status';
  static String get termsAcceptEndpoint => '$_apiRoot/users/me/terms/accept';

  // FAQs (public, no market scoping): GET /faqs/categories, GET /faqs?role=&language=
  static String get faqCategoriesEndpoint => '$_apiRoot/faqs/categories';
  static String get faqsEndpoint => '$_apiRoot/faqs';

  // Legal documents: GET /legal/{doc_type}?market_id=&language=
  static String legalDocumentEndpoint(String docType) =>
      '$_apiRoot/legal/$docType';

  // Review Endpoints
  // New ride-scoped review: POST /rides/{ride_id}/reviews {rating, comment}
  static String rideReviewEndpoint(String rideId) =>
      '$_apiRoot/rides/$rideId/reviews';
  static String userRatingSummaryEndpoint(String userId) =>
      '$_apiRoot/users/$userId/reviews/summary';

  // Timeouts
  static const Duration connectTimeout = Duration(seconds: 30);
  static const Duration receiveTimeout = Duration(seconds: 30);
}
