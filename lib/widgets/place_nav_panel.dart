import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:riden_driver_app/controllers/place_nav_controller.dart';
import 'package:riden_driver_app/services/external_nav.dart';
import 'package:riden_driver_app/theme/app_colors.dart';

/// "1.2 km" / "350 m".
String formatNavDistance(double m) {
  if (m < 1000) return '${(m / 10).round() * 10} m';
  return '${(m / 1000).toStringAsFixed(m < 10000 ? 1 : 0)} km';
}

/// "4 min" / "1 h 5 min".
String formatNavEta(int s) {
  final min = (s / 60).ceil().clamp(1, 100000);
  if (min < 60) return '$min min';
  final h = min ~/ 60;
  final rest = min % 60;
  return rest == 0 ? '$h h' : '$h h $rest min';
}

/// On the idle home map: navigation to a demand-map place (where it is, how
/// far, End), then a short "You've arrived". Shows [fallback] otherwise.
class PlaceNavPanel extends StatelessWidget {
  const PlaceNavPanel({super.key, this.fallback = const SizedBox.shrink()});

  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<PlaceNavController>()) return fallback;
    final nav = Get.find<PlaceNavController>();
    return Obx(() {
      final t = nav.target.value;
      if (t != null) return _active(context, nav, t);
      final done = nav.arrived.value;
      if (done != null) return _arrived(context, nav, done);
      return fallback;
    });
  }

  BoxDecoration _box(bool dark) => BoxDecoration(
    color: dark ? RidenColors.sheetBackground : Colors.white,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(
      color: dark ? RidenColors.glassBorder : AppColors.lightBorder,
    ),
    boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 10)],
  );

  Widget _active(
    BuildContext context,
    PlaceNavController nav,
    PlaceNavTarget t,
  ) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : AppColors.textDark;
    final sub = dark ? RidenColors.textSecondary : AppColors.textLight;
    final m = nav.remainingM.value;
    final eta = nav.etaSec.value;
    final String detail;
    if (m == null) {
      detail = 'Finding route…';
    } else if (nav.hasRoute.value) {
      detail = [
        formatNavDistance(m),
        if (eta != null) formatNavEta(eta),
      ].join(' · ');
    } else if (nav.routeLoading.value) {
      detail = '${formatNavDistance(m)} away · finding route…';
    } else {
      detail = '${formatNavDistance(m)} away (straight line)';
    }
    return Semantics(
      container: true,
      label: 'Navigating to ${t.name}',
      child: Container(
        key: const Key('place-nav-panel'),
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: _box(dark),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: RidenColors.primaryBlue.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.navigation_rounded,
                color: RidenColors.primaryBlue,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    t.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      color: fg,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    key: const Key('place-nav-detail'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(color: sub, fontSize: 12),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Open in another app',
              onPressed: () => ExternalNav.showSheet(
                context,
                lat: t.lat,
                lng: t.lng,
                targetLabel: t.name,
              ),
              icon: Icon(Icons.open_in_new_rounded, color: sub, size: 20),
            ),
            TextButton(
              key: const Key('place-nav-end'),
              onPressed: () => nav.end(PlaceNavEnd.user),
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: RidenColors.brandRed,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                'End',
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _arrived(
    BuildContext context,
    PlaceNavController nav,
    PlaceNavTarget t,
  ) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : AppColors.textDark;
    return GestureDetector(
      onTap: nav.dismissArrived,
      child: Container(
        key: const Key('place-nav-arrived'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: _box(dark),
        child: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: RidenColors.successGreen,
              size: 24,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                "You've arrived · ${t.name}",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  color: fg,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
