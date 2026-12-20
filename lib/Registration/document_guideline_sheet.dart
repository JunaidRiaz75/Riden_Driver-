import 'package:riden_driver_app/Menu/Document/close_sheet.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/widgets/riden_submit_button.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

class DocumentGuidelineSheet extends StatelessWidget {
  final String title;
  final String? description; // Add this
  final String? buttonText;
  final String? illustrationAsset;
  final VoidCallback onContinue;

  const DocumentGuidelineSheet({
    super.key,
    required this.title,
    this.description, // And this
    this.buttonText,
    this.illustrationAsset,
    required this.onContinue,
  });

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final imageScale = media.devicePixelRatio;
    final isRidenIllustration =
        illustrationAsset?.endsWith('RIDEN.png') == true;
    final illustrationOffset = isRidenIllustration ? -18.w : 0.0;
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: (media.size.height - media.viewInsets.bottom) * 0.9,
          // Tablets: the same phone-width column as the rest of the app.
          maxWidth: TabletLayout.sheetMaxWidth(context),
        ),
        child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: Container(
          key: const Key('doc-guideline-sheet-surface'),
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF100D30) : const Color(0xFFE7EFFC),
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(30.r),
              topRight: Radius.circular(30.r),
            ),
          ),
          child: CustomPaint(
            painter: ConicBorderPainter(
              radius: 30,
              onlyTop: true,
              lightMode: !dark,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RidenDragHandle(
                  key: const Key('doc-guideline-drag-handle'),
                  onDismiss: () => closeSheetRoute(context),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(24.w, 20.h, 24.w, 12.h),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            title,
                            textAlign: TextAlign.center,
                            style: AppTypography.h2(
                              dark ? Colors.white : Colors.black,
                            ),
                          ),
                        ),
                        SizedBox(height: 20.h),
                        // Document guidance card.
                        Container(
                          width: isRidenIllustration
                              ? double.infinity
                              : null,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20.r),
                            border: Border.all(
                              color: dark
                                  ? Colors.white.withValues(alpha: 0.1)
                                  : Colors.white.withValues(alpha: 0.4),
                            ),
                            color: dark
                                ? Colors.white.withValues(alpha: 0.05)
                                : Colors.white.withValues(alpha: 0.85),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(20.r),
                            child: Padding(
                              padding: EdgeInsets.all(20.r),
                              child: Column(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12.r),
                                    child: Transform.translate(
                                      offset: Offset(illustrationOffset, 0),
                                      child: Image.asset(
                                        illustrationAsset ??
                                            'assets/images/proof.png',
                                        width: double.infinity,
                                        height: 180.h,
                                        cacheWidth:
                                            (325.w * imageScale).round(),
                                        cacheHeight:
                                            (180.h * imageScale).round(),
                                        fit: BoxFit.contain,
                                        errorBuilder:
                                            (context, error, stackTrace) =>
                                                Container(
                                                  width: 325.w,
                                                  height: 180.h,
                                                  decoration: BoxDecoration(
                                                    color: Colors.white
                                                        .withValues(alpha: 0.05),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          12.r,
                                                        ),
                                                  ),
                                                  child: Icon(
                                                    Icons.person_outline,
                                                    size: 80.sp,
                                                    color: Colors.blue,
                                                  ),
                                                ),
                                      ),
                                    ),
                                  ),
                                  SizedBox(height: 20.h),
                                  Text(
                                    description ??
                                        'Please ensure your document is clear, well-lit, and all four corners are visible for a successful verification.',
                                    textAlign: TextAlign.center,
                                    style: AppTypography.bodyMedium(
                                      dark
                                          ? Colors.white.withValues(alpha: 0.7)
                                          : Colors.black54,
                                    ).copyWith(height: 1.5),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    24.w,
                    8.h,
                    24.w,
                    16.h + media.viewPadding.bottom,
                  ),
                  child: RidenSubmitButton(
                    text: buttonText ?? 'Continue',
                    onTap: onContinue,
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

