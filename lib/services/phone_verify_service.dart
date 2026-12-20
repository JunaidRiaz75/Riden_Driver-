import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

/// A failed SMS step, in words the driver can act on.
class PhoneSmsError implements Exception {
  const PhoneSmsError(this.message, {this.code});
  final String message;
  final String? code;

  @override
  String toString() => 'PhoneSmsError($code: $message)';
}

/// What the gate screen needs from an SMS verifier. The ID token handed back
/// is a Firebase phone-auth token for the number, for POST /users/me/phone.
abstract class PhoneSmsVerifier {
  /// Texts a code to [e164]. Exactly one of the callbacks fires per send:
  /// [onCodeSent], [onAutoVerified] (Android read the SMS itself; carries the
  /// ID token) or [onFailed]. [resend] reuses the last send's resend token.
  Future<void> sendCode(
    String e164, {
    required void Function() onCodeSent,
    required void Function(String idToken) onAutoVerified,
    required void Function(PhoneSmsError error) onFailed,
    bool resend = false,
  });

  /// Checks the 6-digit [smsCode] against the last send; the ID token, or a
  /// [PhoneSmsError].
  Future<String> confirmCode(String smsCode);

  /// Signs the verification user out again.
  Future<void> signOut();
}

/// Firebase phone auth on a SECONDARY Firebase app, so the Google / Apple
/// user signed in on the default app is never replaced by a phone user.
class FirebasePhoneSmsVerifier implements PhoneSmsVerifier {
  static const appName = 'riden-phone-verify';

  String? _verificationId;
  int? _resendToken;

  Future<FirebaseAuth> _auth() async {
    FirebaseApp app;
    try {
      app = Firebase.app(appName);
    } on FirebaseException {
      app = await Firebase.initializeApp(
        name: appName,
        options: Firebase.app().options,
      );
    }
    return FirebaseAuth.instanceFor(app: app);
  }

  @override
  Future<void> sendCode(
    String e164, {
    required void Function() onCodeSent,
    required void Function(String idToken) onAutoVerified,
    required void Function(PhoneSmsError error) onFailed,
    bool resend = false,
  }) async {
    final FirebaseAuth auth;
    try {
      auth = await _auth();
    } catch (e) {
      debugPrint('phone verify: Firebase unavailable: $e');
      onFailed(const PhoneSmsError(
        'Text messages are unavailable right now. Please try again later.',
      ));
      return;
    }
    try {
      await auth.verifyPhoneNumber(
        phoneNumber: e164,
        timeout: const Duration(seconds: 60),
        forceResendingToken: resend ? _resendToken : null,
        verificationCompleted: (credential) async {
          try {
            onAutoVerified(await _signIn(auth, credential));
          } on PhoneSmsError catch (e) {
            onFailed(e);
          }
        },
        verificationFailed: (e) => onFailed(describe(e)),
        codeSent: (verificationId, resendToken) {
          _verificationId = verificationId;
          _resendToken = resendToken;
          onCodeSent();
        },
        codeAutoRetrievalTimeout: (verificationId) {
          _verificationId = verificationId;
        },
      );
    } on FirebaseAuthException catch (e) {
      onFailed(describe(e));
    } catch (e) {
      debugPrint('phone verify: send failed: $e');
      onFailed(const PhoneSmsError(
        'Could not send the code. Please try again.',
      ));
    }
  }

  @override
  Future<String> confirmCode(String smsCode) async {
    final id = _verificationId;
    if (id == null || id.isEmpty) {
      throw const PhoneSmsError('Tap "Send code" to get a new code first.');
    }
    final auth = await _auth();
    return _signIn(
      auth,
      PhoneAuthProvider.credential(verificationId: id, smsCode: smsCode),
    );
  }

  Future<String> _signIn(FirebaseAuth auth, AuthCredential credential) async {
    try {
      final result = await auth.signInWithCredential(credential);
      final token = await result.user?.getIdToken(true);
      if (token == null || token.isEmpty) {
        throw const PhoneSmsError(
          'Could not confirm your number. Please try again.',
        );
      }
      return token;
    } on FirebaseAuthException catch (e) {
      throw describe(e);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await (await _auth()).signOut();
    } catch (_) {}
  }

