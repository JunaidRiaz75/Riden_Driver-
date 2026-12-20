import 'dart:convert';

import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/models/driver_activation_status.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

/// Keeps the driver's activation status (K0-1) and mirrors it into
/// [AuthController.isApproved], which Home / splash / CarPlay read.
///
/// Approval comes ONLY from GET /drivers/me/activation-status:
///   * 200 → the server's `can_go_online`;
///   * 404 (a server that predates the endpoint) → not approved;
///   * anything else (offline, 5xx, 401 after refresh) → nothing changes.
/// It is never inferred from `/users/me.is_verified` (registration sets that
/// to true, which is how every new driver used to see "You Are Approved").
class DriverActivationService {
  DriverActivationService._();
  static final DriverActivationService I = DriverActivationService._();

  /// The cached flag's prefs key. A new key on purpose: the old
  /// `is_approved` cache was written from `is_verified`, so it is true for
  /// every driver who ever ran an older build and can't be trusted.
  static const prefsKey = 'driver_activated';

  /// The latest status the server gave, or null before the first answer.
  final status = Rxn<DriverActivationStatus>();

  Future<DriverActivationStatus?>? _inFlight;

  /// Forgets everything (logout / another driver signs in).
  void reset() {
    status.value = null;
    _inFlight = null;
  }

  /// Asks the server. Concurrent callers share one request. Returns the new
  /// status, or null when the server couldn't be asked (nothing changed).
  Future<DriverActivationStatus?> refresh() {
    return _inFlight ??= _fetch().whenComplete(() => _inFlight = null);
  }

  Future<DriverActivationStatus?> _fetch() async {
    if (!Get.isRegistered<AuthController>()) return null;
    final auth = Get.find<AuthController>();
    if (auth.token.value.isEmpty) return null;
    DriverActivationStatus? next;
    try {
      final res = await authedGet(
        Uri.parse(ApiConstants.driverActivationStatusEndpoint),
      );
      if (res.statusCode == 200) {
        next = DriverActivationStatus.parse(jsonDecode(res.body));
      } else if (res.statusCode == 404) {
        next = DriverActivationStatus.legacyServer;
      }
    } catch (_) {
      // Offline / timeout / junk: keep what we had.
    }
    if (next == null) return null;
    status.value = next;
    await _store(auth, next.canGoOnline);
    return next;
  }

  /// Applies a refusal the server just gave (go-online / accept said the
  /// driver isn't activated): the cached flag must not keep saying yes.
  Future<void> markNotActivated() async {
    if (!Get.isRegistered<AuthController>()) return;
    await _store(Get.find<AuthController>(), false);
  }

  Future<void> _store(AuthController auth, bool approved) async {
    auth.isApproved.value = approved;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefsKey, approved);
    } catch (_) {}
  }
}
