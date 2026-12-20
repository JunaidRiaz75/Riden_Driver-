import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/models/ride_swap.dart';

/// The `swap_offer` push (wrong-car swap). It carries the same fields as the
/// socket frame, so a complete push goes straight to the swap offer card the
/// frame uses. Two cases fall back to GET /driver-rides/swap-offer instead:
///
///  * the push is incomplete (no ride id or no readable `expires_at`, so its
///    window cannot be trusted), and
///  * the app was cold-started by it (the offer may have moved on).
///
/// Coming back to the app within [recentWindow] of such a push checks once
/// more (the socket may have been asleep for the whole window). An offer that
/// already ran out is ignored; nothing changes while the API has none.
class SwapOfferPush with WidgetsBindingObserver {
  SwapOfferPush._();
  static final SwapOfferPush I = SwapOfferPush._();

  static const String kind = 'swap_offer';

  /// How long after a push a resume still checks the server.
  static const Duration recentWindow = swapOfferMaxWindow;

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  /// Reads the pending offer. Tests swap it.
  @visibleForTesting
  static Future<void> Function() check = _check;

  /// Shows a complete push's offer. Tests swap it.
  @visibleForTesting
  static void Function(Map<String, dynamic> data) show = _show;

  static bool isKind(String kind) => kind == SwapOfferPush.kind;

  DateTime? _pushAt;
  bool _observing = false;

  static Future<void> _check() async {
    if (!Get.isRegistered<BookingController>()) return;
    await Get.find<BookingController>().checkSwapOffer();
  }

  static void _show(Map<String, dynamic> data) {
    // Not registered yet: throws, and the caller falls back to a check.
    Get.find<BookingController>().onSwapOfferPush(data);
  }

  /// A push that names the ride and says when the offer runs out.
  static bool isComplete(Map<String, dynamic> data) {
    final id = (data['ride_id'] ?? '').toString().trim();
    final until = DateTime.tryParse((data['expires_at'] ?? '').toString());
    return id.isNotEmpty && until != null;
  }

  /// Handles a `swap_offer` push. Always consumed.
  bool handle(Map<String, dynamic> data, {bool coldStart = false}) {
    _pushAt = clock();
    _observe();
    if (!coldStart && isComplete(data)) {
      try {
        show(data);
        return true;
      } catch (_) {}
    }
    _runCheck();
    return true;
  }

  /// The booking controller came up: a push that beat it gets its check now.
  void onControllerReady() {
    if (_recent()) _runCheck();
  }

  bool _recent() {
    final at = _pushAt;
    return at != null && clock().difference(at) <= recentWindow;
  }

  void _observe() {
    if (_observing) return;
    _observing = true;
    try {
      WidgetsBinding.instance.addObserver(this);
    } catch (_) {
      _observing = false;
    }
  }

  void _runCheck() {
    unawaited(() async {
      try {
        await check();
      } catch (_) {}
    }());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !_recent()) return;
    _pushAt = null; // once per push
    _runCheck();
  }

  @visibleForTesting
  void resetForTests() {
    _pushAt = null;
    clock = DateTime.now;
    check = _check;
    show = _show;
  }
}
