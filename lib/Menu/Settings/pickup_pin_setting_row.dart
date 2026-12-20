import 'package:flutter/material.dart';
import 'package:riden_driver_app/services/pickup_pin_preference_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

/// Settings row: "Ask riders for a pickup PIN".
///
/// Server-driven, nothing remembered on the phone:
/// - while `GET /drivers/me/pickup-pin` is loading, and whenever it can't be
///   read (404 on an API that predates it, any other error), there is no row;
/// - otherwise the switch moves at once (optimistic), PUTs `{enabled}`, and
///   moves back with a snackbar if the server didn't store it.
/// The choice applies to rides assigned from now on, never one in progress.
class PickupPinSettingRow extends StatefulWidget {
  const PickupPinSettingRow({super.key, this.onSaveFailed});

  /// Shown when a change could not be saved. Defaults to an error snackbar.
  final void Function(String message)? onSaveFailed;

  static const String title = 'Ask riders for a pickup PIN';
  static const String subtitle =
      'Riders read you a 4-digit code before you start the trip.';

  @override
  State<PickupPinSettingRow> createState() => _PickupPinSettingRowState();
}

class _PickupPinSettingRowState extends State<PickupPinSettingRow> {
  bool? _enabled;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final enabled = await PickupPinPreferenceService.load();
    if (!mounted) return;
    setState(() => _enabled = enabled);
  }

  Future<void> _onChanged(bool on) async {
    final before = _enabled;
    if (_busy || before == null) return;
    setState(() {
      _busy = true;
      _enabled = on;
    });
    try {
      final saved = await PickupPinPreferenceService.set(on);
      if (!mounted) return;
      setState(() => _enabled = saved);
    } on PickupPinPreferenceException catch (e) {
      if (!mounted) return;
      setState(() => _enabled = before);
      final report = widget.onSaveFailed ??
          (m) => RidenSnackbar.error(title: 'Couldn\'t update that', message: m);
      report(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _enabled;
    if (enabled == null) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 12.h),
          child: Row(
            children: [
              Icon(Icons.pin_outlined,
                  color: RidenColors.primaryBlue, size: 24.sp),
              SizedBox(width: 16.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      PickupPinSettingRow.title,
                      style: AppTypography.bodyLarge(
                          isDark ? Colors.white : Colors.black),
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      PickupPinSettingRow.subtitle,
                      style: AppTypography.caption(
                          isDark ? RidenColors.textSecondary : AppColors.textLight),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: enabled,
                activeTrackColor: RidenColors.primaryBlue,
                onChanged: _busy ? null : _onChanged,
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
