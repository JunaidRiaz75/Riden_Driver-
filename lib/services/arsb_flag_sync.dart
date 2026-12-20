import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:riden_driver_app/Config/arsb_remote_flags.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/services/arsb_card_queue.dart';
import 'package:riden_driver_app/services/arsb_ws_service.dart';
import 'package:riden_driver_app/services/drive_report_service.dart';
import 'package:riden_driver_app/services/driver_cards_feed.dart';
import 'package:riden_driver_app/widgets/arsb_checkin_overlay.dart';
import 'package:riden_driver_app/widgets/arsb_overlay_host.dart';
import 'package:riden_driver_app/widgets/arsb_top_layer.dart';
import 'package:riden_driver_app/widgets/geofence_alert_banner.dart';

/// Keeps the ARSB pieces that are wired once — the overlay host, the server
/// cards feed, the voice check-in socket, drive-report polling — in step with
/// FeatureFlags, which the server can now switch at runtime
/// (`/config/client-flags`, see ArsbRemoteFlags).
///
/// HomeScreen calls [start] when it appears; from then on every change in
/// ArsbRemoteFlags runs [sync]. Idempotent; never throws.
///
///  * switched on (late): the host and the feed attach;
///  * voice switched off: the check-in socket closes and its sheet / banners
///    go away (consent on the server is untouched);
///  * card queue switched off: the feed detaches and the queue empties, so a
///    ride request falls back to the plain card;
///  * drive report switched off: report polling stops.
class ArsbFlagSync {
  ArsbFlagSync({
    ArsbOverlayHost? host,
    DriverCardsFeed? feed,
    ArsbWsService? ws,
    DriveReportService? reports,
    ArsbCardQueue? queue,
  })  : _host = host,
        _feed = feed,
        _ws = ws,
        _reports = reports,
        _queue = queue;

  static final ArsbFlagSync I = ArsbFlagSync();

  // Resolved lazily so building the singleton touches no other singleton.
  final ArsbOverlayHost? _host;
  final DriverCardsFeed? _feed;
  final ArsbWsService? _ws;
  final DriveReportService? _reports;
  final ArsbCardQueue? _queue;

  ArsbOverlayHost get host => _host ?? ArsbOverlayHost.I;
  DriverCardsFeed get feed => _feed ?? DriverCardsFeed.I;
  ArsbWsService get ws => _ws ?? ArsbWsService.I;
  DriveReportService get reports => _reports ?? DriveReportService.I;
  ArsbCardQueue get queue => _queue ?? ArsbCardQueue.I;

  bool _voice = false;
  bool _cardQueue = false;
  bool _driveReport = false;
  ArsbRemoteFlags? _listening;

  /// Syncs now and follows [flags] (the app-wide ArsbRemoteFlags) from then
  /// on. Idempotent.
  void start([ArsbRemoteFlags? flags]) {
    final source = flags ?? ArsbRemoteFlags.I;
    if (!identical(_listening, source)) {
      _listening?.removeListener(sync);
      source.addListener(sync);
      _listening = source;
    }
    sync();
  }

  /// Stops following the server flags (tests).
  void stop() {
    _listening?.removeListener(sync);
    _listening = null;
  }

  /// Brings everything in step with the flags as they are now.
  void sync() {
    final voice = FeatureFlags.arsbVoiceCheckin;
    final cardQueue = FeatureFlags.arsbCardQueue;
    final driveReport = FeatureFlags.driveReport;
    final wasVoice = _voice;
    final wasQueue = _cardQueue;
    final wasReport = _driveReport;
    _voice = voice;
    _cardQueue = cardQueue;
    _driveReport = driveReport;

    _guard(host.attachIfEnabled);
    if (cardQueue) {
      _guard(feed.attach);
    } else if (wasQueue) {
      _guard(() {
        feed.detach();
        feed.reset();
        queue.clear();
      });
    }
    if (wasVoice && !voice) {
      _guard(() {
        unawaited(ws.disconnect().catchError((Object _) {}));
        ArsbCheckinOverlay.hide();
        GeofenceAlertBanner.hide();
        ArsbTopLayer.hide('coaching');
        ArsbTopLayer.hide('nudge');
      });
    }
    if (wasReport && !driveReport) _guard(reports.cancelAll);
  }

  static void _guard(void Function() f) {
    try {
      f();
    } catch (_) {}
  }

  @visibleForTesting
  void resetForTests() {
    stop();
    _voice = false;
    _cardQueue = false;
    _driveReport = false;
  }
}
