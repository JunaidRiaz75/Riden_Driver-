import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/models/route_change_event.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// The banner at the top of the ride screen when the rider changes the
/// route: "Rider added a stop" / "Rider removed a stop" / "New destination",
/// with one calm line under it. Navigation has already been updated by the
/// time it shows; it closes itself after a few seconds.
class RouteChangeBanner extends StatelessWidget {
  const RouteChangeBanner({
    super.key,
    required this.announcement,
    this.onClose,
  });

  final RouteChangeAnnouncement announcement;
  final VoidCallback? onClose;

  static const Color _accent = Color(0xFF12C5ED);

  IconData get _icon => switch (announcement.kind) {
    RouteChangeKind.stopAdded => Icons.add_location_alt_rounded,
    RouteChangeKind.stopRemoved => Icons.wrong_location_rounded,
    RouteChangeKind.destinationChanged => Icons.flag_rounded,
    RouteChangeKind.other => Icons.alt_route_rounded,
  };

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: '${announcement.headline}. ${announcement.detail}',
      child: Material(
        key: const Key('route-change-banner'),
        color: Colors.transparent,
        child: Container(
          margin: EdgeInsets.only(top: 8.h),
          padding: EdgeInsets.fromLTRB(14.w, 12.h, 6.w, 12.h),
          decoration: BoxDecoration(
            // Two shades of the night blue, like the app's other cards.
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF231E5C), Color(0xFF100D30)],
            ),
            borderRadius: BorderRadius.circular(18.r),
            border: Border.all(
              color: _accent.withValues(alpha: 0.7),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(color: _accent.withValues(alpha: 0.25), blurRadius: 18),
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 8,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 38.r,
                height: 38.r,
                decoration: BoxDecoration(
                  color: _accent.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(_icon, color: _accent, size: 22),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      announcement.headline,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (announcement.detail.isNotEmpty)
                      Text(
                        announcement.detail,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          color: Colors.white.withValues(alpha: 0.8),
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                  ],
                ),
              ),
              if (onClose != null)
                IconButton(
                  key: const Key('route-change-banner-close'),
                  onPressed: onClose,
                  icon: Icon(
                    Icons.close_rounded,
                    color: Colors.white.withValues(alpha: 0.7),
                    size: 20,
                  ),
                  tooltip: 'Close',
                ),
            ],
          ),
        ),
      ),
    );
  }
}
