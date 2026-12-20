import 'dart:convert';

import 'package:get/get.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

/// One short live line under a menu option, e.g. "12 completed trips".
class MenuLine {
  final String text;

  /// True when the driver should act on it (rejected document, unverified
  /// email, open complaint) — the menu tints it.
  final bool attention;
  const MenuLine(this.text, {this.attention = false});
}

/// Live values for the menu rows, each from the endpoint behind that option
/// (the Vehicles tile reads VehicleController instead, so it costs no request).
/// A line is null (and the menu shows nothing) unless its latest request
/// succeeded — a failed or unusable response clears it, and every line is reset
/// when the signed-in driver changes so one driver never sees another's values.
class MenuSummaryController extends GetxController {
  static const _ttl = Duration(seconds: 30);

  /// [fetchJson] replaces the authenticated GET (tests pass a fake); it returns
  /// the decoded JSON object, or null for a failed / unusable response.
  MenuSummaryController({Future<Map<String, dynamic>?> Function(Uri url)? fetchJson})
      : _fetchJson = fetchJson ?? _authedFetchJson;

  final Future<Map<String, dynamic>?> Function(Uri url) _fetchJson;

  final activities = Rxn<MenuLine>(); // GET /driver-rides/activities
  final payments = Rxn<MenuLine>(); // GET /drivers/bank-details
  final documents = Rxn<MenuLine>(); // GET /drivers/documents/checklist
  final account = Rxn<MenuLine>(); // GET /users/me
  final complaints = Rxn<MenuLine>(); // GET /driver/complaints

  Worker? _userWorker;
  DateTime? _lastRefresh;
  Future<void>? _inFlight;
  bool _hadError = false;

  /// Bumped on every user change so a response that lands after a logout /
  /// re-login is dropped instead of written into the new driver's lines.
  int _epoch = 0;

  @override
  void onInit() {
    super.onInit();
    if (Get.isRegistered<AuthController>()) {
      _userWorker = ever(Get.find<AuthController>().userId, (_) => reset());
    }
  }

  @override
  void onClose() {
    _userWorker?.dispose();
    super.onClose();
  }

  /// Clears every line and drops any request still in flight.
  void reset() {
    _epoch++;
    _inFlight = null;
    _lastRefresh = null;
    activities.value = null;
    payments.value = null;
    documents.value = null;
    account.value = null;
    complaints.value = null;
  }

  /// Drops the TTL so the next menu open refreshes — for actions that change
  /// what a line shows (saving bank details, filing a complaint).
  void invalidate() => _lastRefresh = null;

  /// Refreshes every line, at most once per [_ttl] (and never twice at once),
  /// so reopening the menu doesn't refire six requests each time.
  Future<void> refreshAll() {
    final running = _inFlight;
    if (running != null) return running;
    final last = _lastRefresh;
    if (last != null && DateTime.now().difference(last) < _ttl) {
      return Future.value();
    }
    final epoch = _epoch;
    _hadError = false;
    final run = Future.wait([
      _load(activities, _activities),
      _load(payments, _payments),
      _load(documents, _documents),
      _load(account, _account),
      _load(complaints, _complaints),
    ]).whenComplete(() {
      if (epoch != _epoch) return;
      _inFlight = null;
      // A failed round stays retryable on the next open.
      if (!_hadError) _lastRefresh = DateTime.now();
    });
    return _inFlight = run;
  }

  /// Runs one line's fetch; an error, failed request or unusable response
  /// (null) clears that line. Never throws, so it can't escape Future.wait.
  Future<void> _load(
      Rxn<MenuLine> line, Future<MenuLine?> Function() fetch) async {
    final epoch = _epoch;
    MenuLine? result;
    try {
      result = await fetch();
    } catch (_) {
      _hadError = true;
    }
    if (epoch == _epoch) line.value = result;
  }

  static Future<Map<String, dynamic>?> _authedFetchJson(Uri url) async {
    final res = await authedGet(url, timeout: const Duration(seconds: 10));
    if (res.statusCode == 200) {
      final body = json.decode(res.body);
      if (body is Map<String, dynamic>) return body;
    }
    return null;
  }

  Future<Map<String, dynamic>?> _getJson(Uri url) async {
    try {
      final body = await _fetchJson(url);
      if (body != null) return body;
    } catch (_) {}
    _hadError = true;
    return null;
  }

  static String _plural(int n, String one, String many) =>
      '$n ${n == 1 ? one : many}';

  Future<MenuLine?> _activities() async {
    final d = await _getJson(Uri.parse(ApiConstants.driverActivitiesEndpoint)
        .replace(queryParameters: {'filter': 'completed', 'limit': '1'}));
    final total = d?['total'];
    if (total is! int || total == 0) return null;
    return MenuLine(_plural(total, 'completed trip', 'completed trips'));
  }

  /// The Payments tile opens the bank-details sheet, so its line reports that.
  Future<MenuLine?> _payments() async {
    // BankDetailsController's endpoint getter is private; same URL.
    final d = await _getJson(Uri.parse(
        '${ApiConstants.baseUrl.replaceAll('/auth', '')}/drivers/bank-details'));
    final has = d?['has_bank_details'];
    if (has is! bool) return null;
    return has
        ? const MenuLine('Bank details added')
        : const MenuLine('Add bank details', attention: true);
  }

  Future<MenuLine?> _documents() async {
    final d = await _getJson(Uri.parse(ApiConstants.driverDocumentsChecklistEndpoint));
    final docs = d?['documents'];
    if (d == null || docs is! List || docs.isEmpty || d['market_assigned'] == false) {
      return null;
    }
    var attention = 0;
    var pending = false;
    for (final raw in docs) {
      if (raw is! Map) continue;
      // Not needed for this driver: never counted.
      if (raw['exempt'] == true) continue;
      final status = raw['status']?.toString();
      if (status == 'rejected' || (raw['uploaded'] != true && status != 'approved')) {
        attention++;
      } else if (raw['uploaded'] == true && status != 'approved') {
        pending = true; // uploaded, waiting on the admin
      }
    }
    if (attention > 0) return MenuLine('$attention need attention', attention: true);
    if (d['verification_completed'] == true) {
      // Documents approved is not the same as approved to drive (K0-1):
      // "All approved" only once the server says the driver is activated.
      return await _activated()
          ? const MenuLine('All approved')
          : const MenuLine('Documents approved · activation pending');
    }
    return pending ? const MenuLine('In review') : null;
  }

  /// GET /drivers/me/activation-status → can_go_online. A server without
  /// the endpoint (404) or a failed request counts as not activated.
  Future<bool> _activated() async {
    try {
      final d = await _fetchJson(
          Uri.parse(ApiConstants.driverActivationStatusEndpoint));
      return d?['can_go_online'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<MenuLine?> _account() async {
    final d = await _getJson(Uri.parse(ApiConstants.getDriverProfileEndpoint));
    if (d == null || d['is_email_verified'] != false) return null;
    return const MenuLine('Verify your email', attention: true);
  }

  Future<MenuLine?> _complaints() async {
    final d = await _getJson(Uri.parse(ApiConstants.listComplaintsEndpoint)
        .replace(queryParameters: {'limit': '100'}));
    final items = d?['items'];
    if (items is! List) return null;
    final open = items
        .whereType<Map>()
        .where((c) => const {'pending', 'in_progress'}.contains(c['status']?.toString()))
        .length;
    return open == 0 ? null : MenuLine('$open open', attention: true);
  }
}
