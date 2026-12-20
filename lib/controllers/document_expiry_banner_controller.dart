import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/arsb_ui_config.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/models/document_banner_plan.dart';
import 'package:riden_driver_app/models/driver_document_status.dart';
import 'package:riden_driver_app/services/arsb_store.dart';
import 'package:riden_driver_app/services/document_status_repository.dart';

/// Holds the expiring-document banners for the top of Home.
///
/// The document status is read on creation (unless a read from the last 24
/// hours is remembered), every 24 hours after that, and when the app comes back
/// to the foreground after a day. Everything remembered lives in the key-value
/// store: the last-checked time, the documents with an expiry, and the
/// `dismissed_doc_{type}_{expires_at}` markers. Days left are always recomputed
/// from the date, so a remembered list never goes stale in the banner text.
class DocumentExpiryBannerController extends GetxController
    with WidgetsBindingObserver {
  DocumentExpiryBannerController({
    DocumentStatusRepository? repository,
    ArsbStore? store,
    DateTime Function()? clock,
    String Function()? ownerId,
    this.interval = ArsbUiConfig.documentStatusInterval,
    this.dismissFor = ArsbUiConfig.documentDismissFor,
    this.retryAfterFailure = const Duration(minutes: 15),
    Timer Function(Duration, void Function(Timer)) periodic = Timer.periodic,
  }) : _repository = repository ?? HttpDocumentStatusRepository(),
       _store = store,
       _now = clock ?? DateTime.now,
       _ownerId = ownerId ?? _authOwner,
       _periodic = periodic;

  static const String lastCheckedKey = 'doc_status_last_checked';
  static const String cacheKey = 'doc_status_cache';
  static const String ownerKey = 'doc_status_owner';
  static const String dismissPrefix = 'dismissed_doc_';

  final DocumentStatusRepository _repository;
  final ArsbStore? _store;
  final DateTime Function() _now;
  final String Function() _ownerId;
  final Duration interval;
  final Duration dismissFor;
  final Duration retryAfterFailure;
  final Timer Function(Duration, void Function(Timer)) _periodic;

  Timer? _timer;
  DateTime? _lastFailure;
  bool _checking = false;
  List<DriverDocumentStatus> _all = const [];

  ArsbStore get _kv => _store ?? ArsbStores.instance;

  /// The banners to show now (at most [ArsbUiConfig.documentBannerMax]).
  final RxList<DriverDocumentStatus> banners = <DriverDocumentStatus>[].obs;

  /// The height the banner stack occupies at the top of Home (reported by the
  /// widget), so the content below can make room for it.
  final RxDouble reservedHeight = 0.0.obs;

  static String _authOwner() =>
      Get.isRegistered<AuthController>() ? Get.find<AuthController>().userId.value : '';

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  @override
  void onClose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(checkIfDue());
  }

  Future<void> _start() async {
    await _kv.ensureReady();
    await _adoptOwner();
    _loadCache();
    _recompute();
    _timer = _periodic(interval, (_) => unawaited(check()));
    await checkIfDue();
  }

  /// A different driver on the same phone must not inherit the last one's
  /// dismissals or cached documents.
  Future<void> _adoptOwner() async {
    final current = _ownerId();
    if (current.isEmpty) return;
    final stored = _kv.read<String>(ownerKey);
    if (stored != null && stored != current) {
      for (final key in _kv.keys.toList()) {
        if (key.startsWith(dismissPrefix) ||
            key == cacheKey ||
            key == lastCheckedKey) {
          await _kv.remove(key);
        }
      }
    }
    if (stored != current) await _kv.write(ownerKey, current);
  }

  void _loadCache() {
    final raw = _kv.read<Object?>(cacheKey);
    if (raw is! List) return;
    final now = _now();
    _all = [
      for (final item in raw)
        ?DriverDocumentStatus.tryParse(item, now: now),
    ];
  }

  DateTime? get _lastChecked {
    final ms = _kv.read<int>(lastCheckedKey);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// Reads the status only when the last good read is a day old or missing
  /// (and a failed attempt is not repeated for [retryAfterFailure]).
  Future<void> checkIfDue() async {
    final last = _lastChecked;
    final now = _now();
    if (last != null && now.difference(last) < interval && !now.isBefore(last)) {
      _recompute();
      return;
    }
    final failed = _lastFailure;
    if (failed != null && now.difference(failed) < retryAfterFailure) return;
    await check();
  }

  /// Reads the status now.
  Future<void> check() async {
    if (_checking) return;
    _checking = true;
    try {
      final now = _now();
      final fetched = await _repository.fetch(now: now);
      if (fetched == null) {
        _lastFailure = now; // keep showing what was remembered
        return;
      }
      _lastFailure = null;
      _all = fetched;
      await _kv.write(cacheKey, [for (final s in fetched) s.toJson()]);
      await _kv.write(lastCheckedKey, now.millisecondsSinceEpoch);
      _recompute();
    } finally {
      _checking = false;
    }
  }

  bool _isDismissed(DriverDocumentStatus s) {
    final at = _kv.read<int>(s.dismissKey);
    if (at == null) return false;
    final age = _now().difference(DateTime.fromMillisecondsSinceEpoch(at));
    return !age.isNegative && age < dismissFor;
  }

  void _recompute() {
    banners.assignAll(
      planDocumentBanners(
        statuses: _all,
        now: _now(),
        isDismissed: _isDismissed,
      ),
    );
  }

  /// The amber banner's close button. A red banner cannot be dismissed.
  Future<void> dismiss(DriverDocumentStatus status) async {
    if (!status.withDaysFrom(_now()).isDismissible) return;
    await _kv.write(status.dismissKey, _now().millisecondsSinceEpoch);
    _recompute();
  }

  /// Called by the banner stack's measuring widget.
  void reportHeight(double height) {
    if ((reservedHeight.value - height).abs() > 0.5) {
      reservedHeight.value = height;
    }
  }
}