  /// Firebase's error codes in plain words.
  static PhoneSmsError describe(FirebaseAuthException e) {
    final message = switch (e.code) {
      'invalid-verification-code' =>
        "That code isn't right. Check the text message and try again.",
      'session-expired' || 'code-expired' || 'invalid-verification-id' =>
        'That code has expired. Tap "Resend" for a new one.',
      'too-many-requests' =>
        'Too many attempts. Please wait a few minutes and try again.',
      'quota-exceeded' =>
        'We cannot send more codes right now. Please try again later.',
      'invalid-phone-number' =>
        "That phone number isn't valid. Check the country code and number.",
      'network-request-failed' =>
        'No connection. Check your internet and try again.',
      'credential-already-in-use' || 'account-exists-with-different-credential' =>
        'This number is already linked to another account.',
      _ => e.message ?? 'Phone verification failed (${e.code}).',
    };
    return PhoneSmsError(message, code: e.code);
  }
}

/// POST /users/me/phone's answer.
class PhoneSubmitResult {
  const PhoneSubmitResult({
    required this.ok,
    this.phone,
    this.message,
    this.code,
    this.legacyServer = false,
  });

  final bool ok;

  /// The number the server saved (E.164).
  final String? phone;

  /// The server's message (shown on errors).
  final String? message;

  /// `detail.code` (PHONE_IN_USE, PHONE_INVALID), if any.
  final String? code;

  /// The server has no such endpoint yet (older build): Firebase checked the
  /// number, the server couldn't be told.
  final bool legacyServer;

  /// Parses the response; pure for tests.
  factory PhoneSubmitResult.fromResponse(
    int statusCode,
    String body, {
    required String sentPhone,
  }) {
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {}
    final map = decoded is Map ? decoded : const {};
    if (statusCode == 200 || statusCode == 201) {
      final saved = map['phone']?.toString();
      return PhoneSubmitResult(
        ok: true,
        phone: (saved == null || saved.isEmpty) ? sentPhone : saved,
        message: map['message']?.toString(),
      );
    }
    final detail = map['detail'];
    // An older server: the route doesn't exist.
    if (statusCode == 405 || (statusCode == 404 && detail == 'Not Found')) {
      return PhoneSubmitResult(ok: true, phone: sentPhone, legacyServer: true);
    }
    String? message;
    String? code;
    if (detail is String && detail.trim().isNotEmpty) {
      message = detail.trim();
    } else if (detail is Map) {
      code = detail['code']?.toString();
      final m = detail['message']?.toString().trim() ?? '';
      if (m.isNotEmpty) message = m;
    }
    message ??= switch (code) {
      'PHONE_IN_USE' => 'This number is already used by another account.',
      'PHONE_INVALID' => "That phone number isn't valid.",
      _ => statusCode == 401
          ? 'We could not confirm this number. Please request a new code.'
          : 'Could not save your number (HTTP $statusCode). Please try again.',
    };
    return PhoneSubmitResult(ok: false, message: message, code: code);
  }
}

/// Tells the server the number is verified: POST /users/me/phone with the
/// Firebase ID token. Never throws.
Future<PhoneSubmitResult> submitVerifiedPhone(
  String phone,
  String idToken,
) async {
  try {
    final res = await authedPost(
      Uri.parse(ApiConstants.usersMePhoneEndpoint),
      body: jsonEncode({'phone': phone, 'id_token': idToken}),
      timeout: const Duration(seconds: 20),
    );
    return PhoneSubmitResult.fromResponse(
      res.statusCode,
      res.body,
      sentPhone: phone,
    );
  } catch (e) {
    debugPrint('phone verify: submit failed: $e');
    return const PhoneSubmitResult(
      ok: false,
      message: 'Could not reach the server. Check your connection and try again.',
    );
  }
}
