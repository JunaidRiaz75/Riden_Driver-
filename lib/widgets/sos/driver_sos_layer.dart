import 'dart:async';

import 'package:flutter/material.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/services/client_config.dart';
import 'package:riden_driver_app/services/driver_sos.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_theme.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_button.dart';
import 'package:url_launcher/url_launcher.dart';

/// Puts the driver SOS above every route: wrap the app's navigator with it
/// (GetMaterialApp.builder). Being above the navigator, the countdown and
/// the SOS screen survive any navigation, sheet or dialog underneath.
class DriverSosLayer extends StatelessWidget {
  const DriverSosLayer({super.key, required this.child, this.sos});

  final Widget child;

  /// Defaults to [DriverSos.I].
  final DriverSos? sos;

  @override
  Widget build(BuildContext context) {
    final controller = sos ?? DriverSos.I;
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        child,
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            if (!controller.isOpen) return const SizedBox.shrink();
            if (controller.phase == SosPhase.countdown) {
              return Positioned.fill(child: SosCountdownView(sos: controller));
            }
            if (controller.minimized) {
              return Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SosMinimizedPill(sos: controller),
              );
            }
            return Positioned.fill(child: SosActiveView(sos: controller));
          },
        ),
      ],
    );
  }
}

/// The emergency screens are always dark, whatever the app theme.
class _SosScaffold extends StatelessWidget {
  const _SosScaffold({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: AppTheme.darkTheme,
      child: Material(
        color: RidenColors.backgroundBase.withValues(alpha: 0.97),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight - 36),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 3 s before anything is sent: a big Cancel and the call choice.
class SosCountdownView extends StatelessWidget {
  const SosCountdownView({super.key, required this.sos});

  final DriverSos sos;

  @override
  Widget build(BuildContext context) {
    final left = sos.countdownLeft;
    final car = sos.source.isCar;
    return _SosScaffold(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 8),
              Center(child: _CountdownDial(seconds: left, total: DriverSos.countdownSeconds)),
              const SizedBox(height: 20),
              Text(
                'Alerting Riden in $left',
                key: const ValueKey('sos-countdown-title'),
                textAlign: TextAlign.center,
                style: AppTypography.h2(Colors.white),
              ),
              const SizedBox(height: 6),
              Text(
                car
                    ? "Silent alert from your car. Riden's safety team will see where you are."
                    : "Riden's safety team will see where you are.",
                textAlign: TextAlign.center,
                style: AppTypography.bodyMedium(RidenColors.textSecondary),
              ),
              const SizedBox(height: 24),
              if (!car) ...[
                _ChoiceTile(
                  key: const ValueKey('sos-choice-call'),
                  icon: Icons.phone_in_talk_rounded,
                  title: 'Alert Riden + call ${sos.emergencyNumber}',
                  subtitle: 'Your dialer opens once Riden has the alert.',
                  selected: sos.call911,
                  onTap: () => sos.chooseCall911(true),
                ),
                const SizedBox(height: 10),
                _ChoiceTile(
                  key: const ValueKey('sos-choice-silent'),
                  icon: Icons.notifications_off_rounded,
                  title: 'Alert Riden only (silent)',
                  subtitle: 'No call. Nothing rings or plays.',
                  selected: !sos.call911,
                  onTap: () => sos.chooseCall911(false),
                ),
              ],
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: _NeutralButton(
              key: const ValueKey('sos-countdown-cancel'),
              label: 'Cancel',
              height: 64,
              onPressed: sos.cancelCountdown,
            ),
          ),
        ],
      ),
    );
  }
}

/// The SOS in progress: status, Call 911, cancel / I'm safe, support.
class SosActiveView extends StatefulWidget {
  const SosActiveView({super.key, required this.sos, this.supportPhone});

  final DriverSos sos;

  /// Defaults to [ApiConstants.supportPhone]; empty hides the button.
  final String? supportPhone;

  @override
  State<SosActiveView> createState() => _SosActiveViewState();
}

class _SosActiveViewState extends State<SosActiveView> {
  Timer? _tick;
  String _serverSupport = '';

  DriverSos get sos => widget.sos;

