import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';

/// Hands the current leg's destination to the driver's own navigation app.
///
/// Every link is a universal https link, so nothing has to be declared in the
/// platform manifests and the phone opens the installed app (or the browser
/// version when it is not installed).
enum NavApp { googleMaps, appleMaps, waze }

class ExternalNav {
  ExternalNav._();

  static String label(NavApp a) => switch (a) {
    NavApp.googleMaps => 'Google Maps',
    NavApp.appleMaps => 'Apple Maps',
    NavApp.waze => 'Waze',
  };

  /// The navigation link for [app] to [lat],[lng], driving.
  static Uri urlFor(NavApp app, double lat, double lng) {
    final ll = '${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}';
    return switch (app) {
      NavApp.googleMaps => Uri.parse(
        'https://www.google.com/maps/dir/?api=1&destination=$ll'
        '&travelmode=driving&dir_action=navigate',
      ),
      NavApp.appleMaps => Uri.parse(
        'https://maps.apple.com/?daddr=$ll&dirflg=d',
      ),
      NavApp.waze => Uri.parse('https://waze.com/ul?ll=$ll&navigate=yes'),
    };
  }

  /// Apple Maps exists on iOS only.
  static List<NavApp> available({bool? ios}) {
    final onIos = ios ?? Platform.isIOS;
    return [NavApp.googleMaps, if (onIos) NavApp.appleMaps, NavApp.waze];
  }

  static Future<bool> open(NavApp app, double lat, double lng) async {
    try {
      return await launchUrl(
        urlFor(app, lat, lng),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      return false;
    }
  }

  /// A sheet listing the apps; picking one opens it on [lat],[lng].
  static Future<void> showSheet(
    BuildContext context, {
    required double lat,
    required double lng,
    required String targetLabel,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : AppColors.textDark;
    final sub = dark ? RidenColors.textSecondary : AppColors.textLight;
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: dark ? RidenColors.sheetBackground : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
      ),
      builder: (ctx) => TabletSheetWidth(
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20.w, 16.h, 20.w, 12.h),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Navigate to $targetLabel',
                  style: GoogleFonts.poppins(
                    color: fg,
                    fontSize: 17.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 4.h),
                Text(
                  'Opens your navigation app. Riden keeps sharing your location '
                  'while you drive.',
                  style: GoogleFonts.poppins(color: sub, fontSize: 12.sp),
                ),
                SizedBox(height: 12.h),
                for (final app in available())
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.navigation_rounded,
                      color: RidenColors.primaryBlue,
                    ),
                    title: Text(
                      label(app),
                      style: GoogleFonts.poppins(
                        color: fg,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    trailing: Icon(
                      Icons.open_in_new_rounded,
                      color: sub,
                      size: 20,
                    ),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      final ok = await open(app, lat, lng);
                      if (!ok) {
                        RidenSnackbar.warning(
                          title: "Couldn't open ${label(app)}",
                          message: 'Try another navigation app.',
                        );
                      }
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
