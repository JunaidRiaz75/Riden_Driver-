import 'package:flutter/material.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/Menu/Document/document_expiry.dart';
import 'package:riden_driver_app/models/onboarding_checklist.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// One onboarding card (Phase K Item 4): ✅ ⏳ ❌, then one row per slot —
/// the licence shows Front and Back in the same card — each with its
/// thumbnail, what's happening, and the button that fixes it.
class OnboardingDocumentCard extends StatelessWidget {
  const OnboardingDocumentCard({
    super.key,
    required this.card,
    required this.now,
    required this.onSlotAction,
    this.onThumbnailError,
    this.highlighted = false,
    this.loadThumbnails = true,
  });

  final OnboardingCard card;
  final DateTime now;
  final void Function(OnboardingItem item) onSlotAction;

  /// A thumbnail failed to load (its signed link expired → 403): the sheet
  /// re-reads the checklist for fresh links.
  final VoidCallback? onThumbnailError;

  /// Pointed at by a push: drawn with an accent border.
  final bool highlighted;

  /// False in tests (no network images).
  final bool loadThumbnails;

  static const _green = Color(0xFF1E9E63);
  static const _amber = Color(0xFFC77D0A);
  static const _red = Color(0xFFD64545);
  static const _grey = Color(0xFF6B7280);

  static String _fmt(DateTime d) {
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${m[d.month - 1]} ${d.year}';
  }

  static (String, Color) chipFor(DocState s) => switch (s) {
    DocState.approved => ('Approved', _green),
    DocState.inReview => ('In review', _amber),
    DocState.needsNewUpload => ('New upload needed', _red),
    DocState.notUploaded => ('Not uploaded', _grey),
  };

  /// The card's chip: "Not needed" when every slot is exempt.
  static (String, Color) cardChip(OnboardingCard card, DateTime now) =>
      card.exempt ? ('Not needed', _grey) : chipFor(card.state(now));

