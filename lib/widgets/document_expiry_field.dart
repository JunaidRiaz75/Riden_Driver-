import 'package:flutter/material.dart';
import 'package:riden_driver_app/models/document_expiry_ask.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// The required "Expiry date" of a document upload: tap to pick (today up to
/// 20 years ahead). For a record check or abstract, the valid-until date.
class DocumentExpiryField extends StatelessWidget {
  const DocumentExpiryField({
    super.key,
    required this.value,
    required this.onChanged,
    this.recordCheck = false,
    this.enabled = true,
    this.now,
  });

  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  final bool recordCheck;
  final bool enabled;

  /// Tests pass a fixed clock.
  final DateTime? now;

  static String display(DateTime d) {
    const m = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${d.day} ${m[d.month - 1]} ${d.year}';
  }

  Future<void> _pick(BuildContext context) async {
    final today = now ?? DateTime.now();
    final first = DocumentExpiryAsk.firstDate(today);
    final last = DocumentExpiryAsk.lastDate(today);
    final current = value;
    final initial =
        (current == null || current.isBefore(first) || current.isAfter(last))
        ? first
        : current;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      helpText: recordCheck ? 'Valid until' : 'Expiry date',
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : Colors.black;
    final muted = dark ? Colors.white.withValues(alpha: 0.6) : Colors.black54;
    final missing = value == null;
    final accent = missing ? const Color(0xFFC77D0A) : RidenColors.primaryBlue;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Expiry date (printed on the document)',
          style: AppTypography.bodyMedium(
            fg,
          ).copyWith(fontWeight: FontWeight.w600),
        ),
        if (recordCheck) ...[
          SizedBox(height: 4.h),
          Text(
            'For a record check or abstract, enter the valid-until date.',
            key: const Key('doc-expiry-hint'),
            style: AppTypography.bodySmall(muted).copyWith(height: 1.35),
          ),
        ],
        SizedBox(height: 8.h),
        GestureDetector(
          key: const Key('doc-expiry-field'),
          onTap: enabled ? () => _pick(context) : null,
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
            decoration: BoxDecoration(
              color: dark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.white.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(14.r),
              border: Border.all(
                color: accent.withValues(alpha: missing ? 0.6 : 0.35),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.event_outlined, color: accent, size: 20),
                SizedBox(width: 10.w),
                Expanded(
                  child: Text(
                    missing ? 'Select the expiry date' : display(value!),
                    key: const Key('doc-expiry-value'),
                    style: AppTypography.bodyMedium(missing ? muted : fg),
                  ),
                ),
                Icon(Icons.chevron_right, color: accent, size: 20),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
