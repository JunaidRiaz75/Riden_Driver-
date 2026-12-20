import 'dart:async';

import 'package:flutter/material.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/models/arsb_message.dart';
import 'package:riden_driver_app/models/drive_report.dart';
import 'package:riden_driver_app/screens/drive_report/drive_report_screen.dart';
import 'package:riden_driver_app/services/arsb_voice_consent_service.dart';
import 'package:riden_driver_app/services/arsb_voice_player.dart';
import 'package:riden_driver_app/services/arsb_voice_recorder.dart';
import 'package:riden_driver_app/services/arsb_ws_service.dart';
import 'package:riden_driver_app/services/drive_report_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/utils/arsb_audio_session.dart';
import 'package:riden_driver_app/widgets/arsb_checkin_overlay.dart';
import 'package:riden_driver_app/widgets/arsb_toast_card.dart';
import 'package:riden_driver_app/widgets/arsb_top_layer.dart';
import 'package:riden_driver_app/widgets/geofence_alert_banner.dart';

/// Connects the ARSB's data to the screens that show it — once, for the life of
/// the app:
///
///  * CHECK_IN_REQUEST -> the check-in sheet
///  * NUDGE            -> the sheet's acknowledgement, or a toast
///  * COACHING         -> the coaching banner
///  * GEOFENCE_ALERT   -> the geofence banner
///  * a drive report becoming ready -> a quiet "ready" banner
///  * LIVENESS         -> the sheet's voice-verified tick / retry / fail sheets
///                        (only with ArsbUiFlags.livenessFeedback)
///  * the ride ending  -> everything ride-related is dismissed
///  * the app returning to the foreground -> the check-in socket re-arms
///
/// [attach] is idempotent; HomeScreen calls [attachIfEnabled] when it first
/// appears and again whenever the server's client flags change. It does nothing
/// while both the voice check-in feature (FeatureFlags.arsbVoiceCheckin) and
/// the drive report (FeatureFlags.driveReport) are off, wires up only the half
/// whose flag is on, and re-wires (or detaches) when the flags move.
class ArsbOverlayHost with WidgetsBindingObserver {
  ArsbOverlayHost._(this._ws, this._reports)
      : _recorderFactory = null,
        _player = null,
        _now = null,
        _consent = ArsbVoiceConsentService.I;

  /// For tests: wire a host to fake services, a fake microphone and a fake
  /// voice.
  @visibleForTesting
  ArsbOverlayHost.custom({
    required ArsbWsService ws,
    DriveReportService? reports,
    ArsbRecorder Function()? recorderFactory,
    ArsbVoicePlayer? player,
    DateTime Function()? now,
    ArsbVoiceConsentService? consent,
  })  : _consent = consent ?? ArsbVoiceConsentService.I,
        _ws = ws,
        _reports = reports ?? DriveReportService.I,
        _recorderFactory = recorderFactory,
        _player = player,
        _now = now;

  static final ArsbOverlayHost I = ArsbOverlayHost._(ArsbWsService.I, DriveReportService.I);

  final ArsbWsService _ws;
  final DriveReportService _reports;
  final ArsbRecorder Function()? _recorderFactory;
  final ArsbVoicePlayer? _player;
  final DateTime Function()? _now;
  final ArsbVoiceConsentService _consent;

  bool _attached = false;
  final List<StreamSubscription<Object?>> _subs = [];

  bool get isAttached => _attached;

  /// What HomeScreen calls. Ships dark: attaches only while a feature that uses
  /// the host is switched on, and wires up only that feature's half.
  ///
  ///  * FeatureFlags.arsbVoiceCheckin: the check-in socket's screens and the ARSB
  ///    audio context. That context applies to every audioplayers player in the
  ///    app (the ride-request sound, the chimes), so a build without the voice
  ///    feature must never reach it.
  ///  * FeatureFlags.driveReport: the "report ready" banner.
  ///
  /// Safe to call again: with the same flags it does nothing; when a flag has
  /// moved (the server switched a feature on late, or off) the host detaches
  /// and re-wires the halves that are now on, or stays detached.
  void attachIfEnabled() {
    final voice = FeatureFlags.arsbVoiceCheckin;
    final report = FeatureFlags.driveReport;
    if (_attached && voice == _voice && report == _report) return;
    detach();
    if (!voice && !report) return;
    attach(voice: voice, report: report);
  }