  /// What the slot's line says, and in which colour.
  static (String, Color)? statusLine(OnboardingItem i, DateTime now) {
    final chip = i.expiryChip(now);
    switch (i.state(now)) {
      case DocState.notUploaded:
        // Not needed for this driver: the note below says so instead.
        if (i.exempt) return null;
        return ('Not uploaded yet', _grey);
      case DocState.needsNewUpload:
        if (i.actionRequired || i.status == 'requested') {
          return (i.rejectionReason ?? 'A new copy of this document was requested.', _red);
        }
        if (i.isExpired(now)) {
          return (
            i.expiresAt != null ? 'Expired on ${_fmt(i.expiresAt!)}' : 'This document has expired',
            _red,
          );
        }
        return (i.rejectionReason ?? i.qcMessage ?? 'Please upload a new photo.', _red);
      case DocState.inReview:
        if (i.qcAdvisesRetake(now)) {
          return (i.qcMessage ?? QcIssue.fallbackMessage, _amber);
        }
        return ("We're reviewing it", _amber);
      case DocState.approved:
        if (chip != null && chip.tone != ExpiryTone.expired) {
          return ('${chip.label} — upload a new copy', chip.tone == ExpiryTone.critical ? const Color(0xFFE0701A) : _amber);
        }
        if (i.noExpiry) return (OnboardingItem.noExpiryText, _green);
        if (i.expiresAt != null) return ('Valid until ${_fmt(i.expiresAt!)}', _green);
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : AppColors.textDark;
    final state = card.state(now);
    final (chipText, chipColor) = cardChip(card, now);
    return AnimatedContainer(
      key: Key('onboarding-card-${card.groupKey}'),
      duration: const Duration(milliseconds: 250),
      margin: EdgeInsets.symmetric(vertical: 4.h),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18.r),
        border: Border.all(
          color: highlighted ? RidenColors.accentCyan : Colors.transparent,
          width: 1.5,
        ),
      ),
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Semantics(
                label: chipText,
                child: Text(card.exempt ? '➖' : docStateEmoji(state),
                    style: const TextStyle(fontSize: 18)),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(
                  card.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  // Not needed for this driver: the title fades with its slots.
                  style: AppTypography.bodyLarge(
                      card.exempt ? fg.withValues(alpha: 0.55) : fg),
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
                decoration: BoxDecoration(
                  color: chipColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Text(chipText, style: AppTypography.label(chipColor)),
              ),
            ],
          ),
          for (final slot in card.slots) ...[
            SizedBox(height: 12.h),
            _slotRow(context, slot, fg, dark),
          ],
        ],
      ),
    );
  }

  Widget _slotRow(BuildContext context, OnboardingItem slot, Color fg, bool dark) {
    final line = statusLine(slot, now);
    final action = slot.actionLabel(now);
    final muted = dark ? Colors.white54 : Colors.black54;
    final slotState = slot.state(now);
    // Exempt: faded, a "Not needed for you" note, no button (read-only).
    return Opacity(
      key: Key('onboarding-slot-${slot.key}'),
      opacity: slot.exempt ? 0.45 : 1,
      child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _thumbnail(slot, dark),
        SizedBox(width: 12.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (card.multiSlot)
                Row(
                  children: [
                    Text(docStateEmoji(slotState), style: const TextStyle(fontSize: 13)),
                    SizedBox(width: 6.w),
                    Text(
                      OnboardingCard.slotLabel(slot),
                      style: AppTypography.bodyMedium(fg).copyWith(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              if (line != null)
                Text(
                  line.$1,
                  key: Key('onboarding-slot-line-${slot.key}'),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.label(line.$2).copyWith(height: 1.3),
                ),
              if (slot.exempt)
                Text(
                  OnboardingItem.exemptNote,
                  key: Key('onboarding-slot-exempt-${slot.key}'),
                  style: AppTypography.label(muted),
                ),
              if (slotState == DocState.inReview && slot.submittedExpiry != null)
                Text(
                  'Expires ${_fmt(slot.submittedExpiry!)} (you entered)',
                  key: Key('onboarding-slot-entered-expiry-${slot.key}'),
                  style: AppTypography.label(muted),
                ),
              if (slot.uploaded && slot.missingSides.isNotEmpty)
                Text(
                  '${slot.missingSides.join(' and ')} missing — upload all sides again',
                  key: Key('onboarding-slot-missing-${slot.key}'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.label(_amber).copyWith(height: 1.3),
                )
              else if (slot.uploaded && slot.pages.length > 1)
                Text(
                  '${slot.pages.length} pages',
                  key: Key('onboarding-slot-pages-${slot.key}'),
                  style: AppTypography.label(muted),
                ),
              if (slot.shared)
                Text(
                  'shared — provided by another driver of this vehicle',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.label(muted),
                ),
            ],
          ),
        ),
        if (action != null) ...[
          SizedBox(width: 8.w),
          TextButton(
            key: Key('onboarding-slot-action-${slot.key}'),
            onPressed: () => onSlotAction(slot),
            style: TextButton.styleFrom(
              backgroundColor: RidenColors.primaryBlue.withValues(alpha: 0.14),
              foregroundColor: dark ? Colors.white : RidenColors.primaryBlue,
              padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 6.h),
              minimumSize: const Size(0, 34),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.r)),
            ),
            child: Text(action, style: AppTypography.label(dark ? Colors.white : RidenColors.primaryBlue)),
          ),
        ],
      ],
    ),
    );
  }

  Widget _thumbnail(OnboardingItem slot, bool dark) {
    final size = 52.0;
    final bg = dark ? Colors.white.withValues(alpha: 0.06) : Colors.black.withValues(alpha: 0.05);
    Widget icon(IconData i) => Icon(i, size: 22, color: dark ? Colors.white54 : Colors.black45);
    Widget child;
    if (!slot.uploaded) {
      child = icon(Icons.add_a_photo_outlined);
    } else if (slot.isPdf) {
      child = icon(Icons.picture_as_pdf_outlined);
    } else if (slot.thumbnailUrl != null && loadThumbnails) {
      child = Image.network(
        ApiConstants.fileUrl(slot.thumbnailUrl!),
        key: ValueKey(slot.thumbnailUrl),
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: 156,
        errorBuilder: (_, _, _) {
          // The signed link expired (403) or the file is gone.
          final cb = onThumbnailError;
          if (cb != null) WidgetsBinding.instance.addPostFrameCallback((_) => cb());
          return icon(Icons.image_outlined);
        },
      );
    } else {
      child = icon(Icons.image_outlined);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(10.r),
      child: Container(
        key: Key('onboarding-thumb-${slot.key}'),
        width: size,
        height: size,
        color: bg,
        alignment: Alignment.center,
        child: child,
      ),
    );
  }
}
