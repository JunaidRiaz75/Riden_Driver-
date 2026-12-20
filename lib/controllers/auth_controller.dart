import 'package:riden_driver_app/utils/backend_id.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart'
    show kDebugMode, kIsWeb, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import '../utils/image_type.dart';
import '../utils/profile_photo_ticket.dart';
import '../utils/profile_photo_update.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/utils/document_upload.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/auth/phone_verification.dart';
import 'package:riden_driver_app/auth/sign_in_screen.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/controllers/device_controller.dart';
import 'package:riden_driver_app/controllers/earning_controller.dart';
import 'package:riden_driver_app/controllers/location_controller.dart';
import 'package:riden_driver_app/controllers/menu_summary_controller.dart';
import 'package:riden_driver_app/controllers/notification_controller.dart';
import 'package:riden_driver_app/controllers/vehicle_controller.dart';
import 'package:riden_driver_app/services/arsb_session.dart';
import 'package:riden_driver_app/services/phone_verify_service.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/services/driver_sos.dart';
import 'package:riden_driver_app/services/fcm_service.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';
import 'package:riden_driver_app/services/hos_api.dart';
import 'package:riden_driver_app/services/smart_routing.dart';
import 'package:riden_driver_app/services/lost_item_firebase.dart';
import 'package:riden_driver_app/services/lost_item_inbox.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/services/driver_activation_service.dart';
import 'package:riden_driver_app/services/driver_rewards_repository.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_service.dart';
import 'package:riden_driver_app/utils/session_secrets.dart';
import 'package:riden_driver_app/utils/single_flight.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Diagnostics for the auth/session paths: debug builds only, so release
/// builds never write driver details or server bodies to the device log.
void _log(String message) {
  if (kDebugMode) debugPrint(message);
}

class AuthController extends GetxController {
  /// Stable install id for the trusted-device skip — minted once,
  /// persisted in SharedPreferences.
  static const _deviceIdKey = 'riden_device_id';

  Future<String> _deviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(_deviceIdKey);
    if (id == null || id.isEmpty) {
      final r = Random.secure();
      id = List.generate(
        16,
        (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      await prefs.setString(_deviceIdKey, id);
    }
    return id;
  }

  var userFirstName = ''.obs;
  var userLastName = ''.obs;
  var userEmail = ''.obs;
  var userFullName = ''.obs;
  var userPhone = ''.obs;
  var userGender = ''.obs;
  var userCity = ''.obs;

  /// The market_id resolved from the city picked at signup — set as soon as
  /// the city is chosen (before an account/token exists) and persisted so it
  /// survives the signup → OTP → Compliance screen hand-off even across an
  /// app restart in between. Drives GET /markets/{id}/document-requirements
  /// on the Compliance screen. Use [setDriverMarketId] to change it.
  var driverMarketId = ''.obs;
  var userAvatar = ''.obs;

  /// The driver's licence number, shown read-only on Account. The server
  /// writes it to the profile when the licence is approved; empty until then.
  var userLicenceNumber = ''.obs;
  var userRating = 0.0.obs;
  var totalReviews = 0.obs;

  /// Confirmed via the driver clicking a Firebase-emailed verification link
  /// — see [sendEmailVerificationLink] / [checkEmailVerification].
  var emailVerified = false.obs;

  /// The address Firebase actually confirmed. Kept separately because
  /// `userEmail` mirrors our own backend profile, which lags (or never
  /// changes) when the driver verifies a new address — comparing only against
  /// it left the Account screen showing "Verify Email" after a real success.
  var verifiedEmail = ''.obs;

  Future<void> setDriverMarketId(String id) async {
    driverMarketId.value = id;
    // Learn the market's currency (and timezone) as soon as it is known.
    unawaited(driverTimezone());
    try {
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('driver_market_id', id);
    } catch (_) {}
  }

  /// The `market_id` a /users/me body carries, or null when it has none
  /// (older servers, or a driver with no market yet).
  static String? profileMarketId(Map user) {
    final raw = user['market_id']?.toString().trim() ?? '';
    if (raw.isEmpty || raw == 'null') return null;
    return raw;
  }

  static ({String fullName, String? firstName, String? lastName})
  resolveProfileName({
    String? fullName,
    String? firstName,
    String? lastName,
    String? googleDisplayName,
  }) {
    final backendName = fullName?.trim().isNotEmpty == true
        ? fullName!.trim()
        : '${firstName ?? ''} ${lastName ?? ''}'.trim();
    final googleName = googleDisplayName?.trim() ?? '';
    if (googleName.isEmpty ||
        !{
          '',
          'new user',
          'new driver',
          'user',
          'driver',
        }.contains(backendName.toLowerCase())) {
      return (fullName: backendName, firstName: firstName, lastName: lastName);
    }

    final names = googleName.split(RegExp(r'\s+'));
    return (
      fullName: googleName,
      firstName: names.first,
      lastName: names.skip(1).join(' '),
    );
  }

  String? _googleIdentityDisplayName() {
    try {
      final user = _firebaseAuth.currentUser;
      if (user == null ||
          !user.providerData.any(
            (provider) => provider.providerId == 'google.com',
          )) {
        return null;
      }
      return user.displayName;
    } on FirebaseException catch (error) {
      _log('Could not read Google profile name: ${error.code}');
      return null;
    }
  }

  /// The driver's market id: the cached one, else whatever /users/me
  /// reports (one profile refresh per session, so a server that doesn't
  /// send the field isn't asked again on every call). Empty when neither
  /// knows.
  Future<String> ensureDriverMarketId() async {
    await ready;
    if (driverMarketId.value.isEmpty &&
        token.value.isNotEmpty &&
        !_marketIdLookedUp) {
      _marketIdLookedUp = true;
      await refreshProfile();
    }
    return driverMarketId.value;
  }

  bool _marketIdLookedUp = false;

  /// Set when a sign-in was answered with the phone step-up instead of a
  /// session (`{mfa_required: true, mfa_type: "phone_otp", mfa_token}` —
  /// the backend's device verification or account-takeover guard). The
  /// sign-in screens open DeviceCheckScreen, which redeems it at
  /// POST /auth/verify-device once Firebase has confirmed the account's
  /// phone ([completeDeviceCheck]). In memory only: the token is short-lived.
  final pendingDeviceCheck = Rxn<DeviceCheck>();

  /// Set when a Google / Apple sign-in was answered
  /// `phone_registration_required`: the account has no mobile number, so the
  /// server issues the session only once one is verified. The sign-in screens
  /// open PhoneVerifyGateScreen for it ([openDeviceCheckIfPending]), which
  /// redeems it with [completePhoneRegistration]. In memory only: the token
  /// lasts 10 minutes.
  final pendingPhoneRegistration = Rxn<PhoneRegistration>();

  /// Set when a sign-in found no account at all for what was typed
  /// (POST /auth/login or a login /otp/send answered 404). Not an error: the
  /// sign-in screens open sign-up with it filled in ([openSignUpIfNoAccount]
  /// in post_sign_in.dart). Holds the typed email / phone, never a password.
  final noAccountFor = RxnString();

  /// Account details captured by `/otp/send` for phone sign-in. The actual
  /// email is used by the recovery-email fallback; the hint is display-only.
  String lastPhoneLoginEmail = '';
  String lastPhoneLoginEmailHint = '';
  String lastPhoneLoginRecoveryToken = '';

  /// True while this driver profile still needs the one-time city + photo
  /// step (`needs_driver_onboarding` on a token response: a passenger
  /// account that signed in here and was auto-enrolled as a driver).
  /// Persisted so a restart can't skip it; cleared by
  /// [completeDriverEnrollment].
  var needsDriverOnboarding = false.obs;

  /// True while the account has no SMS-verified mobile number
  /// (`needs_phone_verification` on a token response or GET /users/me).
  /// Persisted so a restart can't skip it; checked before every other
  /// landing (PhoneVerifyGateScreen). Missing from an older server = false.
  var needsPhoneVerification = false.obs;

  /// Recovery token carried by a session response that also says the phone
  /// still needs verification. The account-recovery form uses this token
  /// before email/phone verification, so Google / Apple / email sign-in
  /// can offer the same support flow as a pending MFA challenge.
  String phoneVerificationRecoveryToken = '';

  var isLoggedIn = false.obs;
  var isLoading = false.obs;
  var token = ''.obs;
  var isApproved = false.obs;
  var hasVehicle = false.obs;
  var localProfileImagePath = ''.obs;
  var userId = ''.obs;
  var vehicleId = ''.obs;

  // Outstanding admin-approval requests for gated profile fields (name,
  // email, phone, license_number, market) — populated by fetchChangeRequests().
  var pendingChangeRequests = <Map<String, dynamic>>[].obs;

  // The latest request an admin turned down (with its review_note), shown on
  // the Account screen until the driver submits again or 14 days pass —
  // see [latestRejectedChangeRequest].
  final rejectedChangeRequest = Rxn<Map<String, dynamic>>();

  // Bank Details Observables (Stripe Payout)
  var accountHolderName = ''.obs;
  var bankName = ''.obs;
  var accountNumber = ''.obs;
  var routingNumber = ''.obs;
  var status = ''.obs;
  var isOnline = false.obs;

  // Firebase Auth variables
  // Lazy so the controller can be constructed before Firebase is configured
  // (e.g. on iOS until GoogleService-Info.plist is added).
  FirebaseAuth get _firebaseAuth => FirebaseAuth.instance;
  var verificationId = ''.obs;

  /// Resolves once loadUserData() finishes restoring session state from
  /// SharedPreferences — await this before reading isLoggedIn.value (etc)
  /// right at startup, since onInit() fires it without waiting and reading
  /// too early always sees the field's false/empty default.
  late final Future<void> ready = loadUserData();

  @override
  void onInit() {
    super.onInit();
    // Touch `ready` so loadUserData() actually starts now rather than only
    // on first access.
    // ignore: unnecessary_statements
    ready;
  }

  Future<void> loadUserData() async {
    final prefs = await SharedPreferences.getInstance();
    userFirstName.value = prefs.getString('first_name') ?? '';
    userLastName.value = prefs.getString('last_name') ?? '';
    userEmail.value = prefs.getString('user_email') ?? '';
    userFullName.value = prefs.getString('user_name') ?? '';
    userPhone.value = prefs.getString('user_phone') ?? '';
    userGender.value = prefs.getString('user_gender') ?? '';
    userAvatar.value = prefs.getString('user_avatar') ?? '';
    userCity.value = prefs.getString('user_city') ?? '';
    driverMarketId.value = prefs.getString('driver_market_id') ?? '';
    if (driverMarketId.value.isNotEmpty || userCity.value.isNotEmpty) {
      // After registration finishes: learn the market currency/timezone.
      Future.microtask(driverTimezone);
    }
    // One-time purge: an earlier build set this from an untyped profile field,
    // which marked drivers verified who never were. Those saved values cannot
    // be distinguished from genuine ones, so drop them all once and let the
    // next Firebase check re-derive the truth.
    if (!(prefs.getBool('email_verified_purged_v2') ?? false)) {
      await prefs.setBool('email_verified', false);
      await prefs.remove('verified_email');
      await prefs.setBool('email_verified_purged_v2', true);
    }
    emailVerified.value = prefs.getBool('email_verified') ?? false;
    verifiedEmail.value = prefs.getString('verified_email') ?? '';
    isLoggedIn.value = prefs.getBool('is_logged_in') ?? false;
    // Earlier builds kept the driver's password on the device for a silent
    // re-login; delete it (secure storage and the plain fallback) for good.
    await SessionSecrets.purgeSavedCredentials();
    // The access token lives in the keychain/keystore; a plain copy left by
    // an earlier build is moved there (and deleted) by this read.
    token.value = await SessionSecrets.read(SessionSecrets.accessToken);
    // Activation (K0-1). The old 'is_approved' cache was written from
    // /users/me.is_verified — true for every registered driver — so it is
    // ignored; DriverActivationService refreshes this from the server.
    isApproved.value = prefs.getBool(DriverActivationService.prefsKey) ?? false;
    hasVehicle.value = prefs.getBool('has_vehicle') ?? false;
    localProfileImagePath.value = prefs.getString('local_profile_image') ?? '';
    userId.value = prefs.getString('user_id') ?? '';
    vehicleId.value = prefs.getString('vehicle_id') ?? '';
    needsDriverOnboarding.value =
        prefs.getBool(_needsDriverOnboardingKey) ?? false;
    needsPhoneVerification.value =
        prefs.getBool(_needsPhoneVerificationKey) ?? false;
    phoneVerificationRecoveryToken = await SessionSecrets.read(
      SessionSecrets.phoneRecoveryToken,
    );

    // Load Bank details (Stripe Payout). The account/routing numbers are no
    // longer kept on the device — the bank sheet reads them (masked) from
    // the server — so purge any plain-text copy an earlier build saved.
    accountHolderName.value = prefs.getString('account_holder_name') ?? '';
    bankName.value = prefs.getString('bank_name') ?? '';
    await prefs.remove('account_number');
    await prefs.remove('routing_number');
    status.value = prefs.getString('status') ?? '';
    isOnline.value = prefs.getBool('is_online') ?? false;
    // Restored online state must re-apply the wakelock; setOnlineStatus isn't
    // called on this path.
    _applyScreenWakelock(isOnline.value);
    _log('✅ AuthController: Initialized - User logged in: ${isLoggedIn.value}');

    // Already-signed-in sessions (from before this fix) never ran
    // refreshProfile() at login time — catch them up now, without blocking
    // startup on the network round trip: awaiting it held `ready` (and the
    // splash screen) hostage to up to ~25 s of timeouts/retries on a bad
    // network, when everything it sets is a correction over the cached
    // values just restored above.
    if (isLoggedIn.value && token.value.isNotEmpty) {
      unawaited(refreshProfile());
    }
  }

  /// Sets the driver's online/offline status AND persists it, so a real
  /// process restart (Android killing this app in the background — e.g.
  /// while the driver is on the passenger app) can restore it on next
  /// launch instead of always resetting to Offline. Previously this flag
  /// was only ever mutated in-memory (car_bridge.dart), never saved.
  Future<void> setOnlineStatus(bool value) async {
    // Only log a real transition — the CarPlay bridge re-asserts the current
    // state, which would otherwise spam the activity log.
    final changed = isOnline.value != value;
    isOnline.value = value;
    if (changed) AppNotify.duty(value);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('is_online', value);
    } catch (_) {}
    await _applyScreenWakelock(value);
  }

  /// Holds the screen awake only while the driver is online.
  ///
  /// A working driver must never glance down at a black screen, and can't
  /// safely tap to wake while driving — but an idle, offline app has no reason
  /// to keep the display lit, and doing so all session was a real battery cost
  /// for no benefit.
  Future<void> _applyScreenWakelock(bool online) async {
    try {
      if (online) {
        await WakelockPlus.enable();
      } else {
        await WakelockPlus.disable();
      }
    } catch (e) {
      debugPrint('Wakelock unavailable: $e');
    }
  }

