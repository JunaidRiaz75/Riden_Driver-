import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:riden_driver_app/controllers/place_nav_controller.dart';
import 'package:riden_driver_app/services/external_nav.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';

/// Why "Navigate here" did not start, in the driver's words.
String? placeNavRefusal(PlaceNavStart r) => switch (r) {
  PlaceNavStart.started => null,
  PlaceNavStart.blockedByRide =>
    'You have a ride in progress — finish it first.',
  PlaceNavStart.noLocation =>
    'Waiting for your location. Turn on location and try again.',
};

/// The "Navigate here" sheet for a place picked on the demand map: its name,
/// a detail line (zone, demand level, distance), in-app navigation, and the
/// driver's own maps app as a secondary choice.
///
/// Resolves to true when in-app navigation started.
Future<bool> showNavigateHereSheet(
  BuildContext context, {
  required PlaceNavTarget target,
  required Future<PlaceNavStart> Function() onNavigate,
  String? details,
  Color? accent,
}) async {
  final started = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => TabletSheetWidth(
      child: _NavigateHereSheet(
        target: target,
        details: details,
        accent: accent,
        onNavigate: onNavigate,
      ),
    ),
  );
  return started == true;
}

class _NavigateHereSheet extends StatefulWidget {
  const _NavigateHereSheet({
    required this.target,
    required this.onNavigate,
    this.details,
    this.accent,
  });

  final PlaceNavTarget target;
  final String? details;
  final Color? accent;
  final Future<PlaceNavStart> Function() onNavigate;

  @override
  State<_NavigateHereSheet> createState() => _NavigateHereSheetState();
}

class _NavigateHereSheetState extends State<_NavigateHereSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _go() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await widget.onNavigate();
    if (!mounted) return;
    final why = placeNavRefusal(r);
    if (why == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _error = why;
    });
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : AppColors.textDark;
    final sub = dark ? RidenColors.textSecondary : AppColors.textLight;
    final t = widget.target;
    return Container(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF1C1C1E) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: dark ? Colors.white24 : Colors.black12,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              Row(
                children: [
                  Icon(
                    Icons.place_rounded,
                    color: widget.accent ?? RidenColors.primaryBlue,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      t.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        color: fg,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              if (t.subtitle != null &&
                  t.subtitle!.isNotEmpty &&
                  t.subtitle != t.name) ...[
                const SizedBox(height: 4),
                Text(
                  t.subtitle!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(color: sub, fontSize: 12),
                ),
              ],
              if (widget.details != null) ...[
                const SizedBox(height: 6),
                Text(
                  widget.details!,
                  key: const Key('navigate-here-details'),
                  style: GoogleFonts.poppins(
                    color: sub,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  key: const Key('navigate-here-error'),
                  style: GoogleFonts.poppins(
                    color: RidenColors.brandRed,
                    fontSize: 13,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  key: const Key('navigate-here'),
                  onPressed: _busy ? null : _go,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: RidenColors.primaryBlue,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 0,
                  ),
                  icon: const Icon(Icons.navigation_rounded, size: 18),
                  label: Text(
                    'Navigate here',
                    style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: TextButton.icon(
                  key: const Key('navigate-external'),
                  onPressed: () => ExternalNav.showSheet(
                    context,
                    lat: t.lat,
                    lng: t.lng,
                    targetLabel: t.name,
                  ),
                  icon: Icon(Icons.open_in_new_rounded, color: sub, size: 18),
                  label: Text(
                    Theme.of(context).platform == TargetPlatform.iOS
                        ? 'Open in Google Maps / Apple Maps'
                        : 'Open in Google Maps',
                    style: GoogleFonts.poppins(
                      color: sub,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
