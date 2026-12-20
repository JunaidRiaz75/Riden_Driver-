import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/services/arsb_mic_permission.dart';
import 'package:riden_driver_app/services/arsb_voice_consent_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/widgets/riden_primary_button.dart';
import 'package:riden_driver_app/widgets/riden_sheet.dart';

/// "Voice safety check-ins" — the opt-in the driver must give before Riden may
/// ever record or process their voice (PIPEDA).
///
/// Shown once, to a driver who has never answered (or whose consent wording
/// has since changed), when Home first appears ([promptIfUndecided]); and again
/// whenever they switch the Settings toggle on ([show] with `fromSettings`). The answer is stored server-side
/// (`POST /drivers/me/voice-consent`) — nothing is assumed locally, and nothing
/// is switched on if the server could not record it.
class VoiceConsentSheet extends StatefulWidget {
  const VoiceConsentSheet({
    super.key,
    this.fromSettings = false,
    this.service,
    this.requestMic,
  });

  /// Opened from the Settings toggle: "No thanks" just cancels instead of
  /// recording a refusal.
  final bool fromSettings;

  /// Injected in tests.
  final ArsbVoiceConsentService? service;

  /// Asks the OS for the microphone; defaults to the real prompt. Injected in
  /// tests.
  final Future<bool> Function()? requestMic;

  /// Shows the sheet. Completes with true (turned on), false (declined) or null
  /// (dismissed without answering).
  static Future<bool?> show({bool fromSettings = false}) {
    return Get.bottomSheet<bool>(
      Builder(
        builder: (context) => TabletSheetWidth(
          child: VoiceConsentSheet(fromSettings: fromSettings),
        ),
      ),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );
  }

  /// Offers the sheet — at most once per app session, only if the driver has
  /// never answered, and only when they are not mid-ride or looking at another
  /// sheet. [isBusy] lets the caller veto (an active ride).
  static Future<void> promptIfUndecided({bool Function()? isBusy}) async {
    final svc = ArsbVoiceConsentService.I;
    if (svc.promptedThisSession) return;
    if (isBusy?.call() == true ||
        Get.isBottomSheetOpen == true ||
        Get.isDialogOpen == true) {
      return;
    }
    final consent = svc.current.value ?? await svc.refresh();
    // Unreadable (offline): try again next time. Already answered (opted in, or
    // said no) and the wording unchanged: never nag.
    if (consent == null || !consent.needsPrompt) return;
    // Things may have changed while we were asking the server.
    if (isBusy?.call() == true ||
        Get.isBottomSheetOpen == true ||
        Get.isDialogOpen == true) {
      return;
    }
    svc.markPrompted();
    await show();
  }

  /// What HomeScreen starts when it appears: a few seconds later, offer the
  /// consent sheet to a driver who has never answered, then (if they are opted
  /// in) settle the one-time microphone prompt at rest so it never first
  /// appears inside a live check-in.
  ///
  /// Ships dark: while FeatureFlags.arsbVoiceCheckin is off this returns at once
  /// — no timer, no request to the API, no sheet, no OS prompt — so an API
  /// without `/drivers/me/voice-consent` never shows drivers a sheet that
  /// cannot work. [mounted] and [isBusy] come from the screen; [prompt] and
  /// [askMic] are injected in tests.
  static Future<void> offerAfterHome({
    required bool Function() mounted,
    required bool Function() isBusy,
    Duration delay = const Duration(seconds: 4),
    Future<void> Function({bool Function()? isBusy})? prompt,
    Future<bool> Function({bool Function()? isBusy})? askMic,
  }) async {
    if (!FeatureFlags.arsbVoiceCheckin) return;
    await Future<void>.delayed(delay);
    if (!mounted()) return;
    await (prompt ?? promptIfUndecided)(isBusy: isBusy);
    if (mounted() && ArsbVoiceConsentService.I.current.value?.given == true) {
      await (askMic ?? ArsbMicPermission.askOnce)(isBusy: isBusy);
    }
  }

