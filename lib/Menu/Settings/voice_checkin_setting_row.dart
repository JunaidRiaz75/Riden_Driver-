import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/services/arsb_voice_consent_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/voice_consent_sheet.dart';

/// Settings row: "Voice safety check-ins" on/off.
///
/// Turning it ON opens the consent sheet (the explanation the driver must see
/// before opting in); turning it OFF is immediate. Either way the server's
/// record is what changes — the switch only moves once it has been stored.
class VoiceCheckinSettingRow extends StatefulWidget {
  const VoiceCheckinSettingRow({super.key});

  @override
  State<VoiceCheckinSettingRow> createState() => _VoiceCheckinSettingRowState();
}

class _VoiceCheckinSettingRowState extends State<VoiceCheckinSettingRow> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Show what the server holds, not what this phone last remembered.
    unawaited(ArsbVoiceConsentService.I.refresh());
  }

  Future<void> _onChanged(bool on) async {
    if (_busy) return;
    if (on) {
      await VoiceConsentSheet.show(fromSettings: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await ArsbVoiceConsentService.I.setConsent(false);
      RidenSnackbar.success(
        title: 'Voice check-ins are off',
        message: 'Riden will no longer ask you to answer by voice.',
        playFeedback: false,
      );
    } on VoiceConsentException catch (e) {
      RidenSnackbar.error(title: 'Couldn\'t update that', message: e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 12.h),
          child: Row(
            children: [
              Icon(Icons.record_voice_over_outlined,
                  color: RidenColors.primaryBlue, size: 24.sp),
              SizedBox(width: 16.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Voice safety check-ins',
                      style: AppTypography.bodyLarge(isDark ? Colors.white : Colors.black),
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      'Riden may ask you to say a short word during a ride.',
                      style: AppTypography.caption(
                          isDark ? RidenColors.textSecondary : AppColors.textLight),
                    ),
                  ],
                ),
              ),
              Obx(() {
                final consent = ArsbVoiceConsentService.I.current.value;
                return Switch.adaptive(
                  value: consent?.given == true,
                  activeTrackColor: RidenColors.primaryBlue,
                  onChanged: _busy ? null : _onChanged,
                );
              }),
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
