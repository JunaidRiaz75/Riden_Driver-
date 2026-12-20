import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/controllers/liveness_flow_controller.dart';
import 'package:riden_driver_app/models/arsb_message.dart';
import 'package:riden_driver_app/services/arsb_checkin_controller.dart';
import 'package:riden_driver_app/services/arsb_voice_consent_service.dart';
import 'package:riden_driver_app/services/arsb_voice_player.dart';
import 'package:riden_driver_app/services/arsb_voice_recorder.dart';
import 'package:riden_driver_app/services/arsb_ws_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/overlay_access.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/arsb_toast_card.dart';
import 'package:riden_driver_app/widgets/arsb_top_layer.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/liveness_feedback.dart';
import 'package:riden_driver_app/widgets/riden_primary_button.dart';

/// The ARSB's voice surfaces on the active-ride screen:
///
///  * [show] — "Riden Safety Check — please respond": a bottom sheet that
///    speaks the prompt, shows the challenge word ("Say: maple") and takes the
///    driver's spoken reply on a hold-to-speak mic (5 s, WAV 16 kHz mono).
///  * [onNudge] — the server's acknowledgement ("Thanks — you're all set") when
///    a check-in is open, otherwise a short toast; the audio plays either way.
///  * [showCoaching] — an unobtrusive coaching banner.
///
/// Everything is an app-level [OverlayEntry] (like the passenger-SOS banner),
/// not a modal route: the map and navigation stay visible and usable above it.
class ArsbCheckinOverlay {
  ArsbCheckinOverlay._();

  static OverlayEntry? _entry;
  static ArsbCheckInController? _controller;
  static ArsbRecorder? _ownedRecorder;

  /// The liveness feedback state for the open check-in; null while
  /// ArsbUiFlags.livenessFeedback is off (then LIVENESS frames are ignored).
  static LivenessFlowController? _liveness;
  static const String _livenessTag = 'arsb-checkin-liveness';

  static bool get isShowing => _entry != null;