  @override
  State<VoiceConsentSheet> createState() => _VoiceConsentSheetState();
}

class _VoiceConsentSheetState extends State<VoiceConsentSheet> {
  bool _busy = false;
  String? _error;

  ArsbVoiceConsentService get _svc =>
      widget.service ?? ArsbVoiceConsentService.I;

  Future<void> _turnOn() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _svc.setConsent(true);
      // Consent is stored. Now — here, with nothing else going on, never first
      // inside a live check-in — get the microphone permission out of the way.
      var micOk = true;
      try {
        micOk = await (widget.requestMic ?? ArsbMicPermission.request)();
      } catch (_) {}
      if (!mounted) return;
      Get.back(result: true);
      RidenSnackbar.success(
        title: 'Voice check-ins are on',
        message: micOk
            ? 'You can turn them off any time in Settings.'
            : 'Turn the microphone on in Settings to answer by voice. You can still tap "I\'m OK".',
        playFeedback: false,
      );
    } on VoiceConsentException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  /// Declining. Never withdraws consent that is on record: from Settings, or
  /// when the driver has already agreed (a re-consent request for new wording),
  /// "Not now" just closes — they keep what they agreed to and are asked again
  /// next session. Only a driver with no answer on record gets a refusal
  /// recorded, so they are not asked every session.
  Future<void> _noThanks() async {
    if (_busy) return;
    final known = _svc.current.value;
    final alreadyAgreed = known?.given == true;
    if (widget.fromSettings || alreadyAgreed) {
      Get.back();
      return;
    }
    setState(() => _busy = true);
    try {
      await _svc.setConsent(false);
    } on VoiceConsentException {
      // Best effort: they will simply be asked again next session.
    }
    if (mounted) Get.back(result: false);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? Colors.white : AppColors.textDark;
    final secondary = isDark ? RidenColors.textSecondary : AppColors.textLight;
    final reconsent = _svc.current.value?.needsReconsent == true;

    return RidenSheet(
      maxHeightFactor: 0.92,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 6, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: RidenColors.accentCyan.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.record_voice_over_rounded,
                color: RidenColors.accentCyan,
                size: 30,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Voice safety check-ins',
              textAlign: TextAlign.center,
              style: AppTypography.h2(primary),
            ),
            const SizedBox(height: 8),
            if (reconsent) ...[
              Text(
                'We\'ve updated how voice check-ins work. Please review and confirm.',
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall(
                  const Color(0xFFF5A623),
                ).copyWith(height: 1.4),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              'During a ride, Riden can check in on you by voice — you\'ll hear a short '
              'prompt and say a word out loud so we know you\'re OK.',
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium(secondary).copyWith(height: 1.5),
            ),
            const SizedBox(height: 20),
            const _Point(
              icon: Icons.graphic_eq_rounded,
              text:
                  'Your voice is used only to confirm you\'re OK. Your replies are processed '
                  'by speech-to-text and AI services.',
            ),
            const _Point(
              icon: Icons.lock_outline_rounded,
              text:
                  'Only a fingerprint (hash) of what you say is kept — except lost-item '
                  'reports, which keep the text.',
            ),
            const _Point(
              icon: Icons.tune_rounded,
              text: 'You can turn this off any time in Settings.',
            ),
            const SizedBox(height: 22),
            if (_error != null) ...[
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall(const Color(0xFFF5A623)),
              ),
              const SizedBox(height: 12),
            ],
            RidenPrimaryButton(
              text: 'Turn on voice check-ins',
              isLoading: _busy,
              onTap: () => unawaited(_turnOn()),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: _busy ? null : () => unawaited(_noThanks()),
              child: Text(
                widget.fromSettings || reconsent ? 'Not now' : 'No thanks',
                style: AppTypography.button(secondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? Colors.white : AppColors.textDark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: RidenColors.accentCyan, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: AppTypography.bodyMedium(primary).copyWith(height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}
