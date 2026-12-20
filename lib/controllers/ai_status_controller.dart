import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/arsb_ui_config.dart';
import 'package:riden_driver_app/models/ai_supervision_status.dart';
import 'package:riden_driver_app/services/ai_status_repository.dart';
import 'package:riden_driver_app/services/arsb_store.dart';
import 'package:riden_driver_app/utils/single_flight.dart';

/// Holds the driver's AI-supervision state for the header pill.
///
/// It reads the status once on creation and again each time the app returns
/// to the foreground, but never more often than [cacheTtl] (five minutes):
/// the answer, including "unknown", is remembered in the key-value store, so
/// a quick succession of resumes - or a status endpoint a driver may not
/// read - costs one request, not many. There is no timer.
class AiStatusController extends GetxController with WidgetsBindingObserver {
  AiStatusController({
    AiStatusRepository? repository,
    ArsbStore? store,
    DateTime Function()? clock,
    this.cacheTtl = ArsbUiConfig.aiStatusCacheTtl,
  }) : _repository = repository ?? HttpAiStatusRepository(),
       _store = store,
       _now = clock ?? DateTime.now;

  static const String cacheKey = 'ai_status_cache';

  final AiStatusRepository _repository;
  final ArsbStore? _store;
  final DateTime Function() _now;
  final Duration cacheTtl;
  final SingleFlight<void> _flight = SingleFlight();

  ArsbStore get _kv => _store ?? ArsbStores.instance;

  /// What the pill shows. [AiSupervisionState.unknown] = nothing.
  final Rx<AiSupervisionState> status = AiSupervisionState.unknown.obs;

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    unawaited(refreshStatus());
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(refreshStatus());
  }

  /// Reads the status unless a fresh answer is already remembered ([force]
  /// skips that check).
  Future<void> refreshStatus({bool force = false}) {
    return _flight.run(() async {
      await _kv.ensureReady();
      if (!force) {
        final cached = _readCache();
        if (cached != null) {
          status.value = cached;
          return;
        }
      }
      final fetched = await _repository.fetch();
      final next = fetched?.state ?? AiSupervisionState.unknown;
      status.value = next;
      await _writeCache(next);
    });
  }

  AiSupervisionState? _readCache() {
    final raw = _kv.read<Object?>(cacheKey);
    if (raw is! Map) return null;
    final at = raw['at'];
    final name = raw['state'];
    if (at is! int || name is! String) return null;
    final age = _now().millisecondsSinceEpoch - at;
    if (age < 0 || age >= cacheTtl.inMilliseconds) return null;
    for (final s in AiSupervisionState.values) {
      if (s.name == name) return s;
    }
    return null;
  }

  Future<void> _writeCache(AiSupervisionState s) => _kv.write(cacheKey, {
    'state': s.name,
    'at': _now().millisecondsSinceEpoch,
  });
}