  /// Opens the check-in for [request], replacing one already up. The
  /// parameters default to the real recorder / player / socket; tests pass
  /// fakes.
  static void show(
    ArsbCheckInRequest request, {
    ArsbRecorder? recorder,
    ArsbVoicePlayer? player,
    bool Function(Uint8List wav)? sendAudio,
    bool Function()? sendConfirm,
    String? language,
    DateTime Function()? now,
  }) {
    final overlay = rootOverlayState();
    if (overlay == null) return;

    // The server re-sends the open check-in when the socket reconnects. If it
    // is the one already on screen, change nothing (a recording in progress and
    // the spoken prompt stay) and only restart the clock.
    final open = _controller;
    if (open != null && !open.isClosed && _sameCheckIn(open.request, request)) {
      open.refreshWindow(request.respondWithin);
      return;
    }
    hide(); // a genuinely different check-in supersedes the old one

    final usedRecorder = recorder ?? DeviceArsbRecorder();
    if (recorder == null) _ownedRecorder = usedRecorder;
    late final ArsbCheckInController controller;
    controller = ArsbCheckInController(
      request: request,
      recorder: usedRecorder,
      player: player ?? ArsbVoicePlayer.I,
      sendAudio: sendAudio ?? ArsbWsService.I.sendAudio,
      sendConfirm: sendConfirm ?? ArsbWsService.I.sendConfirm,
      timer: Timer.new,
      now: now,
      language: language ?? ArsbVoiceConsentService.I.current.value?.locale,
      onClose: (reason) => _onClosed(controller, reason),
    );
    LivenessFlowController? liveness;
    if (ArsbUiFlags.livenessFeedback) {
      // "Continue" on the fail sheet: the server has already escalated the
      // check-in (M-06), so the sheet just closes. Try Again needs nothing:
      // onLiveness already put the sheet back on the prompt with the mic on.
      liveness = LivenessFlowController(onEscalate: controller.dismiss);
      Get.put(liveness, tag: _livenessTag);
    }
    final flow = liveness;
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: flow == null
            ? _CheckinSheet(controller: controller)
            : LivenessFeedbackHost(
                controller: flow,
                // The retry / fail sheets are modal routes, which this entry
                // (inserted before them) would cover: the check-in sheet steps
                // aside while one is up and comes back when it is dismissed.
                child: Obx(
                  () => Offstage(
                    offstage: flow.phase.value == LivenessPhase.retry ||
                        flow.phase.value == LivenessPhase.failed,
                    child: _CheckinSheet(controller: controller),
                  ),
                ),
              ),
      ),
    );
    _controller = controller;
    _liveness = liveness;
    _entry = entry;
    overlay.insert(entry);
    controller.start();
  }

  /// Closes the check-in (the ride ended, or consent was withdrawn).
  static void hide() => _controller?.dismiss();

  /// A server ERROR frame: shown in the open check-in (a no-op without one).
  static void onServerError(ArsbServerError error) => _controller?.onServerError(error);

  /// The M-02 LIVENESS frame for the reply just sent: the open check-in goes
  /// back to the prompt on a retry / fail, and the liveness feedback shows the
  /// verified tick, the retry sheet or the fail sheet. A no-op without an open
  /// check-in, and while ArsbUiFlags.livenessFeedback is off.
  static void onLiveness(ArsbLiveness message) {
    final open = _controller;
    final flow = _liveness;
    if (open == null || open.isClosed || flow == null) return;
    open.onLiveness(message.result.verdict);
    flow.submit(message.result);
  }

  /// The same check-in: same ride and same challenge word (or, for a word-less
  /// one, the same text).
  static bool _sameCheckIn(ArsbCheckInRequest a, ArsbCheckInRequest b) {
    if (a.rideId != b.rideId) return false;
    if (a.challengeWord.isNotEmpty || b.challengeWord.isNotEmpty) {
      return a.challengeWord == b.challengeWord;
    }
    return a.text == b.text;
  }

  /// The server's NUDGE. While a check-in is waiting on its reply it is the
  /// acknowledgement; otherwise it is a short toast. The audio plays either way.
  static void onNudge(ArsbNudge nudge, {ArsbVoicePlayer? player}) {
    final open = _controller;
    if (open != null && !open.isClosed) {
      open.onNudge(nudge);
      return;
    }
    if (nudge.isEmpty) return;
    unawaited((player ?? ArsbVoicePlayer.I).say(
      text: nudge.text,
      audioB64: nudge.audioB64,
      mime: nudge.audioMime,
      language: ArsbVoiceConsentService.I.current.value?.locale,
    ));
    if (nudge.text.isEmpty) return;
    ArsbTopLayer.show(
      key: 'nudge',
      priority: 1,
      duration: const Duration(seconds: 6),
      builder: (_) => ArsbToastCard(
        icon: Icons.record_voice_over_outlined,
        title: 'Riden',
        message: nudge.text,
        accent: RidenColors.accentCyan,
      ),
    );
  }

  /// A coaching tip as a quiet banner under the status bar.
  static void showCoaching(ArsbCoaching coaching) {
    ArsbTopLayer.show(
      key: 'coaching',
      priority: 2,
      duration: const Duration(seconds: 9),
      builder: (_) => ArsbToastCard(
        icon: Icons.lightbulb_outline_rounded,
        title: 'Driving tip',
        message: coaching.text,
        accent: RidenColors.successGreen,
      ),
    );
  }

  static void _onClosed(ArsbCheckInController controller, CheckInClose reason) {
    final entry = identical(_controller, controller) ? _entry : null;
    final recorder = identical(_controller, controller) ? _ownedRecorder : null;
    final liveness = identical(_controller, controller) ? _liveness : null;
    if (identical(_controller, controller)) {
      _controller = null;
      _entry = null;
      _ownedRecorder = null;
      _liveness = null;
    }
    if (liveness != null) {
      // A retry sheet left up would offer "Try Again" for a check-in that is
      // gone. The fail sheet stays: its message ("escalated to dispatch") is
      // still true and its button only closes it.
      final retrySheetUp = liveness.phase.value == LivenessPhase.retry;
      Get.delete<LivenessFlowController>(tag: _livenessTag, force: true);
      if (retrySheetUp) Future<void>.microtask(() => Get.key.currentState?.pop());
    }
    if (reason == CheckInClose.tapConfirmed) {
      RidenSnackbar.success(
        title: 'Noted — thank you',
        message: 'Turn the microphone on in Settings to answer check-ins by voice next time.',
        playFeedback: false,
      );
    }
    // The controller is still inside its own close() right now; tear the view
    // down once it has finished.
    Future<void>.microtask(() {
      entry?.remove();
      controller.dispose();
      if (recorder != null) unawaited(recorder.dispose());
    });
  }

}

class _CheckinSheet extends StatefulWidget {
  const _CheckinSheet({required this.controller});

  final ArsbCheckInController controller;

  @override
  State<_CheckinSheet> createState() => _CheckinSheetState();
}

class _CheckinSheetState extends State<_CheckinSheet> with TickerProviderStateMixin {
  late final AnimationController _slide;
  late final AnimationController _countdown;
  late final AnimationController _recording;
  CheckInPhase _lastPhase = CheckInPhase.prompt;