  /// GET /auth/login-methods?email=... — how that account signs in, so
  /// sign-in can hide the password field for one that has none (Google,
  /// Apple or phone-only) instead of letting it fail with a confusing
  /// "Invalid credentials". Public, unauthenticated. Empty on any failure —
  /// this check must never block a sign-in.
  Future<Set<String>> loginMethods(String email) async {
    try {
      final response = await http
          .get(
            Uri.parse(
              '${ApiConstants.loginMethodsEndpoint}?email=${Uri.encodeQueryComponent(email)}',
            ),
            headers: {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return {};
      final data = json.decode(response.body);
      final methods = data is Map ? data['methods'] : null;
      return methods is List ? methods.whereType<String>().toSet() : {};
    } catch (e) {
      _log('loginMethods error: $e');
      return {};
    }
  }

  Future<bool> login({required String email, required String password}) async {
    isLoading.value = true;
    pendingDeviceCheck.value = null;
    pendingPhoneRegistration.value = null;
    noAccountFor.value = null;
    try {
      _log('🚀 LOGIN: Attempting to reach ${ApiConstants.loginEndpoint}');
      final response = await http
          .post(
            Uri.parse(ApiConstants.loginEndpoint),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: json.encode(
              DeviceController.attach({
                'identifier': email,
                'password': password,
                // The backend refuses a passenger account signing in here —
                // one email is one side; this is what stops support chats
                // leaking between the two apps.
                'role': 'driver',
                'device_id': await _deviceId(),
                'platform': kIsWeb
                    ? 'web'
                    : (Platform.isIOS ? 'ios' : 'android'),
              }),
            ),
          )
          .timeout(const Duration(seconds: 20));

      // Status only: the body carries the session tokens and must never be
      // written to the device log.
      debugPrint('LOGIN RESPONSE: ${response.statusCode}');

      final data = json.decode(response.body);
      if (data is Map) {
        debugPrint(
          'LOGIN CHALLENGE FIELDS: '
          'mfa_required=${data['mfa_required']} '
          'mfa_email_available=${data['mfa_email_available']} '
          'mfa_type=${data['mfa_type']} '
          'mfa_method=${data['mfa_method']} '
          'mfa_methods=${data['mfa_methods']} '
          'has_mfa_token=${(data['mfa_token'] ?? '').toString().isNotEmpty}',
        );
      }

      // Handle a challenge before status-specific errors or session tokens:
      // APIs may use 202 (or another status) to signal MFA, and a challenge
      // must never be treated as a completed login.
      if (_isMfaRequired(data)) {
        return _beginDeviceCheck(
          data,
          phoneHint: _looksLikePhone(email) ? email : userPhone.value,
          emailAddress: email.contains('@') ? email : userEmail.value,
          finish: (tokens) => _startPasswordSession(tokens, identifier: email),
          resend: () async {
            await login(email: email, password: password);
          },
        );
      }

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final accessToken = (data['access_token'] ?? '').toString();
        if (accessToken.isEmpty) {
          RidenSnackbar.error(
            title: 'Error',
            message: 'Invalid response from server',
          );
          return false;
        }

        await _startPasswordSession(data as Map, identifier: email);
        RidenSnackbar.success(
          title: 'Success',
          message: 'Login successful',
          playFeedback: false,
        );
        return true;
      } else if (response.statusCode == 404) {
        // No account for this email / phone (a wrong password is a 400):
        // the sign-in screen sends the driver to sign-up instead.
        noAccountFor.value = email.trim();
        return false;
      } else {
        // Parse error from FastAPI detail field (can be string or list)
        String message = 'Login failed';
        final detail = data['detail'];
        if (detail is String) {
          message = detail;
        } else if (detail is List && detail.isNotEmpty) {
          message = detail.first['msg']?.toString() ?? message;
        } else if (data['message'] != null) {
          message = data['message'].toString();
        }
        RidenSnackbar.error(
          title: 'Login Failed (${response.statusCode})',
          message: message,
        );
        return false;
      }
    } catch (e) {
      // Log the REAL exception type and message for debugging
      _log('❌ LOGIN EXCEPTION TYPE: ${e.runtimeType}');
      _log('❌ LOGIN EXCEPTION: $e');

      // Only a genuine SocketException/DNS failure means the device
      // actually couldn't reach the server — that's the one case "check
      // your internet" is accurate. Everything else (a malformed/non-JSON
      // response, a timeout, a TLS error) is a different problem and was
      // previously shown with the same misleading message regardless,
      // which told a driver with a perfectly working connection to go
      // check their internet for what was actually a server-side issue.
      String title = 'Login Failed';
      String userMsg = 'Something went wrong. Please try again.';
      if (e is FormatException) {
        title = 'Server Error';
        userMsg =
            "The server sent back an unexpected response. This isn't an internet issue — please try again shortly or contact support if it persists.";
      } else {
        final errStr = e.toString().toLowerCase();
        if (errStr.contains('timeout') || errStr.contains('timed out')) {
          title = 'Request Timed Out';
          userMsg = 'Server may be slow or unreachable. Please try again.';
        } else if (errStr.contains('socketexception') ||
            errStr.contains('failed host lookup')) {
          title = 'No Internet Connection';
          userMsg = 'Cannot reach the server. Check your internet connection.';
        } else if (errStr.contains('handshake') ||
            errStr.contains('certificate')) {
          title = 'Secure Connection Failed';
          userMsg = 'Could not establish a secure connection to the server.';
        }
      }

      RidenSnackbar.error(title: title, message: userMsg);
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// Stores a password sign-in's session. The token response carries no user
  /// object (TokenResponse is only tokens + flags), so the name/phone/avatar
  /// saved here are placeholders that [refreshProfile] (GET /users/me)
  /// replaces straight away; approval likewise comes only from there.
  Future<void> _startPasswordSession(
    Map data, {
    required String identifier,
  }) async {
    final isEmail = identifier.contains('@');
    final placeholder = isEmail ? identifier.split('@')[0] : 'Driver';
    await saveUserData(
      // Replaced by the backend id in refreshProfile().
      id: identifier,
      firstName: placeholder,
      lastName: '',
      name: placeholder,
      email: isEmail ? identifier : '',
      phone: isEmail ? '' : identifier,
      avatar: '',
      authToken: data['access_token'].toString(),
      refreshToken: data['refresh_token']?.toString(),
      isApprvd: false,
      hasVeh: false,
    );
    await _captureOnboardingFlag(data);

    // The refresh token (POST /auth/refresh) renews the session. The password
    // is never kept on the device: when the refresh token is refused the
    // driver signs in again.

    await refreshProfile();
    _onSessionStarted();
  }

  /// Runs after every sign-in that stored a session (password, phone OTP,
  /// Google, Apple — including after the device step-up): now that the JWT
  /// is saved, register this device's FCM token so the backend can send
  /// ride-offer/call/SOS pushes even when the app is closed. Cold-start
  /// registration ran before any token existed and found nothing to send,
  /// and logout deleted the old FCM token. Never awaited, never throws.
  void _onSessionStarted() {
    try {
      unawaited(FCMService.registerToken());
    } catch (_) {}
  }

  static const _needsDriverOnboardingKey = 'needs_driver_onboarding';

  /// Every token response says whether this driver profile still needs the
  /// one-time city + photo step (see [needsDriverOnboarding]).
  Future<void> setNeedsDriverOnboarding(bool needed) async {
    needsDriverOnboarding.value = needed;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_needsDriverOnboardingKey, needed);
    } catch (_) {}
  }

  Future<void> _captureOnboardingFlag(Map data) async {
    await setNeedsDriverOnboarding(data['needs_driver_onboarding'] == true);
    // Every token response also says whether the mobile number still needs
    // its SMS check (missing on an older server: no).
    final recoveryToken = (data['recovery_token'] ?? data['mfa_token'] ?? '')
        .toString()
        .trim();
    phoneVerificationRecoveryToken = recoveryToken;
    if (recoveryToken.isEmpty) {
      await SessionSecrets.delete(SessionSecrets.phoneRecoveryToken);
    } else {
      await SessionSecrets.write(
        SessionSecrets.phoneRecoveryToken,
        recoveryToken,
      );
    }
    await setNeedsPhoneVerification(PhoneVerification.needsFromAuth(data));
  }

  static const _needsPhoneVerificationKey = 'needs_phone_verification';

  /// Sets and persists [needsPhoneVerification].
  Future<void> setNeedsPhoneVerification(bool needed) async {
    needsPhoneVerification.value = needed;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_needsPhoneVerificationKey, needed);
    } catch (_) {}
  }

  /// POST /users/me/phone accepted [phone] as verified: keep it as the
  /// account's number and lift the gate.
  Future<void> applyVerifiedPhone(String phone) async {
    if (phone.isNotEmpty) {
      userPhone.value = phone;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('user_phone', phone);
      } catch (_) {}
    }
    await setNeedsPhoneVerification(false);
  }

  static bool _looksLikePhone(String identifier) =>
      !identifier.contains('@') &&
      identifier.replaceAll(RegExp(r'[^0-9]'), '').length >= 7;

  static bool _isMfaRequired(Object? response) {
    if (response is! Map) return false;
    final value = response['mfa_required'];
    if (value == true ||
        (value is String && value.trim().toLowerCase() == 'true')) {
      return true;
    }
    final token = (response['mfa_token'] ?? '').toString().trim();
    if (token.isEmpty) return false;
    return response.containsKey('mfa_email_available') ||
        response.containsKey('mfa_type') ||
        response.containsKey('mfa_method') ||
        response.containsKey('mfa_methods');
  }

  static String? _normalizeMfaType(Object? value) =>
      switch ((value ?? '').toString().trim().toLowerCase()) {
        'phone_otp' || 'phone' || 'sms_otp' || 'sms' => 'phone_otp',
        'email_otp' || 'email' => 'email_otp',
        _ => null,
      };

  /// A Google / Apple sign-in answered `phone_registration_required` (no
  /// session yet). Parks it in [pendingPhoneRegistration] for the phone screen
  /// and returns true; false when [data] is any other answer.
  bool _beginPhoneRegistration(
    Object? data, {
    required Future<void> Function(Map tokens) finish,
  }) {
    if (data is! Map || data['phone_registration_required'] != true) {
      return false;
    }
    final token = (data['phone_registration_token'] ?? '').toString().trim();
    if (token.isEmpty) return false;
    pendingDeviceCheck.value = null;
    pendingPhoneRegistration.value = null;
    pendingPhoneRegistration.value = PhoneRegistration(
      token: token,
      finish: finish,
    );
    return true;
  }

  /// Finishes a pending phone registration: POST
  /// /auth/complete-phone-registration with the Firebase phone-auth ID token
  /// for [phone], then stores the session like the original sign-in would
  /// have. The result drives PhoneVerifyGateScreen's messages.
  Future<PhoneSubmitResult> completePhoneRegistration(
    String phone,
    String idToken,
  ) async {
    final pending = pendingPhoneRegistration.value;
    if (pending == null) {
      if (isLoggedIn.value) {
        return submitVerifiedPhone(phone, idToken);
      }
      return const PhoneSubmitResult(
        ok: false,
        message: 'This sign-in has expired. Please sign in again.',
      );
    }
    try {
      final response = await http
          .post(
            Uri.parse(ApiConstants.completePhoneRegistrationEndpoint),
            headers: {'Content-Type': 'application/json'},
            body: json.encode({
              'phone_registration_token': pending.token,
              'phone': phone,
              'id_token': idToken,
            }),
          )
          .timeout(const Duration(seconds: 20));
      Object? data;
      try {
        data = json.decode(response.body);
      } catch (_) {}
      if (response.statusCode == 200 &&
          data is Map &&
          (data['access_token'] ?? '').toString().isNotEmpty) {
        pendingPhoneRegistration.value = null;
        await pending.finish(data);
        final savedDigits = userPhone.value.replaceAll(RegExp(r'[^0-9]'), '');
        final verifiedDigits = phone.replaceAll(RegExp(r'[^0-9]'), '');
        if (savedDigits != verifiedDigits) {
          return submitVerifiedPhone(phone, idToken);
        }
        return PhoneSubmitResult(ok: true, phone: phone);
      }
      if (response.statusCode == 401 ||
          response.statusCode == 404 ||
          response.statusCode == 405) {
        // Expired / already used, or a server without this step: only a new
        // sign-in helps.
        pendingPhoneRegistration.value = null;
        return const PhoneSubmitResult(
          ok: false,
          message: 'This sign-in has expired. Please sign in again.',
          code: 'REGISTRATION_EXPIRED',
        );
      }
      return PhoneSubmitResult.fromResponse(
        response.statusCode,
        response.body,
        sentPhone: phone,
      );
    } catch (e) {
      _log('completePhoneRegistration error: $e');
      return const PhoneSubmitResult(
        ok: false,
        message:
            'Could not reach the server. Check your connection and try again.',
      );
    }
  }

  /// A sign-in answered with a phone or email step-up. Parks the challenge in
  /// [pendingDeviceCheck] for DeviceCheckScreen and returns false (no session
  /// yet). [finish] stores the session the same way the original sign-in
  /// would have, once POST /auth/verify-device hands back the tokens.
  bool _beginDeviceCheck(
    Map data, {
    required String phoneHint,
    String emailAddress = '',
    required Future<void> Function(Map tokens) finish,
    Future<void> Function()? resend,
  }) {
    final mfaToken = (data['mfa_token'] ?? '').toString();
    final methods = <String>[];
    final rawMethods = data['mfa_methods'];
    final emptyMethodList = rawMethods is List && rawMethods.isEmpty;
    if (rawMethods is List) {
      for (final rawMethod in rawMethods) {
        final method = _normalizeMfaType(rawMethod);
        if (method != null && !methods.contains(method)) {
          methods.add(method);
        }
      }
    } else {
      final method = _normalizeMfaType(
        data['mfa_type'] ?? data['mfa_method'] ?? 'phone_otp',
      );
      if (method != null) methods.add(method);
    }
    if (emptyMethodList) methods.add('phone_otp');
    final accountPhone = (data['mfa_phone'] ?? '').toString().trim();
    if (accountPhone.isNotEmpty && !methods.contains('phone_otp')) {
      methods.insert(0, 'phone_otp');
    }
    final emailAvailable =
        data['mfa_email_available'] == true ||
        (data['mfa_email_available'] is String &&
            data['mfa_email_available'].toString().trim().toLowerCase() ==
                'true') ||
        methods.contains('email_otp');
    if (emailAvailable && !methods.contains('email_otp')) {
      methods.add('email_otp');
    }

    if (mfaToken.isEmpty || methods.isEmpty) {
      RidenSnackbar.error(
        title: 'Verification needed',
        message:
            'This sign-in needs a verification step this version of the app '
            "doesn't support. Please update the app and try again.",
      );
      return false;
    }
    pendingDeviceCheck.value = DeviceCheck(
      mfaToken: mfaToken,
      mfaTypes: methods,
      phoneHint: phoneHint,
      accountPhone: accountPhone,
      accountPhoneMasked: (data['mfa_phone_hint'] ?? '').toString().trim(),
      emailHint:
          (data['mfa_email_hint'] ??
                  data['email_hint'] ??
                  data['masked_email'] ??
                  '')
              .toString(),
      emailAddress: emailAddress,
      emailAvailable: emailAvailable,
      finish: finish,
      resend: resend,
    );
    return false;
  }

  /// Finishes the phone step-up: POST /auth/verify-device with the challenge
  /// token and the Firebase phone-auth ID token for the account's number,
  /// then stores the session like the original sign-in would have. Returns
  /// true when the driver is signed in.
  Future<bool> completeDeviceCheck(String firebaseIdToken) async {
    final check = pendingDeviceCheck.value;
    if (check == null) {
      RidenSnackbar.error(
        title: 'Session expired',
        message: 'Please sign in again.',
      );
      return false;
    }
    if (!check.supports('phone_otp')) {
      RidenSnackbar.error(
        title: 'Verification failed',
        message: 'This challenge requires email verification.',
      );
      return false;
    }
    return await _redeemDeviceCheck(check, {
      'id_token': firebaseIdToken,
    }, factor: 'phone');
  }

  /// Requests the email fallback at POST /auth/send-device-email after the
  /// driver selects email for this pending challenge.
  Future<bool> sendDeviceEmailOtp() async {
    final check = pendingDeviceCheck.value;
    if (check == null) {
      RidenSnackbar.error(
        title: 'Session expired',
        message: 'Please sign in again.',
      );
      return false;
    }
    if (!check.emailAvailable) {
      RidenSnackbar.error(
        title: 'Email unavailable',
        message: 'This challenge does not support email verification.',
      );
      return false;
    }

    isLoading.value = true;
    try {
      final response = await http
          .post(
            Uri.parse(ApiConstants.sendDeviceEmailEndpoint),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: json.encode({'mfa_token': check.mfaToken}),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return true;
      }

      dynamic data;
      if (response.body.isNotEmpty) {
        try {
          data = json.decode(response.body);
        } on FormatException {
          data = null;
        }
      }
      final detail = data is Map ? data['detail'] : null;
      RidenSnackbar.error(
        title: 'Could not send code',
        message: detail is String
            ? detail
            : 'Could not send the email code. Please try again.',
      );
      return false;
    } catch (e) {
      debugPrint('send-device-email error: $e');
      RidenSnackbar.error(
        title: 'Connection error',
        message: 'Could not reach the server. Please try again.',
      );
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// Redeems the selected email fallback at POST /auth/verify-device-email.
  Future<bool> completeEmailDeviceCheck(String code) async {
    final check = pendingDeviceCheck.value;
    if (check == null) {
      RidenSnackbar.error(
        title: 'Session expired',
        message: 'Please sign in again.',
      );
      return false;
    }
    if (!check.emailAvailable) {
      RidenSnackbar.error(
        title: 'Verification failed',
        message: 'This challenge requires phone verification.',
      );
      return false;
    }
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      RidenSnackbar.error(
        title: 'Invalid code',
        message: 'Enter the 6-digit code sent to your email.',
      );
      return false;
    }
    isLoading.value = true;
    try {
      final response = await http
          .post(
            Uri.parse(ApiConstants.verifyDeviceEmailEndpoint),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: json.encode(
              DeviceController.attach({
                'mfa_token': check.mfaToken,
                'code': code,
                // Makes this phone a trusted device, so the next sign-in from
                // it skips the step-up.
                'device_id': await _deviceId(),
                'platform': kIsWeb
                    ? 'web'
                    : (Platform.isIOS ? 'ios' : 'android'),
              }),
            ),
          )
          .timeout(const Duration(seconds: 20));
      final data = json.decode(response.body);
      if (response.statusCode == 200 &&
          data is Map &&
          (data['access_token'] ?? '').toString().isNotEmpty) {
        pendingDeviceCheck.value = null;
        pendingPhoneRegistration.value = null;
        await check.finish(data);
        RidenSnackbar.success(
          title: 'Success',
          message: 'Login successful',
          playFeedback: false,
        );
        return true;
      }
      final detail = data is Map ? data['detail'] : null;
      RidenSnackbar.error(
        title: 'Verification failed',
        message: detail is String
            ? detail
            : 'Could not confirm your email. Please try again.',
      );
      return false;
    } catch (e) {
      debugPrint('verify-device-email error: $e');
      RidenSnackbar.error(
        title: 'Connection error',
        message: 'Could not reach the server. Please try again.',
      );
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  Future<bool> _redeemDeviceCheck(
    DeviceCheck check,
    Map<String, String> proof, {
    required String factor,
    String? endpoint,
    bool includeDeviceMetadata = true,
  }) async {
    isLoading.value = true;
    try {
      final response = await http
          .post(
            Uri.parse(endpoint ?? ApiConstants.verifyDeviceEndpoint),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: json.encode(
              DeviceController.attach(
                includeDeviceMetadata
                    ? {
                        'mfa_token': check.mfaToken,
                        ...proof,
                        // Makes this phone a trusted device, so the next
                        // sign-in from it skips the step-up.
                        'device_id': await _deviceId(),
                        'platform': kIsWeb
                            ? 'web'
                            : (Platform.isIOS ? 'ios' : 'android'),
                      }
                    : {'mfa_token': check.mfaToken, ...proof},
              ),
            ),
          )
          .timeout(const Duration(seconds: 20));
      final data = json.decode(response.body);
      if (response.statusCode == 200 &&
          data is Map &&
          (data['access_token'] ?? '').toString().isNotEmpty) {
        pendingDeviceCheck.value = null;
        pendingPhoneRegistration.value = null;
        phoneVerificationRecoveryToken = '';
        await SessionSecrets.delete(SessionSecrets.phoneRecoveryToken);
        await check.finish(data);
        RidenSnackbar.success(
          title: 'Success',
          message: 'Login successful',
          playFeedback: false,
        );
        return true;
      }
      final detail = data is Map ? data['detail'] : null;
      RidenSnackbar.error(
        title: 'Verification failed',
        message: detail is String
            ? detail
            : 'Could not confirm your $factor. Please try again.',
      );
      return false;
    } catch (e) {
      debugPrint('verify-device error: $e');
      RidenSnackbar.error(
        title: 'Connection error',
        message: 'Could not reach the server. Please try again.',
      );
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// [completeDeviceCheck] with the ID token of the phone Firebase just
  /// confirmed (sendFirebaseOtp → confirmFirebaseOtp, or auto-retrieval).
  Future<bool> completeDeviceCheckWithFirebase() async {
    String? idToken;
    try {
      idToken = await _firebaseAuth.currentUser?.getIdToken();
    } catch (e) {
      debugPrint('device check: no Firebase ID token: $e');
    }

    if (idToken == null || idToken.isEmpty) {
      RidenSnackbar.error(
        title: 'Error',
        message: 'Could not verify phone. Please try again.',
      );
      return false;
    }
    return completeDeviceCheck(idToken);
  }

  /// Firebase ID token for a phone OTP confirmed by the existing
  /// SignupOtpScreen. Used by the account-recovery fallback.
  Future<String?> currentFirebaseIdToken() async {
    try {
      return await _firebaseAuth.currentUser?.getIdToken();
    } catch (e) {
      debugPrint('firebase id token failed: $e');
      return null;
    }
  }

  /// Completes phone sign-in after [SignupOtpScreen] has confirmed the
  /// Firebase credential. The backend /otp/verify call is the same exchange
  /// used by the older phone-login flow.
  Future<bool> completePhoneLoginWithFirebase(String phone) async {
    final user = _firebaseAuth.currentUser;
    final idToken = await currentFirebaseIdToken();
    if (user == null || idToken == null || idToken.isEmpty) {
      RidenSnackbar.error(
        title: 'Error',
        message: 'Could not verify phone. Please try again.',
      );
      return false;
    }
    return _exchangePhoneIdToken(user, phone, idToken, 'login');
  }

  /// The one-time profile-completion step for a new driver: optionally
  /// uploads the live photo
  /// (POST /uploads/profile-photo), then POST /auth/complete-driver-enrollment
  /// {city, profile_picture}. [marketId] is the picked city's market id,
  /// sent as `market_id` (newer servers home the driver there) and kept for
  /// the document checklist like the signup city picker does.
  ///
  /// When available, [jurisdictionId] and [marketId] are sent alongside the
  /// city name so both older and newer server schemas can persist the market.
  Future<bool> completeDriverEnrollment({
    String city = '',
    String marketId = '',
    String? jurisdictionId,
    File? photo,
  }) async {
    // The picked city (newer servers); older ones ignore `market_id` and
    // home the driver by province or city name themselves.
    final pickedMarket = marketId.isNotEmpty;
    final byJurisdiction = jurisdictionId != null && jurisdictionId.isNotEmpty;
    isLoading.value = true;
    try {
      // The photo is optional now (added later, needed before approval).
      String? photoUrl;
      if (photo != null) {
        photoUrl = await uploadProfilePhoto(photo);
        if (photoUrl == null || photoUrl.isEmpty) {
          RidenSnackbar.error(
            title: 'Error',
            message: 'Failed to upload profile photo',
          );
          return false;
        }
      }

      Future<http.Response> send() => http
          .post(
            Uri.parse(ApiConstants.completeDriverEnrollmentEndpoint),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer ${token.value}',
            },
            body: json.encode({
              if (city.isNotEmpty) 'city': city,
              if (byJurisdiction) 'jurisdiction_id': jurisdictionId,
              if (pickedMarket) 'market_id': marketId,
              if (photoUrl != null && photoUrl.isNotEmpty)
                'profile_picture': photoUrl,
            }),
          )
          .timeout(const Duration(seconds: 20));

      var response = await send();
      if (response.statusCode == 401 && await refreshToken()) {
        response = await send();
      }

      // 409: this profile already has its city and photo (completed on
      // another phone) — nothing left to do here.
      if (response.statusCode == 200 ||
          response.statusCode == 201 ||
          response.statusCode == 409) {
        needsDriverOnboarding.value = false;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_needsDriverOnboardingKey, false);
        if (response.statusCode != 409) {
          if (marketId.isNotEmpty) await setDriverMarketId(marketId);
          if (city.isNotEmpty) {
            userCity.value = city;
            await prefs.setString('user_city', city);
          }
          if (byJurisdiction) {
            // The server picked the home city/market; the profile has them
            // (and the promoted photo URL). Awaited so the checklist, terms
            // and legal screens that follow already know the market.
            await refreshProfile();
          } else if (photoUrl != null && isQuarantinedPhotoUrl(photoUrl)) {
            // Private until the server promoted it; the profile has the
            // public URL now.
            unawaited(refreshProfile());
          }
          if (photoUrl != null && !isQuarantinedPhotoUrl(photoUrl)) {
            userAvatar.value = photoUrl;
            await prefs.setString('user_avatar', photoUrl);
          }
        }
        return true;
      }

      String message = 'Could not finish your driver profile.';
      try {
        final detail = json.decode(response.body)['detail'];
        if (detail is String) message = detail;
      } catch (_) {}
      RidenSnackbar.error(title: 'Error', message: message);
      return false;
    } catch (e) {
      debugPrint('complete-driver-enrollment error: $e');
      RidenSnackbar.error(
        title: 'Connection error',
        message: 'Could not reach the server. Please try again.',
      );
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  Future<String?> uploadProfilePhoto(File file) async {
    try {
      final bytes = await file.readAsBytes();

      // A ticket first (API Phase K Item 9); null on an older API (404) or
      // any failure, and the upload goes without one. One retry with a
      // fresh ticket when the server refuses the ticket itself.
      Future<http.Response> send(String? ticket) async {
        final request = http.MultipartRequest(
          'POST',
          Uri.parse(ApiConstants.profilePhotoUploadEndpoint),
        );
        if (ticket != null) request.fields['ticket'] = ticket;
        request.files.add(
          http.MultipartFile.fromBytes(
            'file',
            bytes,
            filename: file.path.split('/').last,
            contentType: imageTypeOf(bytes) ?? MediaType('image', 'jpeg'),
          ),
        );
        return http.Response.fromStream(await request.send());
      }

      Future<String?> ticket() => fetchProfilePhotoTicket(
        Uri.parse(ApiConstants.profilePhotoTicketEndpoint),
      );

      var response = await send(await ticket());
      if (response.statusCode == 401 &&
          ticketRetryCodes.contains(uploadErrorCode(response.body))) {
        final fresh = await ticket();
        if (fresh != null) response = await send(fresh);
      }

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = json.decode(response.body);
        final url =
            data['url']?.toString() ??
            data['file_url']?.toString() ??
            data['photo_url']?.toString() ??
            data['image_url']?.toString() ??
            data['profile_picture']?.toString() ??
            data['avatar']?.toString();
        _log('📸 RESOLVED UPLOAD URL: $url');
        return url;
      } else {
        _log('Profile photo upload failed: ${response.statusCode}');
      }
    } catch (e) {
      _log('Profile photo upload error: $e');
    }
    return null;
  }

  Future<bool> register({
    required String firstName,
    required String lastName,
    required String email,
    required String password,
    required String passwordConfirmation,
    required String phone,
    required String gender,
    String? city,
    String? jurisdictionId,
    String? marketId,
    File? profileImage,
    String? referralCode,
  }) async {
    isLoading.value = true;
    try {
      // Validate passwords match
      if (password != passwordConfirmation) {
        RidenSnackbar.error(title: 'Error', message: 'Passwords do not match');
        return false;
      }

      final Map<String, dynamic> body = {
        'first_name': firstName,
        'last_name': lastName,
        'email': email,
        'password': password,
        'phone': phone,
        'gender': gender,
        'role': 'driver',
      };

      // The picked city's province/state wins over its name; a city the
      // server hasn't linked to a province is still sent by name.
      if (jurisdictionId != null && jurisdictionId.isNotEmpty) {
        body['jurisdiction_id'] = jurisdictionId;
      } else if (city != null && city.isNotEmpty) {
        body['city'] = city;
      }
      // The picked city itself; newer servers home the driver there.
      if (marketId != null && marketId.isNotEmpty) {
        body['market_id'] = marketId;
      }
      // Another driver's code (optional). The server never fails the sign-up
      // over it — a bad code is ignored and can be added later from the
      // Driver Referral screen.
      final referral = referralCode?.trim().toUpperCase() ?? '';
      if (referral.isNotEmpty) body['referral_code'] = referral;

      if (profileImage != null) {
        String? profileUrl = await uploadProfilePhoto(profileImage);
        if (profileUrl != null) {
          body['profile_picture'] = profileUrl;
        } else {
          RidenSnackbar.error(
            title: 'Error',
            message: 'Failed to upload profile photo',
          );
          isLoading.value = false;
          return false;
        }
      }

      final response = await http.post(
        Uri.parse(ApiConstants.registerEndpoint),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: json.encode(body),
      );

      // Status only — a 200 body carries the new session's tokens.
      debugPrint('Registration Status Code: ${response.statusCode}');

      Map<String, dynamic> data;
      try {
        data = json.decode(response.body);
      } catch (e) {
        RidenSnackbar.error(
          title: 'Server Error ${response.statusCode}',
          message:
              'The server returned an invalid response. Is the URL correct?',
        );
        return false;
      }

      if (response.statusCode == 200 || response.statusCode == 201) {
        await OnboardingService.I.requireExplicitTermsAcceptance();

        // Since OTP is disabled, registration is complete!
        // The backend returns a MessageResponse, not tokens.
        // We automatically log the user in to get the access token.
        RidenSnackbar.success(
          title: 'Success!',
          message: 'Registration successful! Logging in...',
        );

        final loginSuccess = await login(email: email, password: password);
        return loginSuccess;
      } else {
        String message = 'Registration failed';

        if (data['detail'] != null) {
          if (data['detail'] is List) {
            // FastAPI validation error format (422)
            final details = data['detail'] as List;
            if (details.isNotEmpty && details[0]['msg'] != null) {
              final loc =
                  details[0]['loc'] != null &&
                      details[0]['loc'] is List &&
                      details[0]['loc'].isNotEmpty
                  ? details[0]['loc'].last.toString()
                  : '';
              message = loc.isNotEmpty
                  ? 'Error in $loc: ${details[0]['msg']}'
                  : details[0]['msg'];
            } else {
              message = 'Validation error occurred';
            }
          } else {
            message = data['detail'].toString();
          }
        } else if (data['message'] != null) {
          message = data['message'].toString();
        }

        // Handle Laravel/Custom validation errors format
        if (data['errors'] != null && data['errors'] is Map) {
          Map errors = data['errors'];
          message = errors.values.first is List
              ? errors.values.first[0]
              : errors.values.first.toString();
        }

        RidenSnackbar.error(title: 'Error', message: message);
        return false;
      }
    } catch (e) {
      _log('Registration Exception: $e');
      RidenSnackbar.error(
        title: 'Error!',
        message: 'Network error. Please check your connection.',
      );
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> logout({
    bool showSnackbar = true,
    // A forced logout from a mid-ride 401/refresh failure (see
    // BookingController.fetchAvailableRides) must not destroy the
    // 'active_ride_id' breadcrumb that the cold-start restore flow
    // (splash_screen.dart's _resumeRideState) depends on as a fallback. A
    // deliberate, driver-initiated logout (Menu > Logout) or account
    // deletion should still clear everything — only the forced-expiry path
    // passes true here.
    bool preserveActiveRideBreadcrumb = false,
  }) async {
    // First, before any await: a refresh or re-sign-in still in flight
    // must not write its tokens back once sign-out has begun.
    _sessionGen++;
    // ARSB supervision is bound to this driver and ride (socket, GPS stream and
    // 1 Hz timer): stop it before anything else so no frame goes out while
    // signing out, and again at the end in case a ride resume that was
    // mid-fetch re-armed it in between.
    _stopRideTelemetry();
    // Voice check-ins and the consent answer belong to this driver too: close
    // the check-in socket and forget the consent answer.
    ArsbSession.end();
    // Needs the access token, which the cleanup below wipes: starts now and
    // runs alongside the /logout call. Never throws.
    final pushUnregistered = FCMService.unregisterFromBackend(
      accessToken: token.value,
    );
    // Close the duty session while the token is still valid — otherwise the
    // matcher keeps this driver on duty (and offering rides) after sign-out.
    // endDuty() reads the token synchronously, so it is safe to not await.
    if (isOnline.value) {
      try {
        unawaited(HosApi.endDuty());
      } catch (_) {}
    }
    try {
      isLoading.value = true;
      final refreshToken = await _getRefreshToken();

      if (refreshToken.isNotEmpty) {
        debugPrint('Logging out from server');
        await http
            .post(
              Uri.parse(ApiConstants.logoutEndpoint),
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
              body: json.encode({'refresh_token': refreshToken}),
            )
            .timeout(const Duration(seconds: 5));
      }
    } catch (e) {
      debugPrint('Logout Error: $e');
    } finally {
      // Everything local is torn down regardless of what /logout did: the
      // server call is best-effort, the device must never be left half
      // signed-in (token/userId/isOnline in memory, timers posting for the
      // next user).
      await _teardownSession(
        preserveActiveRideBreadcrumb: preserveActiveRideBreadcrumb,
      );
      isLoading.value = false;
      // Last, once the saved session is gone (see FCMService.deleteLocalToken).
      await pushUnregistered;
      await FCMService.deleteLocalToken();
      if (showSnackbar) {
        RidenSnackbar.success(
          title: 'Success',
          message: 'Logged out successfully',
          playFeedback: false,
        );
      }
    }
  }

  /// Idempotent end-of-session cleanup shared by every sign-out path: stops
  /// every background worker tied to the driver (duty heartbeat, ride
  /// polling, tracking, realtime socket, ARSB), wipes the stored session and
  /// resets the in-memory state every controller keeps, so the next account
  /// on this phone never inherits a verified flag, a vehicle id, earnings or
  /// a notification badge. Each step is isolated — one failure never skips
  /// the rest — and running it twice is harmless.
  Future<void> _teardownSession({
    bool preserveActiveRideBreadcrumb = false,
  }) async {
    // Must match BookingController._activeRideKey.
    const activeRideKey = 'active_ride_id';
    // Every sign-out path ends here: in-flight renewals are void from now on.
    _sessionGen++;

    // 1. Background workers.
    _stopRideTelemetry();
    try {
      ArsbSession.end();
    } catch (_) {}
    try {
      HosApi.resetSession(); // heartbeat timer + cached duty clock
    } catch (_) {}
    // Phase K Item 5: the remembered route choice belongs to this driver's
    // session; an older server's "no route-option endpoint" is re-checked.
    RouteChoiceMemory.reset();
    RouteOptionLog.resetSession();
    try {
      if (Get.isRegistered<BookingController>()) {
        Get.find<BookingController>().endSession();
      }
    } catch (_) {}
    try {
      if (Get.isRegistered<TrackingService>()) {
        Get.find<TrackingService>().stopTracking();
      }
    } catch (_) {}
    try {
      DriverSocketService.I.disconnect();
    } catch (_) {}
    try {
      if (Get.isRegistered<LocationController>()) {
        Get.find<LocationController>().stop();
      }
    } catch (_) {}
    try {
      // The SOS screen and its timers (the incident stays open for the
      // safety team).
      DriverSos.I.endSession();
    } catch (_) {}

    // 2. Stored session.
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedActiveRideId = preserveActiveRideBreadcrumb
          ? prefs.getString(activeRideKey)
          : null;
      // The install id belongs to the phone, not the driver: the server's
      // trusted-device record is keyed on it, so a new one after every
      // logout meant an SMS step-up on every sign-in.
      final installId = prefs.getString(_deviceIdKey);
      await prefs.clear();
      if (savedActiveRideId != null) {
        await prefs.setString(activeRideKey, savedActiveRideId);
      }
      if (installId != null && installId.isNotEmpty) {
        await prefs.setString(_deviceIdKey, installId);
      }
    } catch (e) {
      debugPrint('Logout: could not clear preferences: $e');
    }
    await SessionSecrets.clear();

    // 3. In-memory state on this controller.
    userFirstName.value = '';
    userLastName.value = '';
    userEmail.value = '';
    userFullName.value = '';
    userPhone.value = '';
    userGender.value = '';
    userCity.value = '';
    userAvatar.value = '';
    userLicenceNumber.value = '';
    userRating.value = 0.0;
    totalReviews.value = 0;
    driverMarketId.value = '';
    _marketIdLookedUp = false;
    emailVerified.value = false;
    verifiedEmail.value = '';
    isLoggedIn.value = false;
    token.value = '';
    isApproved.value = false;
    DriverActivationService.I.reset();
    OnboardingService.I.reset();
    DriverRewardsRepository.I.reset();
    hasVehicle.value = false;
    localProfileImagePath.value = '';
    userId.value = '';
    vehicleId.value = '';
    pendingChangeRequests.clear();
    rejectedChangeRequest.value = null;
    accountHolderName.value = '';
    bankName.value = '';
    accountNumber.value = '';
    routingNumber.value = '';
    status.value = '';
    isOnline.value = false;
    pendingDeviceCheck.value = null;
    pendingPhoneRegistration.value = null;
    needsDriverOnboarding.value = false;
    needsPhoneVerification.value = false;

    // 4. Other controllers' per-driver state.
    try {
      if (Get.isRegistered<EarningController>()) {
        Get.find<EarningController>().reset();
      }
    } catch (_) {}
    try {
      if (Get.isRegistered<NotificationController>()) {
        Get.find<NotificationController>().reset();
      }
    } catch (_) {}
    try {
      if (Get.isRegistered<MenuSummaryController>()) {
        Get.find<MenuSummaryController>().reset();
      }
    } catch (_) {}

    // 5. Device-level: release the screen lock (a logged-out app must not
    // keep the display lit), drop the lost-item chat's own Firebase session.
    await _applyScreenWakelock(false);
    _endLostItemSession();
    await _signOutIdentityProviders();
    // A booking poll that was mid-flight may have re-opened the voice
    // channel while the session was being wiped — close it for good.
    _stopRideTelemetry();
    try {
      ArsbSession.end();
    } catch (_) {}
  }

  /// Drops the phone/Google/Apple identity this driver signed in with, so the
  /// next account on the phone never inherits it (email verification and
  /// the delete-account step-up read FirebaseAuth.currentUser). Best effort:
  /// bounded in time, never throws (Firebase may not even be configured).
  Future<void> _signOutIdentityProviders() async {
    try {
      await _firebaseAuth.signOut().timeout(const Duration(seconds: 3));
    } catch (e) {
      debugPrint('Logout: Firebase sign-out skipped: ${e.runtimeType}');
    }
    try {
      await GoogleSignIn.instance.signOut().timeout(const Duration(seconds: 3));
    } catch (e) {
      debugPrint('Logout: Google sign-out skipped: ${e.runtimeType}');
    }
  }

  /// Stops ARSB telemetry without waiting for the socket to close.
  void _stopRideTelemetry() {
    try {
      unawaited(ArsbTelemetryService.I.stop());
    } catch (_) {}
  }

  /// Logout: drop the lost-item chat's own Firebase sign-in (a separate
  /// secondary Firebase app — the default one is untouched) and any parked
  /// lost-item alerts, so the next driver on this phone starts clean.
  void _endLostItemSession() {
    LostItemInbox.I.clear();
    unawaited(LostItemFirebase.I.signOut());
  }

  Future<String> _getRefreshToken() =>
      SessionSecrets.read(SessionSecrets.refreshToken);

  /// Concurrent callers (e.g. several requests all hitting a 401 at once) share
  /// one refresh: the backend rotates refresh tokens and treats reuse of a
  /// revoked one as theft, so parallel refreshes would revoke the session.
  final SingleFlight<bool> _refreshFlight = SingleFlight<bool>();

  /// True when the last failed [refreshToken] was an actual rejection by the
  /// server (401/403 on /auth/refresh) — the session is dead and the caller
  /// should sign out. False when it failed for a transient reason (no network, timeout, 5xx): the
  /// session may well still be valid, so keep it and retry later.
  bool lastRefreshRejected = false;

  /// The server's error code when [lastRefreshRejected] (e.g.
  /// `AUTH_SESSION_REPLACED`: this driver account signed in on another
  /// phone, so this phone's session was ended). Null otherwise.
  String? lastRefreshRejectedCode;

  /// Title + message for the sign-out snackbar after a rejected refresh.
  bool get sessionWasReplaced =>
      lastRefreshRejectedCode == 'AUTH_SESSION_REPLACED';
  String get sessionEndedTitle =>
      sessionWasReplaced ? 'Signed in on another phone' : 'Session Expired';
  String get sessionEndedMessage => sessionWasReplaced
      ? 'You were signed out because this driver account signed in on another phone.'
      : 'Your session has expired. Please log in again.';

  Future<bool> refreshToken() => _refreshFlight.run(_doRefreshToken);

  /// Bumped by every sign-out ([logout], [_teardownSession]). A refresh or
  /// re-sign-in remembers the generation it started in and drops its
  /// tokens if a sign-out ran while it was in flight — otherwise a refresh
  /// landing after logout would write a live session back for a driver who
  /// just signed out.
  int _sessionGen = 0;

  /// Stores a renewed session, unless the session it belongs to ([gen]) was
  /// signed out meanwhile. Re-checks after the writes, since a sign-out can
  /// also land while they are in flight; then undoes them.
  Future<bool> _storeRenewedTokens(
    int gen,
    String accessToken,
    String? refreshToken,
  ) async {
    if (gen != _sessionGen) return false;
    token.value = accessToken;
    await SessionSecrets.write(SessionSecrets.accessToken, accessToken);
    if (refreshToken != null && refreshToken.isNotEmpty) {
      await SessionSecrets.write(SessionSecrets.refreshToken, refreshToken);
    }
    if (gen == _sessionGen) return true;
    // Signed out while writing: take the renewed session back out.
    if (token.value == accessToken) token.value = '';
    if (await SessionSecrets.read(SessionSecrets.accessToken) == accessToken) {
      await SessionSecrets.delete(SessionSecrets.accessToken);
    }
    if (refreshToken != null &&
        await SessionSecrets.read(SessionSecrets.refreshToken) ==
            refreshToken) {
      await SessionSecrets.delete(SessionSecrets.refreshToken);
    }
    return false;
  }

  Future<bool> _doRefreshToken() async {
    lastRefreshRejected = false;
    lastRefreshRejectedCode = null;
    var refreshRejected = false;
    String? rejectedCode;
    final gen = _sessionGen;
    // POST /auth/refresh is the only renewal. The password is never stored,
    // so there is no silent re-login: a refused refresh token means the
    // session is over and the caller signs the driver out.
    final refreshTokenStr = await _getRefreshToken();
    if (refreshTokenStr.isNotEmpty) {
      try {
        final response = await http
            .post(
              Uri.parse(ApiConstants.refreshTokenEndpoint),
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
              body: json.encode(
                DeviceController.attach({'refresh_token': refreshTokenStr}),
              ),
            )
            .timeout(const Duration(seconds: 15));

        debugPrint('Refresh Response Status: ${response.statusCode}');

        if (response.statusCode == 200 || response.statusCode == 201) {
          final data = json.decode(response.body);
          final newToken = data['access_token'];
          if (newToken != null) {
            // A sign-out while this was in flight wins: no session comes
            // back, and there is nothing to retry.
            return _storeRenewedTokens(
              gen,
              newToken.toString(),
              data['refresh_token']?.toString(),
            );
          }
        }
        refreshRejected =
            response.statusCode == 401 || response.statusCode == 403;
        if (refreshRejected) rejectedCode = errorCodeOf(response.body);
      } catch (e) {
        debugPrint('Refresh token error: $e');
      }
    }

    // Rejected only when the server actually said no (401/403 on the refresh
    // token). Anything else (network, timeout, 5xx) is transient: keep the
    // session and retry later.
    lastRefreshRejected = refreshRejected;
    lastRefreshRejectedCode = refreshRejected ? rejectedCode : null;
    // The session is over (signed in on another phone, signed out
    // everywhere, password changed elsewhere…). Every poll that hit it —
    // support chat, Thrust zones, document requests — used to keep getting
    // 401s with the app still looking signed in; now whichever call found
    // out first signs the driver out, once.
    if (refreshRejected && gen == _sessionGen) {
      unawaited(endRejectedSession());
    }
    return false;
  }

  bool _endingSession = false;

  /// Signs the driver out after the server refused the refresh token: the
  /// reason in a snackbar ("Signed in on another phone" or "Session
  /// Expired") and back to the sign-in screen. Runs once however many calls
  /// found the dead session; the active-ride breadcrumb is kept so the trip
  /// resumes after signing in again.
  @visibleForTesting
  Future<void> endRejectedSession() async {
    if (_endingSession) return;
    _endingSession = true;
    final title = sessionEndedTitle;
    final message = sessionEndedMessage;
    try {
      try {
        if (Get.isRegistered<BookingController>()) {
          Get.find<BookingController>().stopAutoAssignPolling();
        }
      } catch (_) {}
      try {
        await logout(showSnackbar: false, preserveActiveRideBreadcrumb: true);
      } catch (e) {
        debugPrint('session-ended sign-out: $e');
      }
      try {
        RidenSnackbar.error(title: title, message: message);
        Get.offAll(() => const SignInScreen());
      } catch (e) {
        debugPrint('session-ended sign-out: $e');
      }
    } finally {
      _endingSession = false;
    }
  }

  /// `detail.code` of an error body ({"detail": {"code": …}}), else null.
  static String? errorCodeOf(String body) {
    try {
      final decoded = json.decode(body);
      final detail = decoded is Map ? decoded['detail'] : null;
      final code = detail is Map ? detail['code'] : null;
      return code?.toString();
    } catch (_) {
      return null;
    }
  }

  /// One sign-in with an identifier and password the driver just typed (the
  /// password change below). Nothing is saved: the password stays in memory
  /// for this call only.
  Future<_ReLogin> _signInOnce(String id, String pw) async {
    final sessionGen = _sessionGen;
    try {
      if (id.isEmpty || pw.isEmpty) return _ReLogin.noCredentials;
      final response = await http
          .post(
            Uri.parse(ApiConstants.loginEndpoint),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: json.encode(
              DeviceController.attach({
                'identifier': id,
                'password': pw,
                // Identical to the interactive driver login.
                // The backend uses this to reject passenger accounts on this app.
                'role': 'driver',
                'device_id': await _deviceId(),
                'platform': kIsWeb
                    ? 'web'
                    : (Platform.isIOS ? 'ios' : 'android'),
              }),
            ),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = json.decode(response.body);
        if (_isMfaRequired(data)) {
          // The step-up needs the driver (an SMS code), so it can't be
          // answered here. Never retry: the driver signs in again on the
          // sign-in screen, where login() runs the step-up.
          _log('Re-sign-in needs the device step-up.');
          return _ReLogin.stepUpRequired;
        }
        final newToken = (data['access_token'] ?? '').toString();
        if (newToken.isNotEmpty) {
          final stored = await _storeRenewedTokens(
            sessionGen,
            newToken,
            (data['refresh_token'] ?? '').toString(),
          );
          if (!stored) {
            _log('Re-sign-in landed after sign-out; dropped.');
            return _ReLogin.signedOut;
          }
          _log('Re-sign-in succeeded.');
          return _ReLogin.ok;
        }
      }
      _log('Re-sign-in failed: ${response.statusCode}');
      // 401/403: the password or account was refused. Anything else (5xx,
      // 429, a proxy page) is the server's problem, not the session's.
      return response.statusCode == 401 || response.statusCode == 403
          ? _ReLogin.rejected
          : _ReLogin.transient;
    } catch (e) {
      _log('Re-sign-in error: $e');
      return _ReLogin.transient;
    }
  }

  /// [changePassword] succeeded but the session could not be renewed: the
  /// server revoked it, so sign out and send the driver to sign in again.
  Future<void> _signOutAfterPasswordChange() async {
    try {
      await logout(showSnackbar: false, preserveActiveRideBreadcrumb: true);
    } catch (e) {
      debugPrint('password-change sign-out: $e');
    }
    try {
      RidenSnackbar.warning(
        title: 'Password changed',
        message:
            'Your password was changed. Please sign in again with your new password.',
      );
      Get.offAll(() => const SignInScreen());
    } catch (e) {
      debugPrint('password-change sign-out: $e');
    }
  }

  Future<void> saveUserData({
    required String id,
    String? firstName,
    String? lastName,
    required String name,
    required String email,
    required String phone,
    String? gender,
    String? city,
    required String avatar,
    required String authToken,
    String? refreshToken,
    String? vehicleId,
    bool isApprvd = false,
    bool hasVeh = false,
    String? localImagePath,
    Map<String, dynamic>? bankDetails,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final nextEmail = email.trim().toLowerCase();
    final currentEmail = userEmail.value.trim().toLowerCase();
    final confirmedEmail = verifiedEmail.value.trim().toLowerCase();
    if (nextEmail.isNotEmpty &&
        ((currentEmail.isNotEmpty && currentEmail != nextEmail) ||
            (confirmedEmail.isNotEmpty && confirmedEmail != nextEmail))) {
      emailVerified.value = false;
      verifiedEmail.value = '';
      await prefs.setBool('email_verified', false);
      await prefs.remove('verified_email');
    }
    // Password / Google / phone sign-in pass the email or Firebase uid as a
    // placeholder id; the access token already names the backend id, which
    // the driver socket, accept bodies and uploads all need.
    id = backendDriverId(storedId: id, token: authToken);
    await prefs.setString('user_id', id);
    if (vehicleId != null) await prefs.setString('vehicle_id', vehicleId);
    if (firstName != null) await prefs.setString('first_name', firstName);
    if (lastName != null) await prefs.setString('last_name', lastName);
    await prefs.setString('user_name', name);
    await prefs.setString('user_email', email);
    await prefs.setString('user_phone', phone);
    if (gender != null) await prefs.setString('user_gender', gender);
    if (city != null) await prefs.setString('user_city', city);
    await prefs.setString('user_avatar', avatar);
    await SessionSecrets.write(SessionSecrets.accessToken, authToken);
    if (refreshToken != null) {
      await SessionSecrets.write(SessionSecrets.refreshToken, refreshToken);
    }
    await prefs.setBool('is_logged_in', true);
    await prefs.setBool(DriverActivationService.prefsKey, isApprvd);
    await prefs.setBool('has_vehicle', hasVeh);

    if (bankDetails != null) {
      await prefs.setString(
        'account_holder_name',
        bankDetails['account_holder_name'] ?? '',
      );
      await prefs.setString('bank_name', bankDetails['bank_name'] ?? '');
      // Account/routing numbers stay in memory only — never on disk.

      accountHolderName.value = bankDetails['account_holder_name'] ?? '';
      bankName.value = bankDetails['bank_name'] ?? '';
      accountNumber.value = bankDetails['account_number'] ?? '';
      routingNumber.value = bankDetails['routing_number'] ?? '';
    }

    if (localImagePath != null) {
      await prefs.setString('local_profile_image', localImagePath);
      localProfileImagePath.value = localImagePath;
    }

    userId.value = id;
    if (vehicleId != null) this.vehicleId.value = vehicleId;
    if (firstName != null) userFirstName.value = firstName;
    if (lastName != null) userLastName.value = lastName;
    userFullName.value = name;
    userEmail.value = email;
    userPhone.value = phone;
    if (gender != null) userGender.value = gender;
    if (city != null) userCity.value = city;
    userAvatar.value = avatar;
    token.value = authToken;
    isLoggedIn.value = true;
    isApproved.value = isApprvd;
    hasVehicle.value = hasVeh;

    // A session was just stored: refresh the privacy-gated device signals so
    // the calls that follow carry fresh ones. A no-op while the server flag is
    // off; rate-limited, never awaited, never throws.
    if (Get.isRegistered<DeviceController>()) {
      Get.find<DeviceController>().refreshAfterSignIn();
    }
    // And pull this account's real vehicle: VehicleController fetched at app
    // start, before any token existed, so a returning driver signing in was
    // shown "Add New Car" until they happened to open the menu.
    try {
      if (Get.isRegistered<VehicleController>()) {
        unawaited(Get.find<VehicleController>().fetchMyVehicle());
      }
    } catch (_) {}
  }

  /// True while the driver has no vehicle on file — shared by the phone's
  /// Go Online button and the CarPlay bridge so both surfaces enforce the
  /// same "must have a vehicle" rule instead of each checking it separately.
  bool get needsVehicleForOnline =>
      vehicleId.value.isEmpty && !hasVehicle.value;

  /// Always re-checks activation/document approval with the backend before
  /// letting the driver go online — a cached `isApproved == true` from an
  /// earlier session must never be trusted on its own, since a document can
  /// be rejected or expire while the app is closed (`GET
  /// /drivers/me/activation-status` is "the ONLY source of 'approved' in
  /// the app" — see DriverActivationService). Shared by the phone's Go
  /// Online button and the CarPlay bridge so both enforce the same gate.
  ///
  /// Returns false whenever the server's current answer can't be confirmed
  /// — including when the request fails outright (offline, timeout, 5xx) —
  /// rather than falling back to whatever was cached before.
  Future<bool> ensureApprovedForOnline() async {
    if (pendingDeviceCheck.value != null) return false;
    final status = await DriverActivationService.I.refresh();
    if (status == null) return false;
    return isApproved.value;
  }

  /// Fetches the ACTUAL signed-in profile via GET /users/me and overlays it
  /// onto the locally saved name/email/phone/avatar. Every login path (email,
  /// Google, phone) only returns a TokenResponse {access_token, refresh_token,
  /// token_type} — no embedded user object — so without this call the
  /// Account sheet shows Firebase-derived or placeholder values instead of
  /// what was actually registered. The exact response shape isn't documented
  /// in the backend's OpenAPI spec (empty schema), so field lookup tries a
  /// few plausible key names and simply keeps the previous value for
  /// anything it can't find, instead of overwriting good data with blanks.
  Future<void> refreshProfile({bool retried = false}) async {
    try {
      final response = await http
          .get(
            Uri.parse(ApiConstants.getDriverProfileEndpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${token.value}',
            },
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 401 && !retried) {
        // Access token expired (short-lived, no refresh endpoint) — silently
        // re-auth the same way other API calls in this app recover, then
        // retry once with the new token.
        final reAuthed = await refreshToken();
        if (reAuthed) return refreshProfile(retried: true);
        return;
      }
      if (response.statusCode == 403 || response.statusCode == 401) {
        // Suspended / terminated / deleted by ops: AUTH_ACCOUNT_*. End the
        // session with the reason instead of leaving the driver on a Home
        // screen where every call fails. (This runs at every launch and
        // login, so a suspension lands within one app open.)
        try {
          final d = json.decode(response.body)['detail'];
          final code = d is Map ? d['code']?.toString() : null;
          if (code != null && code.startsWith('AUTH_ACCOUNT_')) {
            final msg = (d['message'] ?? 'Your account is unavailable.')
                .toString();
            await logout(showSnackbar: false);
            RidenSnackbar.error(title: 'Account unavailable', message: msg);
            return;
          }
        } catch (_) {}
      }
      if (response.statusCode != 200) {
        _log(
          '⚠️ refreshProfile: GET /users/me returned ${response.statusCode}',
        );
        return;
      }
      final decoded = json.decode(response.body);
      Map user = {};
      if (decoded is Map) {
        if (decoded['data'] is Map) {
          final innerData = decoded['data'] as Map;
          user = (innerData['user'] is Map)
              ? innerData['user'] as Map
              : ((innerData['driver'] is Map)
                    ? innerData['driver'] as Map
                    : innerData);
        } else if (decoded['user'] is Map) {
          user = decoded['user'] as Map;
        } else if (decoded['driver'] is Map) {
          user = decoded['driver'] as Map;
        } else {
          user = decoded;
        }
      }
      if (user.isEmpty) return;
      // The profile body (name, phone, email, licence) stays out of the log.

      final firstName = user['first_name']?.toString();
      final lastName = user['last_name']?.toString();
      final fullName =
          user['full_name']?.toString() ?? user['name']?.toString();
      final profileName = resolveProfileName(
        fullName: fullName,
        firstName: firstName,
        lastName: lastName,
        googleDisplayName: _googleIdentityDisplayName(),
      );
      final email = user['email']?.toString();
      final phone =
          user['phone']?.toString() ?? user['phone_number']?.toString();
      final avatar =
          user['avatar']?.toString() ??
          user['avatar_url']?.toString() ??
          user['profile_picture']?.toString() ??
          user['profile_image']?.toString() ??
          user['photo_url']?.toString() ??
          user['image']?.toString() ??
          user['image_url']?.toString();
      final city = user['city']?.toString();
      final gender = user['gender']?.toString();
      // Read-only: written by the server when the licence is approved.
      userLicenceNumber.value = licenceNumberOf(user) ?? '';

      final prefs = await SharedPreferences.getInstance();
      // The sign-in responses carry no user object, so userId was left as
      // the email (or a Firebase uid) — but /ws/driver/{id}, accept bodies,
      // uploads and telemetry all need the backend's own driver id. Take it
      // from the profile, which is the first place it is actually known.
      final serverId = (user['id'] ?? user['_id'] ?? user['driver_id'])
          ?.toString()
          .trim();
      if (serverId != null &&
          serverId.isNotEmpty &&
          serverId != 'null' &&
          serverId != userId.value) {
        userId.value = serverId;
        await prefs.setString('user_id', serverId);
      }
      // Mandatory phone check: only an answer that carries the field
      // changes the stored flag (an older server leaves it alone).
      final needsPhone = PhoneVerification.needsFromProfile(
        user,
        decoded is Map ? decoded : null,
      );
      if (needsPhone != null) await setNeedsPhoneVerification(needsPhone);
      final serverEmailVerified = serverEmailVerification(user);
      if (serverEmailVerified != null) {
        emailVerified.value = serverEmailVerified;
        await prefs.setBool('email_verified', serverEmailVerified);
        if (!serverEmailVerified) {
          verifiedEmail.value = '';
          await prefs.remove('verified_email');
        } else {
          final profileEmail = email?.trim() ?? '';
          final verifiedAddress = profileEmail.isNotEmpty
              ? profileEmail
              : userEmail.value.trim();
          if (verifiedAddress.isNotEmpty) {
            verifiedEmail.value = verifiedAddress;
            await prefs.setString('verified_email', verifiedAddress);
          }
        }
      }
      // Sign-in only saved a placeholder first name (the token response has
      // no user object), so the profile's own one must replace it.
      if (profileName.firstName != null && profileName.firstName!.isNotEmpty) {
        userFirstName.value = profileName.firstName!;
        await prefs.setString('first_name', profileName.firstName!);
      }
      if (profileName.lastName != null && profileName.lastName!.isNotEmpty) {
        userLastName.value = profileName.lastName!;
        await prefs.setString('last_name', profileName.lastName!);
      }
      final resolvedName = profileName.fullName.isNotEmpty
          ? profileName.fullName
          : '${userFirstName.value} ${userLastName.value}'.trim();
      if (resolvedName.isNotEmpty) {
        userFullName.value = resolvedName;
        await prefs.setString('user_name', resolvedName);
      }
      if (email != null && email.isNotEmpty) {
        userEmail.value = email;
        await prefs.setString('user_email', email);
      }
      if (phone != null && phone.isNotEmpty) {
        userPhone.value = phone;
        await prefs.setString('user_phone', phone);
      }
      if (gender != null && gender.isNotEmpty) {
        userGender.value = gender;
        await prefs.setString('user_gender', gender);
      }
      if (city != null && city.isNotEmpty) {
        userCity.value = city;
        await prefs.setString('user_city', city);
      }
      // The market the server has on the driver's profile. Logout wipes the
      // copy cached at signup, so this is what brings it back after a
      // sign-in (terms, legal and the timezone lookup all key off it).
      // Servers that don't send the field leave the cached value alone.
      final marketId = profileMarketId(user);
      if (marketId != null && marketId != driverMarketId.value) {
        await setDriverMarketId(marketId);
      }
      if (avatar != null && avatar.isNotEmpty) {
        userAvatar.value = avatar;
        await prefs.setString('user_avatar', avatar);
      }
      // Approval is NOT read from this response any more (K0-1):
      // `is_verified` is account-level and registration sets it to true, so
      // every new driver was shown "You Are Approved" and then refused on Go
      // Online. Activation comes from /drivers/me/activation-status (below).
      final pic = (user['profile_picture'] ?? user['photo_url'])?.toString();
      if (pic != null && pic.isNotEmpty && pic != 'null') {
        final abs = pic.startsWith('/')
            ? '${ApiConstants.baseUrl.replaceAll('/auth', '')}$pic'
            : pic;
        userAvatar.value = abs;
        await prefs.setString('user_avatar', abs);
      }
    } catch (e) {
      _log('⚠️ refreshProfile error: $e');
    }

    // The real activation status (an admin approval that landed while the
    // app was closed is picked up here). Never throws; offline keeps the
    // cached flag.
    await DriverActivationService.I.refresh();

    // Driver-wide realtime channel (ride offers, calls, chat) — idempotent.
    try {
      DriverSocketService.I.ensureConnected();
    } catch (_) {}

    await fetchDriverRating();
  }

  Future<void> fetchDriverRating() async {
    try {
      final response = await http
          .get(
            Uri.parse(ApiConstants.driverRatingEndpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${token.value}',
            },
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final data = json.decode(response.body);
        userRating.value = (data['average_rating'] as num?)?.toDouble() ?? 0.0;
        totalReviews.value = (data['total_reviews'] as num?)?.toInt() ?? 0;
      } else {
        _log('Failed to fetch rating: ${response.statusCode}');
      }
    } catch (e) {
      _log('Error fetching driver rating: $e');
    }
  }

  /// [docType] is the checklist item's own `key` (from
  /// GET /drivers/documents/checklist) — each market defines its own
  /// document keys now, so there's no fixed enum to map UI titles onto
  /// anymore; whatever key the checklist gave us is sent back as-is.
  ///
  /// [qcToken] is the `qc_token` from the instant check
  /// (POST /drivers/documents/check) of these same bytes: the server stores
  /// that result on the document at once. Optional — the upload is accepted
  /// whatever the check said.
  Future<bool> uploadDocument(
    String docType,
    File file, {
    String? qcToken,
  }) async => uploadDocumentPages(docType, [
    await file.readAsBytes(),
  ], qcToken: qcToken);

  /// A document of one or more pages (page 1 first): every page goes in one
  /// request and replaces the set on file. [pageLabels] (one per page, e.g.
  /// Front / Back) only when the requirement names its sides; [qcToken] is
  /// for page 1's bytes.
  Future<bool> uploadDocumentPages(
    String docType,
    List<Uint8List> pages, {
    String? qcToken,
    List<String>? pageLabels,
    String? expiryDate,
  }) async {
    if (pages.isEmpty) return false;
    isLoading.value = true;
    try {
      final fieldKey = docType;

      // Multipart requests are single-use, so a 401 retry needs a fresh one.
      // The declared type comes from the bytes (a PNG from the gallery used
      // to go out as image/jpeg and be refused).
      Future<http.Response> send() async {
        final request = driverDocumentUploadRequest(
          url: Uri.parse(ApiConstants.driverDocumentsUploadEndpoint),
          accessToken: token.value,
          driverId: userId.value,
          documentType: fieldKey,
          bytes: pages.first,
          qcToken: qcToken,
          extraPages: pages.sublist(1),
          pageLabels: pageLabels,
          expiryDate: expiryDate,
        );
        final streamed = await request.send().timeout(_uploadTimeout);
        return http.Response.fromStream(streamed).timeout(_uploadTimeout);
      }

      debugPrint('Uploading document $fieldKey');
      var response = await send();
      // A re-upload can come days after login (document rejected/expired):
      // the access token is often stale by then — refresh and retry once.
      if (response.statusCode == 401 && await refreshToken()) {
        response = await send();
      }
      debugPrint('Upload Status: ${response.statusCode}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        return true;
      } else {
        final data = json.decode(response.body);
        _log('Document upload failed: ${response.statusCode}');
        final detail = data['detail'];
        RidenSnackbar.error(
          title: 'Error',
          message:
              (detail is Map ? detail['message'] : detail)?.toString() ??
              data['message']?.toString() ??
              'Upload failed',
        );
        return false;
      }
    } catch (e) {
      _log('Document Upload Error: $e');
      RidenSnackbar.error(
        title: 'Error',
        message: 'Connection error during upload',
      );
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// Per-vehicle paperwork upload — same multipart flow as
  /// uploadDocument, but scoped to one vehicle. The backend attaches the
  /// file to the vehicle's plate, so a car shared between driver
  /// accounts is documented once for all of them.
  static const _uploadTimeout = Duration(seconds: 60);

  Future<bool> uploadVehicleDocument(
    String vehicleId,
    String docType,
    File file,
  ) async => uploadVehicleDocumentPages(vehicleId, docType, [
    await file.readAsBytes(),
  ]);

  /// A vehicle document of one or more pages (page 1 first), replacing the
  /// set on file; [pageLabels] as for [uploadDocumentPages].
  Future<bool> uploadVehicleDocumentPages(
    String vehicleId,
    String docType,
    List<Uint8List> pages, {
    List<String>? pageLabels,
    String? expiryDate,
    String? qcToken,
  }) async {
    if (pages.isEmpty) return false;
    isLoading.value = true;
    try {
      // Multipart requests are single-use, so a 401 retry needs a fresh one
      // (same flow as uploadDocument).
      Future<http.Response> send() async {
        final request = vehicleDocumentUploadRequest(
          url: Uri.parse(
            ApiConstants.vehicleDocumentUploadEndpoint(vehicleId, docType),
          ),
          accessToken: token.value,
          documentType: docType,
          bytes: pages.first,
          qcToken: qcToken,
          extraPages: pages.sublist(1),
          pageLabels: pageLabels,
          expiryDate: expiryDate,
        );
        final streamed = await request.send().timeout(_uploadTimeout);
        return http.Response.fromStream(streamed).timeout(_uploadTimeout);
      }

      var response = await send();
      // A re-upload (expired insurance, rejected registration) can come days
      // after login: the access token is often stale by then — refresh and
      // retry once.
      if (response.statusCode == 401 && await refreshToken()) {
        response = await send();
      }
      debugPrint('Vehicle document upload status: ${response.statusCode}');
      if (response.statusCode == 200 || response.statusCode == 201) {
        return true;
      }
      String message = 'Upload failed';
      try {
        final data = json.decode(response.body);
        final detail = data['detail'];
        message = detail is Map
            ? (detail['message']?.toString() ?? message)
            : (detail?.toString() ?? data['message']?.toString() ?? message);
      } catch (_) {}
      RidenSnackbar.error(title: 'Error', message: message);
      return false;
    } catch (e) {
      RidenSnackbar.error(
        title: 'Error',
        message: 'Connection error during upload',
      );
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// Uploads a newly taken profile photo and submits it for admin
  /// review: POST /uploads/profile-photo (multipart) returns the stored
  /// /uploads URL, then PUT /drivers/profile {profile_picture} creates
  /// the pending change request — the live photo only changes once an
  /// admin approves it in the ops console. The local copy keeps showing
  /// immediately so the driver sees their new photo while it's pending.
  /// A driver's first photo (signed up without one) is applied at once
  /// (`applied_fields: [profile_picture]`): the avatar updates now.
  Future<bool> updateProfilePhoto(String filePath) async {
    try {
      final root = ApiConstants.baseUrl.replaceAll('/auth', '');
      final req = http.MultipartRequest(
        'POST',
        Uri.parse('$root/uploads/profile-photo'),
      );
      // Declare the real image type: fromPath alone sends
      // application/octet-stream, which the API refuses.
      final bytes = await File(filePath).readAsBytes();
      final type = imageTypeOf(bytes);
      if (type == null) {
        RidenSnackbar.error(
          title: 'Upload failed',
          message: 'Please use a JPEG or PNG photo.',
        );
        return false;
      }
      req.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: type.subtype == 'png' ? 'photo.png' : 'photo.jpg',
          contentType: type,
        ),
      );
      final streamed = await req.send().timeout(const Duration(seconds: 30));
      final res = await http.Response.fromStream(streamed);
      if (res.statusCode != 200 && res.statusCode != 201) {
        RidenSnackbar.error(
          title: 'Upload failed',
          message: 'Could not upload your photo. Please try again.',
        );
        return false;
      }
      final url = (json.decode(res.body) as Map<String, dynamic>)['url'];
      if (url == null) return false;

      final put = await http
          .put(
            Uri.parse(ApiConstants.updateDriverProfileEndpoint),
            headers: {
              'Authorization': 'Bearer ${token.value}',
              'Content-Type': 'application/json',
            },
            body: json.encode({'profile_picture': url}),
          )
          .timeout(const Duration(seconds: 20));
      if (put.statusCode == 200 || put.statusCode == 201) {
        Object? body;
        try {
          body = json.decode(put.body);
        } catch (_) {}
        // A driver's first photo applies at once; a change is reviewed.
        final result = ProfilePhotoUpdate.parse(
          body,
          uploadedUrl: url.toString(),
        );
        if (result.applied) {
          final live = result.url;
          if (live != null && live.isNotEmpty && !isQuarantinedPhotoUrl(live)) {
            userAvatar.value = live;
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('user_avatar', live);
          } else {
            unawaited(refreshProfile());
          }
          unawaited(DriverActivationService.I.refresh());
          RidenSnackbar.success(
            title: 'Profile photo added',
            message: 'Your photo is on your profile now.',
          );
          return true;
        }
        RidenSnackbar.success(
          title: 'Submitted for Review',
          message:
              'Your new profile photo will appear once an admin approves it.',
        );
        return true;
      }
      RidenSnackbar.error(
        title: 'Error',
        message: 'Could not submit your photo for review.',
      );
      return false;
    } catch (_) {
      RidenSnackbar.error(title: 'Error', message: 'Connection error');
      return false;
    }
  }

  /// PUT /drivers/profile {first_name, last_name, email, phone, gender,
  /// profile_picture} — persists real profile edits to the backend.
  /// Gender/profile picture apply immediately; name/email/phone (and
  /// license/market, changed elsewhere) instead go into a pending
  /// change request that only takes effect once an admin approves it —
  /// the response says which via `requires_approval`/`pending_request`,
  /// so those specific fields must NOT be written to local state yet or a
  /// still-pending edit would look already applied until the next full
  /// profile refresh silently reverted it.
  Future<({bool success, bool pending, String message})> updateProfile({
    String? firstName,
    String? lastName,
    String? email,
    String? phone,
    String? gender,
    String? phoneVerificationToken,
  }) async {
    isLoading.value = true;
    try {
      final Map<String, dynamic> body = {};
      if (firstName != null) body['first_name'] = firstName;
      if (lastName != null) body['last_name'] = lastName;
      if (email != null) body['email'] = email;
      if (phone != null) body['phone'] = phone;
      if (gender != null) body['gender'] = gender;
      if (phone != null && phoneVerificationToken != null) {
        body['phone_verification_token'] = phoneVerificationToken;
      }

      final response = await http.put(
        Uri.parse(ApiConstants.updateDriverProfileEndpoint),
        headers: {
          'Authorization': 'Bearer ${token.value}',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: json.encode(body),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        final dynamic data = response.body.isNotEmpty
            ? json.decode(response.body)
            : null;
        final pendingRequest = data is Map<String, dynamic>
            ? data['pending_request']
            : null;
        final requiresApproval =
            data is Map<String, dynamic> && data['requires_approval'] == true;

        final gatedFields =
            requiresApproval && pendingRequest is Map<String, dynamic>
            ? ((pendingRequest['changes'] as List?) ?? [])
                  .map((c) => c is Map ? c['field'] as String? : null)
                  .whereType<String>()
                  .toSet()
            : <String>{};

        await saveUserData(
          id: userId.value,
          firstName: gatedFields.contains('first_name')
              ? userFirstName.value
              : (firstName ?? userFirstName.value),
          lastName: gatedFields.contains('last_name')
              ? userLastName.value
              : (lastName ?? userLastName.value),
          name:
              (gatedFields.contains('first_name') ||
                  gatedFields.contains('last_name'))
              ? '${userFirstName.value} ${userLastName.value}'.trim()
              : '${firstName ?? userFirstName.value} ${lastName ?? userLastName.value}'
                    .trim(),
          email: gatedFields.contains('email')
              ? userEmail.value
              : (email ?? userEmail.value),
          phone: gatedFields.contains('phone')
              ? userPhone.value
              : (phone ?? userPhone.value),
          gender: gender ?? userGender.value,
          avatar: userAvatar.value,
          authToken: token.value,
          isApprvd: isApproved.value,
          hasVeh: hasVehicle.value,
        );

        if (requiresApproval) {
          if (pendingRequest is Map<String, dynamic>) {
            pendingChangeRequests.value = [
              pendingRequest,
              ...pendingChangeRequests.where(
                (r) => r['id'] != pendingRequest['id'],
              ),
            ];
          }
          final message =
              (data['message'] as String?) ??
              'Your changes were submitted for admin approval.';
          RidenSnackbar.success(
            title: 'Submitted for Review',
            message: message,
          );
          return (success: true, pending: true, message: message);
        }

        RidenSnackbar.success(
          title: 'Success',
          message: 'Profile updated successfully',
        );
        return (
          success: true,
          pending: false,
          message: 'Profile updated successfully',
        );
      } else {
        final data = response.body.isNotEmpty ? json.decode(response.body) : {};
        final String errorMessage =
            (data['message'] ??
                    (data['detail'] is String ? data['detail'] : null) ??
                    'Failed to update profile')
                .toString();
        RidenSnackbar.error(title: 'Error', message: errorMessage);
        return (success: false, pending: false, message: errorMessage);
      }
    } catch (e) {
      _log('Update Profile Error: $e');
      RidenSnackbar.error(title: 'Error', message: 'Connection error');
      return (success: false, pending: false, message: 'Connection error');
    } finally {
      isLoading.value = false;
    }
  }

  /// GET /drivers/profile/change-requests — lets the Account sheet show
  /// "Pending review" next to a field with an outstanding admin-approval
  /// request instead of the edit silently looking ignored.
  Future<void> fetchChangeRequests() async {
    try {
      final response = await http.get(
        Uri.parse(ApiConstants.driverProfileChangeRequestsEndpoint),
        headers: {
          'Authorization': 'Bearer ${token.value}',
          'Accept': 'application/json',
        },
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final data = json.decode(response.body);
        if (data is List) {
          final all = data.whereType<Map<String, dynamic>>().toList();
          pendingChangeRequests.value = all
              .where((r) => r['status'] == 'pending')
              .toList();
          rejectedChangeRequest.value = latestRejectedChangeRequest(
            all,
            DateTime.now(),
          );
        }
      }
    } catch (e) {
      _log('fetchChangeRequests error: $e');
    }
  }

  /// The most recent request an admin rejected within the last 14 days (by
  /// `reviewed_at`), or null. A request the driver submitted after that
  /// rejection (still pending, or since approved) supersedes it.
  @visibleForTesting
  static Map<String, dynamic>? latestRejectedChangeRequest(
    List<Map<String, dynamic>> requests,
    DateTime now,
  ) {
    DateTime? at(dynamic v) =>
        v == null ? null : DateTime.tryParse(v.toString())?.toUtc();
    Map<String, dynamic>? latest;
    DateTime? latestAt;
    for (final r in requests) {
      if (r['status'] != 'rejected') continue;
      final reviewed = at(r['reviewed_at']);
      if (reviewed == null) continue;
      if (now.toUtc().difference(reviewed) > const Duration(days: 14)) {
        continue;
      }
      if (latestAt == null || reviewed.isAfter(latestAt)) {
        latest = r;
        latestAt = reviewed;
      }
    }
    if (latest == null) return null;
    final superseded = requests.any((r) {
      if (r['status'] != 'pending' && r['status'] != 'approved') return false;
      final created = at(r['created_at']);
      return created != null && created.isAfter(latestAt!);
    });
    return superseded ? null : latest;
  }

  /// A `profile_change_reviewed` push or socket frame: an admin approved or
  /// rejected a gated edit. Re-read the requests (badges, rejection note)
  /// and the profile (an approval changes it).
  Future<void> onProfileChangeReviewed() async {
    if (token.value.isEmpty) return;
    await fetchChangeRequests();
    await refreshProfile();
  }

  /// DELETE /drivers/profile/change-requests/{id} — withdraws a change
  /// before an admin reviews it.
  Future<bool> cancelChangeRequest(String requestId) async {
    try {
      final response = await http.delete(
        Uri.parse(
          '${ApiConstants.driverProfileChangeRequestsEndpoint}/$requestId',
        ),
        headers: {
          'Authorization': 'Bearer ${token.value}',
          'Accept': 'application/json',
        },
      );
      if (response.statusCode == 200) {
        pendingChangeRequests.removeWhere((r) => r['id'] == requestId);
        return true;
      }
    } catch (e) {
      _log('cancelChangeRequest error: $e');
    }
    return false;
  }

  /// FastAPI error bodies are `{"detail": "..."}` or `{"detail": {"message": "..."}}`.
  String? errorMessage(dynamic data) {
    if (data is! Map) return null;
    final detail = data['detail'];
    if (detail is String) return detail;
    if (detail is Map) {
      return detail['message']?.toString() ?? detail['code']?.toString();
    }
    return null;
  }

  bool? serverEmailVerification(Map user) {
    final value =
        user['email_verified'] ??
        user['is_email_verified'] ??
        user['emailVerified'];
    if (value is bool) return value;
    final verifiedAt = user['email_verified_at'];
    if (verifiedAt is String) return verifiedAt.trim().isNotEmpty;
    return null;
  }

  bool isEmailVerifiedFor(String email) {
    final address = email.trim().toLowerCase();
    if (address.isEmpty || !emailVerified.value) return false;

    final confirmedAddress = verifiedEmail.value.trim().toLowerCase();
    if (confirmedAddress.isNotEmpty) return confirmedAddress == address;
    return userEmail.value.trim().toLowerCase() == address;
  }

  /// POST /auth/send-verification-email — the backend now generates the
  /// Firebase verification link itself (Admin SDK) and mails it through its
  /// own SMTP (Zoho) instead of letting Firebase send it from its default
  /// sender, which is what was landing in spam. No request body: the
  /// address is whatever this account already has on file, never something
  /// the client passes — so this only ever verifies the email already
  /// saved to the driver's profile, not unsaved text sitting in a field.
  /// [email] is used only for the success message.
  ///
  /// This replaces the old linkWithCredential()/verifyBeforeUpdateEmail()
  /// dance entirely: the client no longer touches Firebase at all for the
  /// send step (no session revocation, no "requires-recent-login", no
  /// "provider-already-linked"). checkEmailVerification() below is
  /// unchanged — the driver still clicks the link, then the app still does
  /// reload() -> getIdToken(true) -> POST /auth/verify-email.
  Future<bool> sendEmailVerificationLink(
    String email, {
    bool retried = false,
  }) async {
    try {
      final response = await http.post(
        Uri.parse(ApiConstants.sendVerificationEmailEndpoint),
        headers: {
          'Authorization': 'Bearer ${token.value}',
          'Accept': 'application/json',
        },
      );
      if (response.statusCode == 200) {
        RidenSnackbar.success(
          title: 'Verification Sent',
          message: 'Check $email for a verification link.',
        );
        return true;
      }
      if (response.statusCode == 429) {
        RidenSnackbar.error(
          title: 'Too Many Requests',
          message:
              'Please wait a bit before requesting another verification email.',
        );
        return false;
      }
      if (response.statusCode == 401 && !retried) {
        final reAuthed = await refreshToken();
        if (reAuthed) {
          return sendEmailVerificationLink(email, retried: true);
        }
      }
      final data = response.body.isNotEmpty ? json.decode(response.body) : null;
      _log('[email-verify] send failed: ${response.statusCode}');
      RidenSnackbar.error(
        title: 'Error',
        message: errorMessage(data) ?? 'Could not send verification email.',
      );
      return false;
    } catch (e) {
      _log('[email-verify] send failed (non-HTTP): $e');
      RidenSnackbar.error(title: 'Error', message: 'Connection error');
      return false;
    }
  }

  /// Call after the driver says they've clicked the link (or on a poll while
  /// a "check your inbox" screen is open). Firebase's cached token is stale
  /// until reload(), so this always forces a fresh one before asking the
  /// backend — see POST /auth/verify-email's own docstring for why.
  Future<bool> checkEmailVerification({bool retried = false}) async {
    try {
      final user = _firebaseAuth.currentUser;
      if (user == null) {
        _log(
          '[email-verify] check: no Firebase user — using server profile state',
        );
        return isEmailVerifiedFor(userEmail.value);
      }

      try {
        await user.reload();
      } on FirebaseAuthException catch (e) {
        // The session was revoked (an email CHANGE does this). We cannot
        // prove anything from here — the driver re-authenticates by phone and
        // this runs again with a live session.
        _log(
          '[email-verify] check: reload failed (${e.code}) — session revoked',
        );
        return await unconfirmed('no confirmation');
      }

      final freshUser = _firebaseAuth.currentUser;
      _log(
        '[email-verify] check: firebaseVerified=${freshUser?.emailVerified}',
      );

      // Firebase is the authority. A "no" here must clear any saved yes —
      // otherwise a stale flag keeps showing "Email verified" to a driver who
      // never verified anything.
      if (freshUser != null && !freshUser.emailVerified) {
        await setUnverified();
        return false;
      }

      final idToken = await freshUser?.getIdToken(true);
      if (idToken == null) {
        _log('[email-verify] check: no id token');
        return await unconfirmed('no confirmation');
      }

      final response = await http.post(
        Uri.parse(ApiConstants.verifyEmailEndpoint),
        headers: {
          'Authorization': 'Bearer ${token.value}',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: json.encode({'id_token': idToken}),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final verified = data['email_verified'] == true;
        if (verified) {
          emailVerified.value = true;
          final firebaseEmail = (freshUser?.email ?? '').trim();
          final confirmed = firebaseEmail.isNotEmpty
              ? firebaseEmail
              : userEmail.value.trim();
          if (confirmed.isNotEmpty) {
            verifiedEmail.value = confirmed;
            // Keep the profile's copy in step so every screen reading
            // userEmail sees the address that was just verified.
            if (userEmail.value.trim().toLowerCase() !=
                confirmed.toLowerCase()) {
              userEmail.value = confirmed;
            }
          }
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setBool('email_verified', true);
            if (confirmed.isNotEmpty) {
              await prefs.setString('verified_email', confirmed);
              await prefs.setString('user_email', confirmed);
            }
          } catch (_) {}
          // Best effort: let the backend's own record win if it disagrees.
          try {
            await refreshProfile();
          } catch (_) {}
        }
        return verified;
      }
      if (response.statusCode == 401 && !retried) {
        // The app's own short-lived access token — separate from the Firebase
        // ID token above — has expired. This is the common case here: the
        // driver is away in their mail app for a while before coming back to
        // tap the link, easily longer than the token's lifetime. Recover the
        // same way refreshProfile() does, then retry once, or a driver who
        // genuinely verified keeps seeing "not verified" until they relaunch.
        _log(
          '[email-verify] check: /auth/verify-email -> 401, refreshing token and retrying',
        );
        final reAuthed = await refreshToken();
        if (reAuthed) return checkEmailVerification(retried: true);
      }
      _log(
        '[email-verify] check: /auth/verify-email -> ${response.statusCode}',
      );
      return await unconfirmed('no confirmation');
    } catch (e) {
      _log('[email-verify] check failed: $e');
      return await unconfirmed('no confirmation');
    }
  }

  /// No trustworthy answer available. Deliberately returns false instead of
  /// falling back to a saved flag or a profile field: a wrong "verified" lets
  /// an unverified driver go online, which is the failure that actually costs
  /// something. The revoked-session case is handled by re-authenticating.
  /// Clears a saved verification. Called whenever Firebase positively says the
  /// mailbox is not verified, so a wrongly-persisted flag cannot survive.
  Future<void> setUnverified() async {
    emailVerified.value = false;
    verifiedEmail.value = '';
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('email_verified', false);
      await prefs.remove('verified_email');
    } catch (_) {}
  }

  Future<bool> unconfirmed(String why) async {
    _log('[email-verify] cannot confirm ($why) — treating as unverified');
    return false;
  }

  // --- FIREBASE AUTHENTICATION --- //

  bool isGoogleSignInInitialized = false;

  /// Splits a provider's display name into (firstName, lastName) for the
  /// backend's first_name/last_name fields, preferring [primary] (the
  /// provider's own profile) over [fallback] (Firebase's cached
  /// displayName). Both null when neither source has a real name, so a
  /// caller can tell "no name" apart from a placeholder and skip sending it
  /// — never overwriting an already-stored name with a blank one.
  ({String? firstName, String? lastName}) _splitDisplayName(
    String? primary,
    String? fallback,
  ) {
    final raw = (primary != null && primary.trim().isNotEmpty)
        ? primary.trim()
        : fallback?.trim();
    if (raw == null || raw.isEmpty) {
      return (firstName: null, lastName: null);
    }
    final parts = raw.split(RegExp(r'\s+'));
    return (
      firstName: parts.first,
      lastName: parts.length > 1 ? parts.sublist(1).join(' ') : '',
    );
  }

  Future<UserCredential?> signInWithGoogle() async {
    isLoading.value = true;
    pendingDeviceCheck.value = null;
    pendingPhoneRegistration.value = null;
    try {
      late final UserCredential userCredential;
      String? googleDisplayName;

      if (kIsWeb) {
        final provider = GoogleAuthProvider()..addScope('email');
        userCredential = await _firebaseAuth.signInWithPopup(provider);
      } else {
        if (!isGoogleSignInInitialized) {
          await GoogleSignIn.instance.initialize(
            serverClientId:
                '900179683499-1gae0d7su3t8inr0pcgkvh4uu6uubgeb.apps.googleusercontent.com',
          );
          isGoogleSignInInitialized = true;
        }

        final GoogleSignInAccount googleUser = await GoogleSignIn.instance
            .authenticate();
        googleDisplayName = googleUser.displayName;

        final GoogleSignInAuthentication googleAuth = googleUser.authentication;
        final googleIdToken = googleAuth.idToken;
        if (googleIdToken == null) {
          RidenSnackbar.error(
            title: 'Google sign-in failed',
            message:
                'Google did not provide an ID token. Check the Android OAuth setup and try again.',
          );
          return null;
        }

        final OAuthCredential credential = GoogleAuthProvider.credential(
          idToken: googleIdToken,
        );
        userCredential = await _firebaseAuth.signInWithCredential(credential);
      }

      // Exchange the Firebase identity for a REAL backend session via
      // POST /auth/social-login {provider, id_token} — mints our own
      // access_token/refresh_token for an EXISTING account matching this
      // Google email (login-only: does not create a new account).
      final user = userCredential.user;
      final idToken = await user?.getIdToken();
      if (user == null || idToken == null) {
        RidenSnackbar.error(
          title: 'Error',
          message: 'Could not sign in with Google.',
        );
        return null;
      }

      // Google's own account object carries the real name even when
      // Firebase's cached user.displayName hasn't picked it up (e.g. an
      // account first created under another provider and later linked to
      // Google) — prefer it, falling back to Firebase's copy.
      final split = _splitDisplayName(googleDisplayName, user.displayName);

      final response = await http.post(
        Uri.parse(ApiConstants.socialLoginEndpoint),
        headers: {'Content-Type': 'application/json'},
        body: json.encode(
          DeviceController.attach({
            'provider': 'google',
            'id_token': idToken,
            // This build finishes a `phone_registration_required` answer.
            'phone_registration_supported': true,
            // Ask for the driver side, as the password login does: without
            // it a dual-role or passenger account gets a passenger session.
            'role': 'driver',
            // Only sent when Google actually gave us a name — omitting it
            // otherwise keeps an already-stored name from ever being
            // overwritten by a placeholder.
            if (split.firstName != null) 'first_name': split.firstName,
            if (split.lastName != null) 'last_name': split.lastName,
          }),
        ),
      );

      final data = json.decode(response.body);
      if (response.statusCode == 200) {
        final firstName = split.firstName ?? 'Driver';
        final lastName = split.lastName ?? '';
        final uid = user.uid;
        final displayName = split.firstName == null
            ? 'Driver'
            : '$firstName${lastName.isEmpty ? '' : ' $lastName'}';
        final email = user.email ?? '';
        final phone = user.phoneNumber ?? '';
        final photo = user.photoURL ?? '';

        Future<void> finish(Map tokens) async {
          await saveUserData(
            id: uid,
            firstName: firstName,
            lastName: lastName,
            name: displayName,
            email: email,
            phone: phone,
            avatar: photo,
            authToken: tokens['access_token'].toString(),
            refreshToken: tokens['refresh_token']?.toString(),
            // Never assume approval or a vehicle: refreshProfile() (below)
            // reads the real is_verified flag and fetchMyVehicle the real
            // vehicle — hardcoding true let unapproved drivers skip
            // Compliance and showed a car they don't have.
            isApprvd: false,
            hasVeh: false,
          );
          await _captureOnboardingFlag(tokens);
          await refreshProfile();
          _onSessionStarted();
        }

        // Same phone step-up as the password login (account-takeover guard).
        if (_isMfaRequired(data)) {
          _beginDeviceCheck(
            data,
            phoneHint: phone.isNotEmpty ? phone : userPhone.value,
            finish: finish,
            resend: () async {
              await signInWithGoogle();
            },
          );
          return null;
        }
        if (_beginPhoneRegistration(data, finish: finish)) return null;
        final access = data['access_token'];
        if (access != null) {
          await finish(data as Map);
          RidenSnackbar.success(
            title: 'Success',
            message: 'Signed in with Google',
          );
          return userCredential;
        }
      }

      final msg = response.statusCode == 404
          ? 'No account found for this Google email. Please sign up first.'
          : (data['detail']?.toString() ?? 'Could not sign in with Google.');
      RidenSnackbar.error(title: 'Login failed', message: msg);
      await _firebaseAuth
          .signOut(); // don't leave a Firebase-only session without a backend token
      return null;
    } on FirebaseAuthException catch (e) {
      _log('Google Sign-In Error (Firebase): $e');
      RidenSnackbar.error(
        title: 'Firebase Error',
        message: e.message ?? 'Sign-In failed',
      );
      return null;
    } catch (e) {
      _log('Google Sign-In General Error: $e');
      final errorMsg = e.toString();
      final displayMsg = errorMsg.length > 150
          ? '${errorMsg.substring(0, 150)}...\n(See terminal for full error)'
          : errorMsg;
      RidenSnackbar.error(title: 'Google Auth Error', message: displayMsg);
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  /// Apple returns the email (real, or a Hide My Email relay address like
  /// `xxxxx@privaterelay.appleid.com`) only on the FIRST authorization for
  /// this app; every later sign-in gets null back. Picks the right value to
  /// cache locally without ever blanking out a previously-saved one —
  /// refreshProfile() still fetches the backend's own copy right after, but
  /// only overwrites it on success.
  @visibleForTesting
  static String resolveAppleEmail(
    String? appleReturnedEmail,
    String cachedEmail,
  ) => appleReturnedEmail ?? cachedEmail;

  /// Apple uses the same login-only contract as [signInWithGoogle]: the Firebase
  /// identity is exchanged for a REAL backend session via
  /// POST /auth/social-login {provider, id_token}. It does not create an account.
  ///
  /// Apple only releases the name and email on the FIRST authorization for an
  /// app, and the email may be a private relay address. On every later sign-in
  /// both come back null, so we fall back to the backend profile.
  Future<UserCredential?> signInWithApple() async {
    isLoading.value = true;
    pendingDeviceCheck.value = null;
    pendingPhoneRegistration.value = null;
    try {
      // Firebase caches the signed-in user in the iOS keychain, and that cache
      // survives a bundle-ID change. A user minted under a different bundle ID
      // fails with [firebase_auth/invalid-user-token] "accessToken or
      // refreshToken is nil". Clearing it first makes the flow idempotent.
      if (_firebaseAuth.currentUser != null) {
        await _firebaseAuth.signOut();
      }

      final appleProvider = AppleAuthProvider()
        ..addScope('email')
        ..addScope('name');

      final UserCredential userCredential = await _firebaseAuth
          .signInWithProvider(appleProvider);

      final user = userCredential.user;
      final idToken = await user?.getIdToken();
      if (user == null || idToken == null) {
        RidenSnackbar.error(
          title: 'Error',
          message: 'Could not sign in with Apple.',
        );
        return null;
      }

      // Apple only releases the name on the first authorization; after that
      // Firebase's cached user.displayName is the only place it still lives.
      final split = _splitDisplayName(user.displayName, null);
      // Same for the email (real or a Hide My Email relay address) — Apple
      // only returns it on that first authorization too.
      final appleEmail = user.email;

      final response = await http.post(
        Uri.parse(ApiConstants.socialLoginEndpoint),
        headers: {'Content-Type': 'application/json'},
        body: json.encode(
          DeviceController.attach({
            'provider': 'apple',
            'id_token': idToken,
            // This build finishes a `phone_registration_required` answer.
            'phone_registration_supported': true,
            // Driver side, as the password login (see Google above).
            'role': 'driver',
            // Only sent when we actually have a name (first authorization,
            // or Firebase's cache from it) — omitting it otherwise keeps an
            // already-stored name from ever being overwritten by a
            // placeholder.
            if (split.firstName != null) 'first_name': split.firstName,
            if (split.lastName != null) 'last_name': split.lastName,
          }),
        ),
      );

      final data = json.decode(response.body);
      if (_isMfaRequired(data)) {
        final firstName = split.firstName ?? 'Driver';
        final lastName = split.lastName ?? '';
        final uid = user.uid;
        final displayName = split.firstName == null
            ? 'Driver'
            : '$firstName${lastName.isEmpty ? '' : ' $lastName'}';
        final email = resolveAppleEmail(appleEmail, userEmail.value);
        final phone = user.phoneNumber ?? '';
        final photo = user.photoURL ?? '';

        Future<void> finish(Map tokens) async {
          await saveUserData(
            id: uid,
            firstName: firstName,
            lastName: lastName,
            name: displayName,
            email: email,
            phone: phone,
            avatar: photo,
            authToken: tokens['access_token'].toString(),
            refreshToken: tokens['refresh_token']?.toString(),
            isApprvd: false,
            hasVeh: false,
          );
          await _captureOnboardingFlag(tokens);
          await refreshProfile();
          _onSessionStarted();
        }

        _beginDeviceCheck(
          data,
          phoneHint: phone.isNotEmpty ? phone : userPhone.value,
          emailAddress: email,
          finish: finish,
        );
        return null;
      }

      if (response.statusCode == 200) {
        final firstName = split.firstName ?? 'Driver';
        final lastName = split.lastName ?? '';
        final uid = user.uid;
        final displayName = split.firstName == null
            ? 'Driver'
            : '$firstName${lastName.isEmpty ? '' : ' $lastName'}';
        final email = resolveAppleEmail(appleEmail, userEmail.value);
        final phone = user.phoneNumber ?? '';
        final photo = user.photoURL ?? '';

        Future<void> finish(Map tokens) async {
          await saveUserData(
            id: uid,
            firstName: firstName,
            lastName: lastName,
            name: displayName,
            email: email,
            phone: phone,
            avatar: photo,
            authToken: tokens['access_token'].toString(),
            refreshToken: tokens['refresh_token']?.toString(),
            // Never assume approval or a vehicle: refreshProfile() (below)
            // reads the real is_verified flag and fetchMyVehicle the real
            // vehicle — hardcoding true let unapproved drivers skip
            // Compliance and showed a car they don't have.
            isApprvd: false,
            hasVeh: false,
          );
          await _captureOnboardingFlag(tokens);
          await refreshProfile();
          _onSessionStarted();
        }

        // Same phone step-up as the password login (account-takeover guard).
        if (_isMfaRequired(data)) {
          _beginDeviceCheck(
            data,
            phoneHint: phone.isNotEmpty ? phone : userPhone.value,
            finish: finish,
            resend: () async {
              await signInWithApple();
            },
          );
          return null;
        }
        if (_beginPhoneRegistration(data, finish: finish)) return null;
        final access = data['access_token'];
        if (access != null) {
          await finish(data as Map);
          RidenSnackbar.success(
            title: 'Success',
            message: 'Signed in with Apple',
          );
          return userCredential;
        }
      }

      final msg = response.statusCode == 404
          ? 'No account found for this Apple ID. Please sign up first.'
          : (data['detail']?.toString() ?? 'Could not sign in with Apple.');
      RidenSnackbar.error(title: 'Login failed', message: msg);
      await _firebaseAuth
          .signOut(); // don't leave a Firebase-only session without a backend token
      return null;
    } on FirebaseAuthException catch (e) {
      // Dismissing the Apple sheet is a normal outcome, not something to alert on.
      if (e.code == 'canceled' || e.code == 'web-context-canceled') {
        return null;
      }
      _log('Apple Sign-In Error (Firebase): $e');
      RidenSnackbar.error(
        title: 'Firebase Error',
        message: e.message ?? 'Sign-In failed',
      );
      return null;
    } catch (e) {
      _log('Apple Sign-In General Error: $e');
      final errorMsg = e.toString();
      final displayMsg = errorMsg.length > 150
          ? '${errorMsg.substring(0, 150)}...\n(See terminal for full error)'
          : errorMsg;
      RidenSnackbar.error(title: 'Apple Auth Error', message: displayMsg);
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  /// Login only: [onVerified] fires (with success=true) after the phone is
  /// Firebase-verified AND exchanged for a real backend session. [purpose]
  /// distinguishes login from other flows if this is ever reused.
  Future<bool> verifyPhoneNumber(
    String phoneNumber, {
    void Function(bool success)? onVerified,
    String purpose = 'login',
  }) async {
    isLoading.value = true;
    final codeSent = Completer<bool>();
    void finishVerification(bool sent) {
      if (!codeSent.isCompleted) codeSent.complete(sent);
    }

    try {
      await _firebaseAuth.verifyPhoneNumber(
        phoneNumber: phoneNumber,
        verificationCompleted: (PhoneAuthCredential credential) async {
          try {
            final UserCredential userCredential = await _firebaseAuth
                .signInWithCredential(credential);
            final ok = await exchangePhoneForBackendSession(
              userCredential,
              phoneNumber,
              purpose,
            );
            if (ok) {
              RidenSnackbar.success(
                title: 'Success',
                message: 'Phone number verified automatically',
              );
            }
            if (onVerified != null) {
              onVerified(ok);
            } else if (ok) {
              Get.offAllNamed('/home');
            }
          } catch (e) {
            _log('Phone automatic verification Error: $e');
            RidenSnackbar.error(
              title: 'Error',
              message: 'Phone verification could not be completed.',
            );
            onVerified?.call(false);
          } finally {
            finishVerification(false);
          }
        },
        verificationFailed: (FirebaseAuthException e) {
          _log('Phone Auth Error: $e');
          RidenSnackbar.error(
            title: 'Error',
            message: e.message ?? 'Phone verification failed',
          );
          finishVerification(false);
        },
        codeSent: (String verId, int? resendToken) {
          verificationId.value = verId;
          RidenSnackbar.success(
            title: 'Code Sent',
            message: 'OTP sent to $phoneNumber',
          );
          finishVerification(true);
        },
        codeAutoRetrievalTimeout: (String verId) {
          verificationId.value = verId;
          finishVerification(false);
        },
      );
      return await codeSent.future.timeout(
        const Duration(seconds: 35),
        onTimeout: () {
          RidenSnackbar.error(
            title: 'Error',
            message: 'Phone verification timed out. Please try again.',
          );
          return false;
        },
      );
    } catch (e) {
      _log('Phone Auth Error: $e');
      RidenSnackbar.error(
        title: 'Error',
        message: 'Phone verification could not be started. Please try again.',
      );
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// Confirms [smsCode] against the stored verificationId (Firebase), then
  /// exchanges the resulting Firebase identity for a REAL backend session via
  /// POST /otp/verify. Returns the UserCredential only if BOTH steps succeed.
  Future<UserCredential?> verifyOTP(
    String smsCode, {
    String purpose = 'login',
  }) async {
    isLoading.value = true;
    try {
      PhoneAuthCredential credential = PhoneAuthProvider.credential(
        verificationId: verificationId.value,
        smsCode: smsCode,
      );
      final UserCredential userCredential = await _firebaseAuth
          .signInWithCredential(credential);
      final phone = userCredential.user?.phoneNumber ?? '';
      final ok = await exchangePhoneForBackendSession(
        userCredential,
        phone,
        purpose,
      );
      if (!ok) return null;
      RidenSnackbar.success(
        title: 'Success',
        message: 'Phone verified successfully',
      );
      return userCredential;
    } on FirebaseAuthException catch (e) {
      _log('OTP Verification Error: $e');
      RidenSnackbar.error(title: 'Error', message: e.message ?? 'Invalid OTP');
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  /// Exchanges a Firebase-verified phone credential for a REAL backend
  /// session via POST /otp/verify {phone, id_token, purpose}. The backend
  /// verifies the Firebase ID token itself and only returns tokens for an
  /// EXISTING account (login-only — never creates one).
  Future<bool> exchangePhoneForBackendSession(
    UserCredential userCredential,
    String phone,
    String purpose,
  ) async {
    try {
      final user = userCredential.user;
      final idToken = await user?.getIdToken();
      if (user == null || idToken == null || idToken.isEmpty) {
        RidenSnackbar.error(
          title: 'Error',
          message: 'Could not verify phone. Please try again.',
        );
        return false;
      }

      return await _exchangePhoneIdToken(user, phone, idToken, purpose);
    } on SocketException catch (e) {
      _log('Phone backend verification network error: $e');
      RidenSnackbar.error(
        title: 'Connection error',
        message:
            "Couldn't reach the sign-in server. Check your internet connection and try again.",
      );
      return false;
    } on TimeoutException catch (e) {
      _log('Phone backend verification timed out: $e');
      RidenSnackbar.error(
        title: 'Request timed out',
        message: 'The sign-in server did not respond. Please try again.',
      );
      return false;
    } on FormatException catch (e) {
      _log('Phone backend returned an invalid response: $e');
      RidenSnackbar.error(
        title: 'Server error',
        message:
            'The sign-in server returned an invalid response. Please try again.',
      );
      return false;
    } catch (e) {
      _log('Phone backend verification error: $e');
      RidenSnackbar.error(
        title: 'Error',
        message: 'Phone verification failed. Please try again.',
      );
      return false;
    }
  }

  Future<bool> _exchangePhoneIdToken(
    User user,
    String phone,
    String idToken,
    String purpose,
  ) async {
    try {
      final response = await http
          .post(
            Uri.parse(ApiConstants.verifyOtpEndpoint),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: json.encode(
              DeviceController.attach({
                'phone': phone,
                'id_token': idToken,
                'purpose': purpose,
                'role': 'driver',
              }),
            ),
          )
          .timeout(const Duration(seconds: 20));
      _log('Phone backend verification response: ${response.statusCode}');

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        if (decoded is Map) {
          final access = decoded['access_token']?.toString() ?? '';
          if (access.isNotEmpty) {
            await saveUserData(
              id: user.uid,
              firstName: 'Driver',
              lastName: '',
              name: user.displayName ?? 'Driver',
              email: user.email ?? '',
              phone: phone,
              avatar: user.photoURL ?? '',
              authToken: access,
              refreshToken: decoded['refresh_token']?.toString(),
              // See the Google/Apple paths: approval comes from /users/me.
              isApprvd: false,
              hasVeh: false,
            );
            await _captureOnboardingFlag(decoded);
            await refreshProfile();
            _onSessionStarted();
            return true;
          }
        }
        RidenSnackbar.error(
          title: 'Server error',
          message: 'The sign-in server returned an incomplete response.',
        );
        return false;
      }

      Object? decoded;
      try {
        decoded = json.decode(response.body);
      } on FormatException catch (e) {
        _log(
          'Phone backend returned a non-JSON error '
          '(HTTP ${response.statusCode}): $e',
        );
        RidenSnackbar.error(
          title: 'Server error (${response.statusCode})',
          message:
              'The sign-in server returned an unexpected response. Please try again later.',
        );
        return false;
      }
      final detail = decoded is Map ? decoded['detail'] : null;
      final msg = response.statusCode == 404
          ? 'No account found for this phone number. Please sign up.'
          : (detail?.toString() ??
                'The sign-in server could not verify this phone. Please try again.');
      RidenSnackbar.error(
        title: 'Login failed (${response.statusCode})',
        message: msg,
      );
      await _firebaseAuth.signOut();
      return false;
    } on SocketException catch (e) {
      _log('Phone backend verification network error: $e');
      RidenSnackbar.error(
        title: 'Connection error',
        message:
            "Couldn't reach the sign-in server. Check your internet connection and try again.",
      );
      return false;
    } on TimeoutException catch (e) {
      _log('Phone backend verification timed out: $e');
      RidenSnackbar.error(
        title: 'Request timed out',
        message: 'The sign-in server did not respond. Please try again.',
      );
      return false;
    } on FormatException catch (e) {
      _log('Phone backend returned an invalid response: $e');
      RidenSnackbar.error(
        title: 'Server error',
        message:
            'The sign-in server returned an unexpected response. Please try again later.',
      );
      return false;
    } catch (e) {
      _log('Phone backend verification error (${e.runtimeType}): $e');
      RidenSnackbar.error(
        title: 'Sign-in failed',
        message: 'Could not finish phone sign-in. Please try again.',
      );
      return false;
    }
  }

  // --- FIREBASE PHONE OTP (signup verification) --- //
  // These are used by SignupOtpScreen. Unlike verifyOTP() above, they do NOT
  // overwrite the existing logged-in session, because during signup the driver
  // is already authenticated via the backend and we only need to confirm the
  // phone number before continuing to Compliance.

  /// Sends a Firebase SMS OTP to [phoneNumber] (must be E.164, e.g.
  /// +923001234567). Stores the verificationId for [confirmFirebaseOtp].
  /// [onAutoVerified] fires if Android instantly/auto-retrieves the code.
  Future<void> sendFirebaseOtp(
    String phoneNumber, {
    VoidCallback? onAutoVerified,
  }) async {
    isLoading.value = true;
    try {
      await _firebaseAuth.verifyPhoneNumber(
        phoneNumber: phoneNumber,
        timeout: const Duration(seconds: 60),
        verificationCompleted: (PhoneAuthCredential credential) async {
          try {
            await _firebaseAuth.signInWithCredential(credential);
            if (onAutoVerified != null) onAutoVerified();
          } catch (e) {
            _log('Firebase auto-verify sign-in error: $e');
          }
          isLoading.value = false;
        },
        verificationFailed: (FirebaseAuthException e) {
          // e.code is the useful part: e.g. invalid-phone-number,
          // missing-client-identifier, too-many-requests, quota-exceeded.
          _log(
            '❌ Firebase Phone Auth FAILED: code=${e.code} message=${e.message}',
          );
          RidenSnackbar.error(
            title: 'OTP Error',
            message: e.message ?? 'Phone verification failed (${e.code})',
          );
          isLoading.value = false;
        },
        codeSent: (String verId, int? resendToken) {
          verificationId.value = verId;
          RidenSnackbar.success(
            title: 'Code Sent',
            message: 'OTP sent to $phoneNumber',
          );
          isLoading.value = false;
        },
        codeAutoRetrievalTimeout: (String verId) {
          verificationId.value = verId;
        },
      );
    } catch (e) {
      _log('❌ sendFirebaseOtp error: $e');
      RidenSnackbar.error(
        title: 'Error',
        message: 'Could not send OTP. Please try again.',
      );
      isLoading.value = false;
    }
  }

  /// Sends an OTP to a replacement phone number and updates the currently
  /// signed-in Firebase user's phone only after verification.
  Future<void> sendPhoneUpdateOtp(
    String phoneNumber, {
    VoidCallback? onAutoVerified,
  }) async {
    final user = _firebaseAuth.currentUser;
    if (user == null) {
      RidenSnackbar.error(
        title: 'Sign in required',
        message:
            'Please confirm your account before changing your phone number.',
      );
      return;
    }

    isLoading.value = true;
    try {
      await _firebaseAuth.verifyPhoneNumber(
        phoneNumber: phoneNumber,
        timeout: const Duration(seconds: 60),
        verificationCompleted: (PhoneAuthCredential credential) async {
          try {
            await user.updatePhoneNumber(credential);
            if (onAutoVerified != null) onAutoVerified();
          } on FirebaseAuthException catch (e) {
            _log('Phone update auto-verification failed: ${e.code}');
            RidenSnackbar.error(
              title: 'Phone update failed',
              message: e.message ?? 'Could not verify this phone number.',
            );
          } finally {
            isLoading.value = false;
          }
        },
        verificationFailed: (FirebaseAuthException e) {
          _log('Phone update OTP failed: ${e.code}');
          RidenSnackbar.error(
            title: 'OTP Error',
            message: e.message ?? 'Phone verification failed.',
          );
          isLoading.value = false;
        },
        codeSent: (String verId, int? resendToken) {
          verificationId.value = verId;
          RidenSnackbar.success(
            title: 'Code Sent',
            message: 'OTP sent to $phoneNumber',
          );
          isLoading.value = false;
        },
        codeAutoRetrievalTimeout: (String verId) {
          verificationId.value = verId;
        },
      );
    } on FirebaseAuthException catch (e) {
      _log('Phone update OTP request failed: ${e.code}');
      RidenSnackbar.error(
        title: 'OTP Error',
        message: e.message ?? 'Could not send the verification code.',
      );
      isLoading.value = false;
    } catch (e) {
      _log('Phone update OTP request failed: $e');
      RidenSnackbar.error(
        title: 'OTP Error',
        message: 'Could not send the verification code. Please try again.',
      );
      isLoading.value = false;
    }
  }

  /// Confirms the phone-change OTP without signing in as a different Firebase
  /// user, then updates the current user's phone number.
  Future<bool> confirmPhoneUpdateOtp(String smsCode) async {
    final user = _firebaseAuth.currentUser;
    if (user == null || verificationId.value.isEmpty) {
      RidenSnackbar.error(
        title: 'Verification unavailable',
        message: 'Please request a new verification code and try again.',
      );
      return false;
    }

    isLoading.value = true;
    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: verificationId.value,
        smsCode: smsCode,
      );
      await user.updatePhoneNumber(credential);
      RidenSnackbar.success(
        title: 'Phone verified',
        message: 'Your new phone number has been verified.',
      );
      return true;
    } on FirebaseAuthException catch (e) {
      _log('Phone update OTP confirmation failed: ${e.code}');
      RidenSnackbar.error(
        title: 'Phone verification failed',
        message: e.message ?? 'The code is incorrect or expired.',
      );
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// Verifies [smsCode] against the stored verificationId WITHOUT touching the
  /// existing backend session. Returns true on success.
  Future<bool> confirmFirebaseOtp(String smsCode) async {
    if (verificationId.value.isEmpty) {
      RidenSnackbar.error(
        title: 'Error',
        message: 'OTP not sent yet. Please resend the code.',
      );
      return false;
    }
    isLoading.value = true;
    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: verificationId.value,
        smsCode: smsCode,
      );
      await _firebaseAuth.signInWithCredential(credential);
      RidenSnackbar.success(
        title: 'Success',
        message: 'Phone verified successfully',
      );
      return true;
    } on FirebaseAuthException catch (e) {
      _log('❌ confirmFirebaseOtp error: code=${e.code} message=${e.message}');
      RidenSnackbar.error(
        title: 'Invalid OTP',
        message: e.message ?? 'The code is incorrect or expired.',
      );
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  // API-based OTP & Reset Password
  Future<bool> sendOtp(String phone, {String purpose = 'login'}) async {
    isLoading.value = true;
    noAccountFor.value = null;
    lastPhoneLoginEmail = '';
    lastPhoneLoginEmailHint = '';
    lastPhoneLoginRecoveryToken = '';
    try {
      final response = await http.post(
        Uri.parse(ApiConstants.sendOtpEndpoint),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'phone': phone, 'purpose': purpose}),
      );
      if (response.statusCode == 200 || response.statusCode == 201) {
        try {
          final data = json.decode(response.body);
          if (data is Map) {
            lastPhoneLoginEmail = (data['email'] ?? data['account_email'] ?? '')
                .toString()
                .trim();
            lastPhoneLoginEmailHint =
                (data['email_hint'] ?? data['masked_email'] ?? '')
                    .toString()
                    .trim();
            lastPhoneLoginRecoveryToken =
                (data['recovery_token'] ?? data['mfa_token'] ?? '')
                    .toString()
                    .trim();
          }
        } catch (_) {}
        return true;
      }
      if (purpose == 'login' && response.statusCode == 404) {
        // No account for this number: sign-up, not an error.
        noAccountFor.value = phone;
        return false;
      }
      final data = json.decode(response.body);
      RidenSnackbar.error(
        title: 'Error',
        message: data['detail'] ?? 'Failed to send OTP',
      );
      return false;
    } catch (e) {
      RidenSnackbar.error(title: 'Error', message: 'Connection error');
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  Future<bool> forgotPassword(String identifier) async {
    isLoading.value = true;
    try {
      final response = await http.post(
        Uri.parse(ApiConstants.forgotPasswordEndpoint),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'identifier': identifier}),
      );
      if (response.statusCode == 200 || response.statusCode == 201) {
        RidenSnackbar.success(
          title: 'Success',
          message: 'Password reset OTP sent',
        );
        return true;
      }
      final data = json.decode(response.body);
      RidenSnackbar.error(
        title: 'Error',
        message: data['detail'] ?? 'Failed to request password reset',
      );
      return false;
    } catch (e) {
      RidenSnackbar.error(title: 'Error', message: 'Connection error');
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// Two server calls: POST /auth/verify-reset-otp {identifier, code} →
  /// reset_token, then POST /auth/reset-password {reset_token,
  /// new_password}. The previous body {phone, new_password} matched no
  /// schema and 422'd every time, so neither reset flow ever worked.
  Future<bool> resetPassword(
    String identifier,
    String otp,
    String newPassword,
  ) async {
    isLoading.value = true;
    try {
      if (newPassword.length < 8) {
        RidenSnackbar.error(
          title: 'Error',
          message: 'Password must be at least 8 characters',
        );
        return false;
      }
      final verify = await http.post(
        Uri.parse(ApiConstants.verifyResetOtpEndpoint),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'identifier': identifier, 'code': otp.trim()}),
      );
      if (verify.statusCode != 200) {
        String msg = 'Invalid or expired code';
        try {
          final d = json.decode(verify.body)['detail'];
          if (d is String) msg = d;
          if (d is Map && d['message'] != null) msg = d['message'].toString();
        } catch (_) {}
        RidenSnackbar.error(title: 'Error', message: msg);
        return false;
      }
      final resetToken =
          (json.decode(verify.body) as Map)['reset_token']?.toString() ?? '';
      final response = await http.post(
        Uri.parse(ApiConstants.resetPasswordEndpoint),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'reset_token': resetToken,
          'new_password': newPassword,
        }),
      );
      if (response.statusCode == 200 || response.statusCode == 201) {
        RidenSnackbar.success(
          title: 'Success',
          message: 'Password reset successfully',
        );
        return true;
      }
      Map<String, dynamic> data = {};
      try {
        final decoded = json.decode(response.body);
        if (decoded is Map) {
          data = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
      final detail = data['detail']?.toString();
      RidenSnackbar.error(
        title: 'Password reset failed (${response.statusCode})',
        message: detail?.isNotEmpty == true
            ? detail!
            : 'The server rejected the password reset request.',
      );
      return false;
    } catch (e) {
      _log('resetPassword error: $e');
      RidenSnackbar.error(
        title: 'Connection error',
        message: 'Could not reach the password reset server. Try again.',
      );
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    isLoading.value = true;
    try {
      final response = await http.post(
        Uri.parse(ApiConstants.changePasswordEndpoint),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ${token.value}',
        },
        body: json.encode({
          'current_password': currentPassword,
          'new_password': newPassword,
        }),
      );
      if (response.statusCode == 200 || response.statusCode == 201) {
        // The backend revokes every session on a password change, so the current
        // access token is now dead. Sign in once with the new password the
        // driver just typed (kept in memory only, never saved).
        final identifier = userEmail.value.isNotEmpty
            ? userEmail.value
            : userPhone.value;
        final reLoggedIn = await _signInOnce(identifier, newPassword);
        if (reLoggedIn != _ReLogin.ok) {
          // The password did change, but there is no live session any more
          // (no identifier on the device, or the sign-in failed). Keeping the
          // revoked token would only fail later, possibly mid-ride: sign out
          // cleanly now.
          await _signOutAfterPasswordChange();
          return true;
        }
        RidenSnackbar.success(
          title: 'Success',
          message: 'Password changed successfully',
        );
        return true;
      }
      Map<String, dynamic> data = {};
      try {
        final decoded = json.decode(response.body);
        if (decoded is Map) data = Map<String, dynamic>.from(decoded);
      } catch (_) {}
      final detail = data['detail']?.toString();
      RidenSnackbar.error(
        title: 'Password change failed (${response.statusCode})',
        message: detail?.isNotEmpty == true
            ? detail!
            : 'The current password could not be verified.',
      );
      return false;
    } catch (e) {
      _log('changePassword error: $e');
      RidenSnackbar.error(
        title: 'Connection error',
        message: 'Could not reach the password server. Try again.',
      );
      return false;
    } finally {
      isLoading.value = false;
    }
  }
}

/// Outcome of the one-shot sign-in after a password change.
enum _ReLogin {
  ok,

  /// No identifier or password to sign in with.
  noCredentials,

  /// The server refused the credentials (401/403) — the session is dead.
  rejected,

  /// Network, timeout or 5xx — try again later, the session may be fine.
  transient,

  /// The login was answered with the phone step-up (mfa_required): only an
  /// interactive sign-in can finish it.
  stepUpRequired,

  /// It succeeded, but the driver signed out while it was in flight: the
  /// tokens were dropped.
  signedOut,
}

/// A Google / Apple sign-in waiting for a verified mobile number (see
/// [AuthController.pendingPhoneRegistration]).
class PhoneRegistration {
  PhoneRegistration({required this.token, required this.finish});

  /// The short-lived `phone_registration_token` from the sign-in answer.
  final String token;

  /// Stores the session the way the original sign-in would have.
  final Future<void> Function(Map tokens) finish;
}

/// A sign-in waiting on the phone step-up (see
/// [AuthController.pendingDeviceCheck]).
class DeviceCheck {
  DeviceCheck({
    required this.mfaToken,
    required List<String> mfaTypes,
    required this.phoneHint,
    this.accountPhone = '',
    this.accountPhoneMasked = '',
    required this.emailHint,
    this.emailAddress = '',
    this.emailAvailable = false,
    required this.finish,
    this.resend,
  }) : mfaTypes = List.unmodifiable(mfaTypes);

  /// Redeemed at POST /auth/verify-device.
  final String mfaToken;

  /// Available factors: `phone_otp` (Firebase) and/or `email_otp` (backend).
  final List<String> mfaTypes;

  /// First supported factor, retained for consumers that need a single type.
  String get mfaType => mfaTypes.first;

  bool supports(String type) => mfaTypes.contains(type);

  /// Best guess at the account's phone (the identifier when it was one,
  /// else the last phone saved on this device). The backend doesn't say
  /// which number it expects, so the driver confirms or corrects it.
  final String phoneHint;

  /// The number on the account (E.164, `mfa_phone` on the challenge). Only
  /// this number can pass /auth/verify-device, so when the server sends it
  /// the code goes there and the screen doesn't let the driver change it.
  /// Empty from an older server.
  final String accountPhone;

  /// What the screen shows for [accountPhone] (`mfa_phone_hint`, e.g.
  /// "+1 ••• ••• 1234").
  final String accountPhoneMasked;

  /// Masked email destination returned by the backend, if provided
  /// (`mfa_email_hint`).
  final String emailHint;

  /// Actual account email, when the sign-in identifier supplied it.
  /// The masked [emailHint] is display-only and cannot be sent to an API.
  final String emailAddress;

  /// Whether this challenge can also be answered by email
  /// (`mfa_email_available`); the code is requested after the driver selects it.
  final bool emailAvailable;

  /// Stores the session the way the original sign-in would have.
  final Future<void> Function(Map tokens) finish;

  /// Repeats the original sign-in call (password, Google or Apple) to get a
  /// fresh challenge. Email codes are requested separately using its token.
  final Future<void> Function()? resend;
}
