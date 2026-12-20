import 'dart:io';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_submit_button.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

class DocumentConfirmationSheet extends StatelessWidget {
  final File image;
  final String? title;
  final String? submitText;
  final String? retakeText;
  final VoidCallback onRetake;
  final VoidCallback onSubmit;
  final bool isLoading;

  /// Submit is held (greyed, no spinner of its own) while the check panel
  /// under the photo shows its own loader.
  final bool submitDisabled;

  /// Shown under the photo: the instant quality check (Phase K Item 4).
  final Widget? checkPanel;
  final VoidCallback? onDismiss;

  const DocumentConfirmationSheet({
    super.key,
    required this.image,
    this.title,
    this.submitText,
    this.retakeText,
    required this.onRetake,
    required this.onSubmit,
    this.isLoading = false,
    this.submitDisabled = false,
    this.checkPanel,
    this.onDismiss,
  });

  String _getNoteText(String title) {
    if (title.toLowerCase().contains('profile')) {
      return 'Please ensure your face is clearly visible, centered, and well-lit. Avoid wearing hats, sunglasses, or masks for accurate identity verification.';
    } else if (title.toLowerCase().contains('licence') || title.toLowerCase().contains('license')) {
      return 'Make sure all details on your driver\'s licence are legible. Ensure the photo and text are sharp and captured without any glare or shadows.';
    } else if (title.toLowerCase().contains('insurance') || title.toLowerCase().contains('registration')) {
      return 'Verify that the policy number, vehicle details, and expiry dates are fully visible and readable. The document should be flat and well-lit.';
    } else if (title.toLowerCase().contains('inspection')) {
      return 'Ensure the inspection report pass status and vehicle identification are clearly visible. All important text must be sharp and legible.';
    } else if (title.toLowerCase().contains('eligibility')) {
      return 'Make sure your proof of eligibility document is clear and readable. All text should be sharp, and the document must be fully within the frame.';
    } else {
      return 'Please ensure the document content is clear, readable, and captured in a well-lit environment. All four corners should be visible if possible.';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
          // Tablets: the same phone-width column as the rest of the app.
          maxWidth: TabletLayout.sheetMaxWidth(context),
        ),
        child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: Container(
          decoration: BoxDecoration(
            color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF100D30) : const Color(0xFFE7EFFC),
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(30.r),
              topRight: Radius.circular(30.r),
            ),
          ),
          child: CustomPaint(
            painter: ConicBorderPainter(radius: 30, onlyTop: true, lightMode: Theme.of(context).brightness != Brightness.dark),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RidenDragHandle(
                  key: const Key('document-confirmation-drag-handle'),
                  onDismiss: onDismiss,
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 20.h),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            title ?? 'Want to use this Photo?',
                            textAlign: TextAlign.center,
                            style: AppTypography.h1(
                              Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
                            ),
                          ),
                        ),
                        SizedBox(height: 20.h),
                        // Glassy Card with Preview
                        Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20.r),
                            border: Border.all(color: Theme.of(context).brightness == Brightness.dark ? Colors.white.withValues(alpha: 0.1) : Colors.white.withValues(alpha: 0.4)),
                            color: Theme.of(context).brightness == Brightness.dark ? Colors.white.withValues(alpha: 0.05) : Colors.white.withValues(alpha: 0.85),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(20.r),
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                              child: Padding(
                                padding: EdgeInsets.all(20.r),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // Photo Preview
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(12.r),
                                      child: Image.file(
                                        image,
                                        height: 250.h,
                                        width: double.infinity,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                    if (checkPanel != null) ...[
                                      SizedBox(height: 16.h),
                                      checkPanel!,
                                    ],
                                    SizedBox(height: 20.h),
                                    Text(
                                      'Note:',
                                      style: AppTypography.bodyLarge(
                                        Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
                                      ),
                                    ),
                                    SizedBox(height: 8.h),
                                    Text(
                                      _getNoteText(title ?? ''),
                                      style: AppTypography.bodySmall(
                                        Theme.of(context).brightness == Brightness.dark
                                            ? Colors.white.withValues(alpha: 0.6)
                                            : Colors.black54,
                                      ).copyWith(height: 1.4),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: 24.h),
                        // Buttons
                        RidenSubmitButton(
                          text: retakeText ?? 'Retake',
                          onTap: onRetake,
                        ),
                        SizedBox(height: 12.h),
                        RidenSubmitButton(
                          text: submitText ?? 'Submit',
                          onTap: onSubmit,
                          isLoading: isLoading,
                          isDisabled: submitDisabled,
                        ),
                        SizedBox(height: 20.h),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        )),
      ),
    );
  }
}