  ArsbCheckInController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _slide = AnimationController(vsync: this, duration: const Duration(milliseconds: 300))
      ..forward();
    _epoch = c.windowEpoch;
    _countdown = AnimationController(vsync: this, duration: c.window)..forward();
    _recording = AnimationController(vsync: this, duration: c.maxRecording);
    c.addListener(_onPhase);
  }

  int _epoch = 0;

  void _onPhase() {
    // The window was re-armed (the server re-sent the check-in, or asked for a
    // retry): restart the bar for the new time.
    if (c.windowEpoch != _epoch) {
      _epoch = c.windowEpoch;
      _countdown.duration = c.window;
      _countdown.forward(from: 0);
    }
    if (c.phase == _lastPhase) return;
    final was = _lastPhase;
    _lastPhase = c.phase;
    if (c.phase == CheckInPhase.recording) {
      HapticFeedback.mediumImpact();
      _recording.forward(from: 0);
    } else if (was == CheckInPhase.recording) {
      HapticFeedback.lightImpact();
      _recording.stop();
    }
    if (c.phase == CheckInPhase.confirmed) HapticFeedback.selectionClick();
  }

  @override
  void dispose() {
    c.removeListener(_onPhase);
    _slide.dispose();
    _countdown.dispose();
    _recording.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenHeight = MediaQuery.of(context).size.height;
    return SlideTransition(
      position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
          .animate(CurvedAnimation(parent: _slide, curve: Curves.easeOutCubic)),
      child: Material(
        type: MaterialType.transparency,
        child: CustomPaint(
          painter: ConicBorderPainter(radius: 30, onlyTop: true, lightMode: !isDark),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
            child: Container(
              color: context.sheetBackground,
              constraints: BoxConstraints(maxHeight: screenHeight * 0.85),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: AnimatedBuilder(
                    animation: c,
                    builder: (context, _) => _content(context, isDark),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, bool isDark) {
    final primary = isDark ? Colors.white : AppColors.textDark;
    final secondary = isDark ? RidenColors.textSecondary : AppColors.textLight;
    final request = c.request;
    final denied = c.phase == CheckInPhase.micDenied;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Time left to answer.
        AnimatedBuilder(
          animation: _countdown,
          builder: (context, _) => LinearProgressIndicator(
            value: 1 - _countdown.value,
            minHeight: 3,
            backgroundColor: primary.withValues(alpha: 0.08),
            valueColor: AlwaysStoppedAnimation<Color>(
              _countdown.value > 0.75 ? const Color(0xFFF5A623) : RidenColors.accentCyan,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: RidenColors.accentCyan.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.shield_outlined,
                        color: RidenColors.accentCyan, size: 21),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Riden Safety Check — please respond',
                      style: AppTypography.bodyLarge(primary)
                          .copyWith(fontWeight: FontWeight.w600, height: 1.25),
                    ),
                  ),
                ],
              ),
              if (request.text.isNotEmpty) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    request.text,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodyMedium(secondary).copyWith(height: 1.4),
                  ),
                ),
              ],
              if (request.challengeWord.isNotEmpty) ...[
                const SizedBox(height: 16),
                _ChallengeWord(word: request.challengeWord, primary: primary, secondary: secondary),
              ],
              const SizedBox(height: 18),
              if (denied)
                _micDeniedPanel(primary, secondary)
              else ...[
                _MicButton(
                  phase: c.phase,
                  recording: _recording,
                  onDown: () => unawaited(c.pressMic()),
                  onUp: () => unawaited(c.releaseMic()),
                ),
                const SizedBox(height: 12),
                // A fixed minimum height, so a caption that wraps to a second
                // line (or changes between states) never moves the mic while a
                // finger is on it.
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: _status(primary, secondary),
                  ),
                ),
                // A noisy car may make speaking hard: confirm with a tap.
                if (c.phase == CheckInPhase.prompt)
                  TextButton(
                    onPressed: c.confirmByTap,
                    child: Text('I\'m OK — tap to confirm', style: AppTypography.label(secondary)),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _status(Color primary, Color secondary) {
    switch (c.phase) {
      case CheckInPhase.recording:
        return Text('Listening… release to send',
            textAlign: TextAlign.center,
            style: AppTypography.label(RidenColors.accentCyan));
      case CheckInPhase.sent:
        return Text('Checking your reply…',
            textAlign: TextAlign.center, style: AppTypography.label(secondary));
      case CheckInPhase.ended:
        // Neutral: the window closed with no objection. Not a green check.
        return Text('Check-in ended',
            textAlign: TextAlign.center, style: AppTypography.label(secondary));
      case CheckInPhase.confirmed:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Thanks — you\'re all set',
                textAlign: TextAlign.center,
                style: AppTypography.bodyLarge(RidenColors.successGreen)
                    .copyWith(fontWeight: FontWeight.w600)),
            if ((c.nudgeText ?? '').isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(c.nudgeText!,
                  textAlign: TextAlign.center, style: AppTypography.bodySmall(secondary)),
            ],
          ],
        );
      case CheckInPhase.prompt:
      case CheckInPhase.micDenied:
        final hint = c.hint;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(hint ?? 'Hold to speak',
                textAlign: TextAlign.center,
                style: AppTypography.label(hint == null ? secondary : const Color(0xFFF5A623))),
            if ((c.nudgeText ?? '').isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(c.nudgeText!,
                  textAlign: TextAlign.center, style: AppTypography.bodySmall(secondary)),
            ],
          ],
        );
    }
  }

  Widget _micDeniedPanel(Color primary, Color secondary) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.mic_off_rounded, color: secondary, size: 34),
        const SizedBox(height: 8),
        Text('Microphone access is off',
            textAlign: TextAlign.center,
            style: AppTypography.bodyLarge(primary).copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(
          'Turn it on in Settings to answer by voice — or tap below to let us know you\'re OK.',
          textAlign: TextAlign.center,
          style: AppTypography.bodySmall(secondary).copyWith(height: 1.4),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: () => unawaited(c.openMicSettings()),
                child: Container(
                  height: 54,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
                    border: Border.all(color: primary.withValues(alpha: 0.22)),
                  ),
                  child: Text('Open Settings', style: AppTypography.button(primary)),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: RidenPrimaryButton(text: 'I\'m OK', onTap: c.confirmByTap),
            ),
          ],
        ),
      ],
    );
  }
}

