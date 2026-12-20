import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:riden_driver_app/models/arsb_message.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/arsb_audio_session.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/arsb_top_layer.dart';

/// "Heads up: restricted zone" — the banner for the ARSB's GEOFENCE_ALERT.
///
/// Pinned under the status bar for ~8 s, with the zone's name, what is
/// restricted there and how far the boundary is, plus a short alert tone. A
/// newer alert replaces it. It never blocks the map: only the little close
/// button takes touches, everything else passes straight through.
class GeofenceAlertBanner {
  GeofenceAlertBanner._();

  static const Duration autoDismiss = Duration(seconds: 8);
  static const String _key = 'geofence';

  /// Tests switch the tone off so no audio plugin is touched.
  @visibleForTesting
  static bool silent = false;

  /// Shows [alert], replacing any alert already up, and plays the tone
  /// ([playTone] false skips it).
  static void show(ArsbGeofenceAlert alert, {bool playTone = true}) {
    ArsbTopLayer.show(
      key: _key,
      priority: 0, // above coaching tips and nudges
      duration: autoDismiss,
      builder: (_) => GeofenceAlertCard(alert: alert, onClose: hide),
    );
    if (playTone && !silent) _alertTone(alert);
  }

  static void hide() => ArsbTopLayer.hide(_key);

  static bool get isShowing => ArsbTopLayer.isShowing(_key);

  /// The app's existing notification chime (no new asset), with a firmer
  /// haptic when the server grades the alert critical.
  static void _alertTone(ArsbGeofenceAlert alert) {
    try {
      configureArsbAudio(); // duck / mix, so the tone never cuts the navigation voice
      RidenSnackbar.playZoneSound();
      if (geofenceIsUrgent(alert)) HapticFeedback.heavyImpact();
    } catch (_) {}
  }
}

/// The card itself (public so it can be built directly in tests).
class GeofenceAlertCard extends StatelessWidget {
  const GeofenceAlertCard({super.key, required this.alert, required this.onClose});

  final ArsbGeofenceAlert alert;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = geofenceAccent(alert);
    final title = geofenceTitle(alert);
    final restriction = geofenceRestrictionLabel(alert.restriction);
    final distance = geofenceDistanceLabel(alert.distanceM);
    final primary = isDark ? Colors.white : AppColors.textDark;
    final secondary = isDark ? RidenColors.textSecondary : AppColors.textLight;

    return Stack(
      children: [
        // Everything but the close button lets touches fall through to the map.
        IgnorePointer(
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 44, 12),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xF2121212) : const Color(0xF2FFFFFF),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: accent.withValues(alpha: 0.55), width: 1.2),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.22),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.wrong_location_outlined, color: accent, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodyLarge(primary)
                            .copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [if (restriction.isNotEmpty) restriction, ?distance].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodySmall(secondary).copyWith(height: 1.3),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          top: 0,
          right: 0,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onClose,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(Icons.close_rounded, size: 18, color: secondary),
            ),
          ),
        ),
      ],
    );
  }
}

// ── wording (pure, unit-tested) ─────────────────────────────────────────────

/// What the banner is headed: the zone's name, else its restriction.
String geofenceTitle(ArsbGeofenceAlert alert) {
  if (alert.zoneName.isNotEmpty) return alert.zoneName;
  final fromRestriction = geofenceRestrictionLabel(alert.restriction);
  return fromRestriction.isEmpty ? 'Restricted zone' : fromRestriction;
}

/// A restriction code in plain words. The zone library's types
/// (`no_stopping`, `school`, `hospital`, `airport_tnc`, `construction`,
/// `custom_restricted`) read naturally; anything else is tidied rather than
/// shown raw.
String geofenceRestrictionLabel(String restriction) {
  final key = restriction.trim().toLowerCase();
  if (key.isEmpty) return '';
  switch (key) {
    case 'no_stopping':
      return 'No stopping';
    case 'school':
    case 'school_zone':
      return 'School zone — keep to the limit';
    case 'hospital':
      return 'Hospital emergency access';
    case 'airport_tnc':
      return 'Airport pickup zone';
    case 'construction':
      return 'Construction zone';
    case 'custom_restricted':
    case 'restricted':
      return 'Restricted area';
    case 'no_pickup':
      return 'No pickups here';
    case 'no_dropoff':
      return 'No drop-offs here';
  }
  final spaced = key.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
  if (spaced.isEmpty) return ''; // e.g. "_" or "--": nothing readable
  return spaced[0].toUpperCase() + spaced.substring(1);
}

/// "120 m to the boundary", "You're in the zone now", or null when the server
/// gave no distance.
String? geofenceDistanceLabel(double? meters) {
  if (meters == null) return null;
  if (meters < 5) return 'You\'re in the zone now';
  if (meters < 1000) return '${meters.round()} m to the boundary';
  return '${(meters / 1000).toStringAsFixed(1)} km to the boundary';
}

bool geofenceIsUrgent(ArsbGeofenceAlert alert) => alert.severity == 'critical';

/// Amber by default (it is a heads-up, not an emergency), cyan for `info`, and
/// the brand red only when the server says `critical`.
Color geofenceAccent(ArsbGeofenceAlert alert) => switch (alert.severity) {
      'critical' => RidenColors.brandRed,
      'info' => RidenColors.accentCyan,
      _ => const Color(0xFFF5A623),
    };
