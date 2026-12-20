import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/services/terms_service.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/riden_submit_button.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

class LegalTermsSheet extends StatefulWidget {
  final VoidCallback onAccept;
  final VoidCallback? onBack;

  const LegalTermsSheet({super.key, required this.onAccept, this.onBack});

  @override
  State<LegalTermsSheet> createState() => _LegalTermsSheetState();
}

class _LegalTermsSheetState extends State<LegalTermsSheet> {
  bool _isAccepted = false;
  bool _isSubmitting = false;
  bool _loading = true;
  String? _termsBody;

  @override
  void initState() {
    super.initState();
    _loadTerms();
  }

  Future<void> _loadTerms() async {
    final status = await TermsService.getStatus();
    if (!mounted) return;
    setState(() {
      _termsBody = status?['terms_body'] as String?;
      _loading = false;
    });
  }

  Future<void> _submit() async {
    setState(() => _isSubmitting = true);
    final ok = await TermsService.accept();
    if (!mounted) return;
    setState(() => _isSubmitting = false);
    if (ok) {
      widget.onAccept();
    } else {
      RidenSnackbar.error(
          title: 'Error', message: 'Could not save your acceptance. Please try again.');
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
                  key: const Key('legal-terms-drag-handle'),
                  onDismiss: widget.onBack,
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 20.h),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Header with Back Button
                        Row(
                          children: [
                            if (widget.onBack != null)
                              GestureDetector(
                                onTap: widget.onBack,
                                child: Container(
                                  padding: EdgeInsets.all(8.r),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.05),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(Icons.arrow_back_ios_new,
                                      color: Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black, size: 16.sp),
                                ),
                              ),
                            Expanded(
                              child: Center(
                                child: Padding(
                                  padding: EdgeInsets.only(
                                      right: widget.onBack != null ? 32.w : 0),
                                  child: Text(
                                    "Legal Terms",
                                    style: AppTypography.h2(
                                        Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 20.h),

                        // Scrollable Content
                        Container(
                          constraints: BoxConstraints(
                            maxHeight: MediaQuery.of(context).size.height * 0.4,
                          ),
                          padding: EdgeInsets.all(20.r),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(24.r),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                          ),
                          child: _loading
                              ? const Center(child: CircularProgressIndicator())
                              : SingleChildScrollView(
                                  child: Text(
                                    (_termsBody != null && _termsBody!.isNotEmpty)
                                        ? _termsBody!
                                        : "Terms & Conditions haven't been published yet. Please check back later.",
                                    style: AppTypography.bodySmall(
                                            Theme.of(context).brightness == Brightness.dark ? Colors.white70 : Colors.black87)
                                        .copyWith(height: 1.6),
                                  ),
                                ),
                        ),
                        SizedBox(height: 20.h),

                        // Checkbox Section
                        GestureDetector(
                          onTap: () => setState(() => _isAccepted = !_isAccepted),
                          child: Row(
                            children: [
                              Container(
                                width: 24.w,
                                height: 24.w,
                                decoration: BoxDecoration(
                                  color: _isAccepted
                                      ? const Color(0xFF4A54E5)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(6.r),
                                  border: Border.all(
                                    color: _isAccepted
                                        ? const Color(0xFF4A54E5)
                                        : Colors.white38,
                                    width: 2,
                                  ),
                                ),
                                child: _isAccepted
                                    ? Icon(Icons.check, color: Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black, size: 16.sp)
                                    : null,
                              ),
                              SizedBox(width: 12.w),
                              Expanded(
                                child: Text(
                                  "I have read and agree to the Terms & Conditions",
                                  style: AppTypography.bodyMedium(
                                      Theme.of(context).brightness == Brightness.dark ? Colors.white.withValues(alpha: 0.8) : Colors.black87),
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: 24.h),

                        // Submit Button
                        RidenSubmitButton(
                          text: "Accept & Continue",
                          onTap: _submit,
                          isLoading: _isSubmitting,
                          isDisabled: !_isAccepted,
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



