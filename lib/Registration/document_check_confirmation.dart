import 'dart:io';

import 'package:flutter/material.dart';
import 'package:riden_driver_app/Registration/document_confirmation_sheet.dart';
import 'package:riden_driver_app/models/onboarding_checklist.dart';
import 'package:riden_driver_app/services/document_check_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// "Want to use this photo?" with the instant quality check (Phase K Item 4).
///
/// As soon as the sheet opens the photo goes to POST /drivers/documents/check.
/// A retake verdict shows docqc's specific message with **Retake** first and
/// **Upload anyway** second — the check is advice, never a gate. Submitting
/// hands back the `qc_token` for these bytes (null when nothing was checked)
/// so the upload stores the result at once.
class DocumentCheckConfirmation extends StatefulWidget {
  const DocumentCheckConfirmation({
    super.key,
    required this.image,
    required this.documentType,
    required this.onRetake,
    required this.onSubmit,
    this.isLoading = false,
    this.runCheck = true,
    this.controller,
  });

  final File image;

  /// The checklist key the photo is for.
  final String documentType;
  final VoidCallback onRetake;
  final void Function(String? qcToken) onSubmit;
  final bool isLoading;

  /// False skips the check (nothing to check against).
  final bool runCheck;

  /// Tests pass their own.
  final DocumentCheckController? controller;

  @override
  State<DocumentCheckConfirmation> createState() =>
      _DocumentCheckConfirmationState();
}

class _DocumentCheckConfirmationState extends State<DocumentCheckConfirmation> {
  late final DocumentCheckController _check =
      widget.controller ?? DocumentCheckController(documentType: widget.documentType);

  @override
  void initState() {
    super.initState();
    if (widget.runCheck) _start();
  }

  Future<void> _start() async {
    try {
      final bytes = await widget.image.readAsBytes();
      if (!mounted) return;
      await _check.run(bytes);
    } catch (_) {
      // Unreadable file: the upload reports it.
    }
  }

  @override
  void dispose() {
    if (widget.controller == null) _check.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _check,
      // Submit waits for the check: tapping it mid-check would upload
      // before the advice (and qcToken) is ready.
      builder: (context, _) => DocumentConfirmationSheet(
        image: widget.image,
        title: 'Want to use this Photo?',
        retakeText: 'Retake',
        submitText: _check.advisesRetake ? 'Upload anyway' : 'Submit',
        isLoading: widget.isLoading,
        submitDisabled: _check.checking,
        onRetake: widget.onRetake,
        onSubmit: () => widget.onSubmit(_check.qcToken),
        onDismiss: () => Navigator.of(context).maybePop(),
        checkPanel: DocumentCheckPanel(
          phase: _check.phase,
          result: _check.result,
        ),
      ),
    );
  }
}

/// The check's state under the photo: checking, the retake advice, or a
/// short "looks clear". Nothing when nothing was checked.
///
/// The advice lists docqc's quality messages first, then what the
/// assistant's read found (`ai.problems`, same style). Without an `ai` key
/// (older servers, read switched off) it is exactly the quality advice.
class DocumentCheckPanel extends StatelessWidget {
  const DocumentCheckPanel({super.key, required this.phase, this.result});

  final DocumentCheckPhase phase;
  final DocumentCheckResult? result;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : Colors.black;
    final muted = dark ? Colors.white.withValues(alpha: 0.6) : Colors.black54;
    if (phase == DocumentCheckPhase.checking) {
      return Row(
        key: const Key('doc-check-checking'),
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2, color: muted),
          ),
          SizedBox(width: 10.w),
          Text('Checking your photo…', style: AppTypography.bodySmall(muted)),
        ],
      );
    }
    final r = result;
    if (r == null) return const SizedBox.shrink();
    if (r.advisesRetake) {
      final quality = r.qualityAdvisesRetake;
      const amber = Color(0xFFC77D0A);
      return Container(
        key: const Key('doc-check-advice'),
        width: double.infinity,
        padding: EdgeInsets.all(12.r),
        decoration: BoxDecoration(
          color: amber.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12.r),
          border: Border.all(color: amber.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.info_outline, color: amber, size: 18),
                SizedBox(width: 8.w),
                Expanded(
                  child: Text(
                    quality
                        ? 'This photo may be hard to review'
                        : 'Please check this document',
                    style: AppTypography.bodyMedium(fg)
                        .copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            SizedBox(height: 6.h),
            if (quality)
              for (final m in r.messages)
                Padding(
                  padding: EdgeInsets.only(top: 2.h),
                  child: Text(m, style: AppTypography.bodySmall(fg).copyWith(height: 1.35)),
                ),
            for (final (i, p) in r.ai.problems.indexed)
              Padding(
                key: Key('doc-check-ai-problem-$i'),
                padding: EdgeInsets.only(top: 2.h),
                child: Text(p.message, style: AppTypography.bodySmall(fg).copyWith(height: 1.35)),
              ),
            SizedBox(height: 6.h),
            Text(
              "A retake usually gets approved faster. You can still upload this one and we'll take a look.",
              style: AppTypography.bodySmall(muted).copyWith(height: 1.35),
            ),
          ],
        ),
      );
    }
    if (!r.checked) return const SizedBox.shrink();
    return Row(
      key: const Key('doc-check-passed'),
      children: [
        const Icon(Icons.check_circle, color: RidenColors.successGreen, size: 18),
        SizedBox(width: 8.w),
        Expanded(
          child: Text('Photo looks clear', style: AppTypography.bodySmall(fg)),
        ),
      ],
    );
  }
}