  /// The number for "Call Riden support": the one handed to the widget, else
  /// the build's, else (when both are empty) the server's `support_phone`.
  String get _supportNumber {
    final given = widget.supportPhone ?? ApiConstants.supportPhone;
    return given.isNotEmpty ? given : _serverSupport;
  }

  Future<void> _loadServerSupport() async {
    if ((widget.supportPhone ?? ApiConstants.supportPhone).isNotEmpty) return;
    _serverSupport = ClientConfigService.I.lastGood?.supportPhone ?? '';
    try {
      final config = await ClientConfigService.I.refresh().timeout(
        const Duration(seconds: 5),
      );
      final n = config?.supportPhone ?? '';
      if (mounted && n != _serverSupport) setState(() => _serverSupport = n);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    unawaited(_loadServerSupport());
    // Repaints the false-alarm seconds while there are some to show, and once
    // more when the window closes (Cancel gives way to "I'm safe").
    var couldCancel = sos.canCancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      final canCancel = sos.canCancel();
      if (mounted && (canCancel || couldCancel)) setState(() {});
      couldCancel = canCancel;
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Color get _statusColor {
    switch (sos.phase) {
      case SosPhase.retrying:
        return RidenColors.brandRed;
      case SosPhase.alerted:
      case SosPhase.acknowledged:
      case SosPhase.legacyAlerted:
        return RidenColors.indicatorGreen;
      case SosPhase.sending:
        return RidenColors.warningYellow;
      default:
        return Colors.white;
    }
  }

  String get _detail {
    switch (sos.phase) {
      case SosPhase.sending:
        return "Telling Riden's safety team where you are.";
      case SosPhase.retrying:
        return 'Check your signal. We keep trying until it goes through.';
      case SosPhase.alerted:
        final m = sos.incident?.message ?? '';
        return m.isNotEmpty ? m : "Stay where it's safe. Your location is being shared.";
      case SosPhase.acknowledged:
        return 'Your location is being shared. Keep your phone with you.';
      case SosPhase.legacyAlerted:
        return "Riden's safety team has your alert.";
      case SosPhase.closed:
        return 'This alert is closed.';
      default:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final phase = sos.phase;
    final closed = phase == SosPhase.closed;
    final sending = phase == SosPhase.sending || phase == SosPhase.retrying;
    final legacy = sos.isLegacy;
    final canCancel = sos.canCancel();
    final showSafe = sos.hasIncident && !canCancel && !sos.safeSent;
    final support = _supportNumber;
    final secondsLeft = sos.cancelSecondsLeft();

    return _SosScaffold(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: RidenColors.brandRed,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text('SOS', style: AppTypography.label(Colors.white).copyWith(fontWeight: FontWeight.w700)),
                  ),
                  const Spacer(),
                  if (!closed && !legacy)
                    TextButton(
                      key: const ValueKey('sos-minimise'),
                      onPressed: sos.minimize,
                      child: Text('Minimise', style: AppTypography.label(RidenColors.textSecondary)),
                    ),
                ],
              ),
              const SizedBox(height: 28),
              Icon(
                closed ? Icons.verified_user_rounded : Icons.shield_rounded,
                size: 72,
                color: _statusColor,
              ),
              const SizedBox(height: 16),
              Text(
                sos.statusLine,
                key: const ValueKey('sos-status'),
                textAlign: TextAlign.center,
                style: AppTypography.h2(_statusColor),
              ),
              const SizedBox(height: 8),
              Text(
                _detail,
                textAlign: TextAlign.center,
                style: AppTypography.bodyMedium(RidenColors.textSecondary),
              ),
              if (sos.notice.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  sos.notice,
                  key: const ValueKey('sos-notice'),
                  textAlign: TextAlign.center,
                  style: AppTypography.bodyMedium(Colors.white),
                ),
              ],
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!closed) ...[
                  ArsbButton(
                    key: const ValueKey('sos-call-911'),
                    label: 'Call ${sos.emergencyNumber}',
                    icon: Icons.phone_rounded,
                    tone: ArsbTone.error,
                    height: 60,
                    highStakes: true,
                    onPressed: () => unawaited(sos.callEmergency()),
                  ),
                  const SizedBox(height: 12),
                ],
                if (sending || canCancel) ...[
                  _NeutralButton(
                    key: const ValueKey('sos-cancel'),
                    label: canCancel && secondsLeft > 0
                        ? 'Cancel — false alarm (${secondsLeft}s)'
                        : 'Cancel — false alarm',
                    onPressed: sos.busy ? null : () => unawaited(sos.cancelAlert()),
                  ),
                  const SizedBox(height: 12),
                ],
                if (showSafe) ...[
                  ArsbButton(
                    key: const ValueKey('sos-safe'),
                    label: "I'm safe",
                    icon: Icons.check_circle_rounded,
                    tone: ArsbTone.success,
                    loading: sos.busy,
                    onPressed: () => unawaited(sos.markSafe()),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    DriverSos.safeCopy,
                    textAlign: TextAlign.center,
                    style: AppTypography.bodySmall(RidenColors.textSecondary),
                  ),
                  const SizedBox(height: 12),
                ],
                if (!closed && support.isNotEmpty) ...[
                  ArsbButton(
                    key: const ValueKey('sos-call-support'),
                    label: 'Call Riden support',
                    icon: Icons.support_agent_rounded,
                    onPressed: () => unawaited(_callSupport(support)),
                  ),
                  const SizedBox(height: 12),
                ],
                if (closed || legacy)
                  _NeutralButton(
                    key: const ValueKey('sos-close'),
                    label: 'Close',
                    onPressed: sos.dismiss,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Future<void> _callSupport(String number) async {
    try {
      await launchUrl(Uri(scheme: 'tel', path: number));
    } catch (_) {}
  }
}

/// The minimised SOS: a red strip under the status bar; tap to reopen.
class SosMinimizedPill extends StatelessWidget {
  const SosMinimizedPill({super.key, required this.sos});