  bool _voice = false;
  bool _report = false;

  /// Idempotent. [voice] and [report] choose which half is wired (both by
  /// default; [attachIfEnabled] decides from the flags).
  void attach({bool voice = true, bool report = true}) {
    if (_attached) return;
    _attached = true;
    _voice = voice;
    _report = report;
    if (voice) {
      // Before any ARSB or app sound plays: share the speaker with navigation.
      unawaited(configureArsbAudio());
      _subs
        ..add(_ws.checkIns.listen(_onCheckIn))
        ..add(_ws.nudges.listen((n) => ArsbCheckinOverlay.onNudge(n, player: _player)))
        ..add(_ws.serverErrors.listen(_onServerError))
        ..add(_ws.coaching.listen(ArsbCheckinOverlay.showCoaching))
        ..add(_ws.geofenceAlerts.listen((a) => GeofenceAlertBanner.show(a)))
        ..add(_ws.liveness.listen(ArsbCheckinOverlay.onLiveness));
      _ws.activeRideId.addListener(_onRideChanged);
      _ws.state.addListener(_onWsState);
      WidgetsBinding.instance.addObserver(this);
    }
    if (report) _subs.add(_reports.readyReports.listen(_onReportReady));
  }

  void detach() {
    if (!_attached) return;
    _attached = false;
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();
    _ws.activeRideId.removeListener(_onRideChanged);
    _ws.state.removeListener(_onWsState);
    WidgetsBinding.instance.removeObserver(this);
    _voice = false;
    _report = false;
  }

  void _onServerError(ArsbServerError error) {
    ArsbCheckinOverlay.onServerError(error);
    // The server says this driver has not (or no longer has) opted in: re-read
    // the answer. If it really is "no", the socket and sheet close themselves.
    if (error.code == ArsbErrorCode.voiceConsentRequired) {
      unawaited(_consent.refresh());
    }
  }

  void _onCheckIn(ArsbCheckInRequest request) {
    ArsbCheckinOverlay.show(
      request,
      recorder: _recorderFactory?.call(),
      player: _player,
      sendAudio: _ws.sendAudio,
      sendConfirm: _ws.sendConfirm,
      now: _now,
    );
  }

  /// The driver turned voice check-ins off while a check-in was on screen: it
  /// closes at once, so nothing more is recorded after they withdrew consent.
  void _onWsState() {
    if (_ws.state.value == ArsbWsState.awaitingConsent) ArsbCheckinOverlay.hide();
  }

  /// The ride ended (or switched): nothing about the old one should linger.
  void _onRideChanged() {
    if (_ws.activeRideId.value != null) return;
    ArsbCheckinOverlay.hide();
    GeofenceAlertBanner.hide();
    ArsbTopLayer.hide('coaching');
    ArsbTopLayer.hide('nudge');
  }

  /// How long in the background before an open socket can no longer be trusted
  /// (the OS suspends or drops it); after this the connection is replaced.
  static const Duration staleAfter = Duration(seconds: 15);

  DateTime? _leftAt;

  DateTime _clock() => (_now ?? DateTime.now)();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _leftAt ??= _clock();
      case AppLifecycleState.inactive:
        break; // a call banner or the app switcher: not away yet
      case AppLifecycleState.resumed:
        final left = _leftAt;
        _leftAt = null;
        final away = left == null ? Duration.zero : _clock().difference(left);
        _ws.onAppResumed(verify: away >= staleAfter);
    }
  }

  /// A report finished while the driver was doing something else: say so
  /// quietly, with a way in. Never opens a screen by itself — they may be
  /// mid-ride.
  void _onReportReady(DriveReport report) {
    final score = report.safetyScore;
    ArsbTopLayer.show(
      key: 'drive-report',
      priority: 3,
      duration: const Duration(seconds: 12),
      builder: (_) => ArsbToastCard(
        icon: Icons.insights_rounded,
        title: 'Your drive report is ready',
        message: score == null
            ? 'Tap to see how that trip went.'
            : 'Safety score $score — tap to see how that trip went.',
        accent: RidenColors.successGreen,
        onTap: () {
          ArsbTopLayer.hide('drive-report');
          DriveReportScreen.open(report.rideId);
        },
      ),
    );
  }
}
