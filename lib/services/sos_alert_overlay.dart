import 'dart:async';

import 'package:flutter/material.dart';
import '../utils/overlay_access.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

/// Persistent "your passenger has requested assistance" banner.
///
/// Raised by the `passenger_sos_driver_alert` push. Sits above every
/// screen (an app-level [OverlayEntry], so it survives sheet changes and
/// navigation), cannot be dismissed for the first 60 s, and clears when
/// the driver taps "I've checked on them" or after 5 minutes. Local UX
/// only — nothing is sent back to the server.
class SosAlertOverlay {
  SosAlertOverlay._();

  static const Duration lockFor = Duration(seconds: 60);
  static const Duration autoClearAfter = Duration(minutes: 5);

  static OverlayEntry? _entry;
  static Timer? _autoClear;
  static String? _rideId;

  static bool get isShowing => _entry != null;

  static void show({String? rideId}) {
    if (_entry != null) {
      // Already up for this or another ride — keep the original timer.
      return;
    }
    final overlay = _overlayState();
    if (overlay == null) {
      // No navigator yet (cold start) — retry once the first frame is up.
      WidgetsBinding.instance.addPostFrameCallback((_) => show(rideId: rideId));
      return;
    }
    _rideId = rideId;
    final since = DateTime.now();
    _entry = OverlayEntry(
      builder: (_) => _SosBanner(since: since, onAcknowledged: hide),
    );
    overlay.insert(_entry!);
    _autoClear = Timer(autoClearAfter, hide);
    // ignore: avoid_print
    debugLog('[sos] passenger SOS banner shown for ride ${rideId ?? '?'}');
  }

  static void hide() {
    _autoClear?.cancel();
    _autoClear = null;
    _entry?.remove();
    _entry = null;
    // ignore: avoid_print
    debugLog('[sos] passenger SOS banner acknowledged/cleared (ride ${_rideId ?? '?'})');
    _rideId = null;
  }

  // `Overlay.maybeOf(Get.overlayContext!, rootOverlay: true)` returns null on current
  // Flutter, so the banner never appeared; the navigator's own overlay always works
  // (see utils/overlay_access.dart, with the same fallback for a cold start).
  static OverlayState? _overlayState() => rootOverlayState();
}

class _SosBanner extends StatefulWidget {
  const _SosBanner({required this.since, required this.onAcknowledged});

  final DateTime since;
  final VoidCallback onAcknowledged;

  @override
  State<_SosBanner> createState() => _SosBannerState();
}

class _SosBannerState extends State<_SosBanner> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = DateTime.now().difference(widget.since);
    final remaining = SosAlertOverlay.lockFor - elapsed;
    final unlocked = remaining <= Duration.zero;
    const red = Color(0xFFD32F2F);

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Material(
        color: Colors.transparent,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              decoration: BoxDecoration(
                color: red,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: red.withValues(alpha: 0.45),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, color: Colors.white, size: 26),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Your passenger has requested assistance. Please check on them.',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: unlocked ? widget.onAcknowledged : null,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        disabledForegroundColor: Colors.white70,
                        backgroundColor: Colors.white.withValues(alpha: unlocked ? 0.22 : 0.10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      ),
                      child: Text(
                        unlocked
                            ? "I've checked on them"
                            : "I've checked on them (${remaining.inSeconds}s)",
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