  final DriverSos sos;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: const ValueKey('sos-pill'),
            borderRadius: BorderRadius.circular(16),
            onTap: sos.expand,
            child: Ink(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFD32F2F), Color(0xFF8E1B1B)],
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: RidenColors.brandRed.withValues(alpha: 0.4),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  const Icon(Icons.shield_rounded, color: Colors.white, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'SOS · ${sos.statusLine}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.label(Colors.white).copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text('Open', style: AppTypography.label(Colors.white)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CountdownDial extends StatelessWidget {
  const _CountdownDial({required this.seconds, required this.total});

  final int seconds;
  final int total;

  @override
  Widget build(BuildContext context) {
    final value = (seconds / total).clamp(0.0, 1.0);
    return SizedBox(
      width: 132,
      height: 132,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.expand(
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: value),
              duration: const Duration(milliseconds: 900),
              builder: (context, v, _) => CircularProgressIndicator(
                value: v,
                strokeWidth: 8,
                color: RidenColors.brandRed,
                backgroundColor: Colors.white.withValues(alpha: 0.12),
              ),
            ),
          ),
          Container(
            width: 96,
            height: 96,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFF5A5A), Color(0xFFB3141C)],
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              '$seconds',
              textScaler: TextScaler.noScaling,
              style: AppTypography.h1(Colors.white).copyWith(fontSize: 44),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: title,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected
                ? RidenColors.brandRed.withValues(alpha: 0.16)
                : Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
            border: Border.all(
              color: selected ? RidenColors.brandRed : RidenColors.glassBorder,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, color: selected ? Colors.white : RidenColors.textSecondary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTypography.bodyLarge(Colors.white)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: AppTypography.bodySmall(RidenColors.textSecondary)),
                  ],
                ),
              ),
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: selected ? RidenColors.brandRed : RidenColors.textHint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A large outlined glass button (Cancel / Close): visible, never red.
class _NeutralButton extends StatelessWidget {
  const _NeutralButton({super.key, required this.label, required this.onPressed, this.height = 52});

  final String label;
  final VoidCallback? onPressed;
  final double height;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      onTap: onPressed,
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: Container(
            height: height,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: 0.16),
                  Colors.white.withValues(alpha: 0.06),
                ],
              ),
              borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
              border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
            ),
            child: Text(label, style: AppTypography.button(Colors.white)),
          ),
        ),
      ),
    );
  }
}
