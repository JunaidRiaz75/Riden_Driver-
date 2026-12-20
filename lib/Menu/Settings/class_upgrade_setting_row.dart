import 'package:flutter/material.dart';
import 'package:riden_driver_app/services/dispatch_preferences_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

/// Settings row: "Accept upgrade requests" (Phase J class-upgrade fallback).
///
/// Server-driven, nothing remembered on the phone:
/// - while `GET /drivers/me/dispatch-preferences` is loading, and whenever it
///   can't be read (404 on an API that predates it, any other error), there
///   is no row at all;
/// - when the server's fallback is off (`class_upgrade_fallback_enabled:
///   false`) the row shows the stored choice, disabled, with "Not active in
///   your city yet" — so drivers see what is coming without being able to
///   flip a switch that does nothing yet;
/// - otherwise the switch moves at once (optimistic), PUTs the choice, and
///   moves back with a snackbar if the server didn't store it.
class ClassUpgradeSettingRow extends StatefulWidget {
  const ClassUpgradeSettingRow({super.key, this.onSaveFailed});

  /// Shown when a change could not be saved. Defaults to an error snackbar.
  final void Function(String message)? onSaveFailed;

  static const String title = 'Accept upgrade requests';
  static const String subtitle =
      'Rides booked in a smaller class that your vehicle can serve. '
      'Your earnings are for the booked class.';
  static const String notActiveSubtitle = 'Not active in your city yet';

  @override
  State<ClassUpgradeSettingRow> createState() => _ClassUpgradeSettingRowState();
}

class _ClassUpgradeSettingRowState extends State<ClassUpgradeSettingRow> {
  DispatchPreferences? _prefs;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await DispatchPreferencesService.load();
    if (!mounted) return;
    setState(() => _prefs = prefs);
  }

  Future<void> _onChanged(bool accept) async {
    final before = _prefs;
    if (_busy || before == null) return;
    setState(() {
      _busy = true;
      _prefs = before.copyWith(acceptClassUpgrades: accept);
    });
    try {
      final saved = await DispatchPreferencesService.setAcceptClassUpgrades(accept);
      if (!mounted) return;
      if (saved != null) setState(() => _prefs = saved);
    } on DispatchPreferencesException catch (e) {
      if (!mounted) return;
      setState(() => _prefs = before);
      final report = widget.onSaveFailed ??
          (m) => RidenSnackbar.error(title: 'Couldn\'t update that', message: m);
      report(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = _prefs;
    if (prefs == null) return const SizedBox.shrink();
    final active = prefs.classUpgradeFallbackEnabled;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : Colors.black;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 12.h),
          child: Row(
            children: [
              Icon(Icons.upgrade_rounded,
                  color: active
                      ? RidenColors.primaryBlue
                      : RidenColors.primaryBlue.withValues(alpha: 0.45),
                  size: 24.sp),
              SizedBox(width: 16.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ClassUpgradeSettingRow.title,
                      style: AppTypography.bodyLarge(
                          active ? titleColor : titleColor.withValues(alpha: 0.5)),
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      active
                          ? ClassUpgradeSettingRow.subtitle
                          : ClassUpgradeSettingRow.notActiveSubtitle,
                      style: AppTypography.caption(
                          isDark ? RidenColors.textSecondary : AppColors.textLight),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: prefs.acceptClassUpgrades,
                activeTrackColor: RidenColors.primaryBlue,
                onChanged: (!active || _busy) ? null : _onChanged,
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 20.w),
          child: Divider(color: RidenColors.divider, height: 1),
        ),
      ],
    );
  }
}