/// "Say: maple" — the word the driver must repeat, big enough to read at a
/// glance.
class _ChallengeWord extends StatelessWidget {
  const _ChallengeWord({required this.word, required this.primary, required this.secondary});

  final String word;
  final Color primary;
  final Color secondary;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Say: $word',
      child: ExcludeSemantics(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: 'Say: ', style: AppTypography.h3(secondary)),
                TextSpan(
                  text: word,
                  style: AppTypography.h1(RidenColors.accentCyan).copyWith(fontSize: 42, height: 1.1),
                ),
              ],
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}

/// The big hold-to-speak button. A [Listener] (not a gesture detector) so the
/// mic opens the instant a finger lands and closes the instant it lifts — no
/// long-press delay, and a drag off the button still counts as a release.
class _MicButton extends StatelessWidget {
  const _MicButton({
    required this.phase,
    required this.recording,
    required this.onDown,
    required this.onUp,
  });

  final CheckInPhase phase;
  final Animation<double> recording;
  final VoidCallback onDown;
  final VoidCallback onUp;

  static const double _size = 92;

  @override
  Widget build(BuildContext context) {
    final isRecording = phase == CheckInPhase.recording;
    final interactive = phase == CheckInPhase.prompt || phase == CheckInPhase.recording;

    final icon = switch (phase) {
      CheckInPhase.confirmed => Icons.check_rounded,
      CheckInPhase.sent => Icons.more_horiz_rounded,
      CheckInPhase.ended => Icons.mic_none_rounded,
      _ => Icons.mic_rounded,
    };

    final button = AnimatedScale(
      scale: isRecording ? 1.08 : 1,
      duration: const Duration(milliseconds: 140),
      child: SizedBox(
        width: _size + 20,
        height: _size + 20,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // How much of the 5 s is used up.
            if (isRecording)
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: recording,
                  builder: (context, _) => CustomPaint(
                    painter: _RecordRingPainter(progress: recording.value),
                  ),
                ),
              ),
            Container(
              width: _size,
              height: _size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: phase == CheckInPhase.confirmed
                      ? const [Color(0xFF3FD18B), Color(0xFF1C8A58)]
                      : phase == CheckInPhase.ended
                          ? const [Color(0xFF8A8F98), Color(0xFF5B6068)]
                          : const [Color(0xFF7296E4), Color(0xFF174AB7)],
                ),
                boxShadow: [
                  BoxShadow(
                    color: (isRecording ? RidenColors.accentCyan : const Color(0xFF174AB7))
                        .withValues(alpha: isRecording ? 0.55 : 0.4),
                    blurRadius: isRecording ? 28 : 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: CustomPaint(
                painter: ConicBorderPainter(radius: _size / 2),
                child: Icon(icon, color: Colors.white, size: 42),
              ),
            ),
          ],
        ),
      ),
    );

    return Semantics(
      button: true,
      label: 'Hold to speak',
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: interactive ? (_) => onDown() : null,
        onPointerUp: interactive ? (_) => onUp() : null,
        onPointerCancel: interactive ? (_) => onUp() : null,
        child: button,
      ),
    );
  }
}

/// The 5-second progress ring around the mic while it is open.
class _RecordRingPainter extends CustomPainter {
  _RecordRingPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 3;
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = Colors.white.withValues(alpha: 0.12),
    );
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * progress.clamp(0.0, 1.0),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..color = RidenColors.accentCyan,
    );
  }

  @override
  bool shouldRepaint(_RecordRingPainter old) => old.progress != progress;
}
