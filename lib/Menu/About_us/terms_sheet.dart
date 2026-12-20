import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/services/terms_service.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

class TermsSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;

  const TermsSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
  });

  @override
  State<TermsSheet> createState() => _TermsSheetState();
}

class _TermsSheetState extends State<TermsSheet> {
  String? _termsBody;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    TermsService.getStatus().then((status) {
      if (!mounted) return;
      setState(() {
        _termsBody = status?['terms_body'] as String?;
        _loading = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 30,
          left: 0,
          right: 0,
          child: SafeArea(child: RidenTopBar(onBack: widget.onBackPressed)),
        ),

        // Bottom Sheet
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.85,
              // Tablets: the same phone-width column as the rest of the app.
              maxWidth: TabletLayout.sheetMaxWidth(context),
            ),
            child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: Container(
              decoration: BoxDecoration(
                color: context.sheetBackground,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(30.r),
                  topRight: Radius.circular(30.r),
                ),
              ),
              child: CustomPaint(
                painter: ConicBorderPainter(
                  radius: 30,
                  onlyTop: true,
                  lightMode: Theme.of(context).brightness != Brightness.dark,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Was a decorative-only bar — this sheet's 3 siblings
                    // (About Us/FAQ/Legal) already use the real, dismissible
                    // handle; this one just never got wired up to match.
                    RidenDragHandle(onDismiss: widget.onHomePressed),
                    SizedBox(height: 12.h),

                    // Header
                    Text(
                      "Terms & Condition",
                      style: AppTypography.h2(
                        Theme.of(context).brightness == Brightness.dark
                            ? Colors.white
                            : Colors.black,
                      ),
                    ),
                    SizedBox(height: 20.h),

                    // Scrollable Content
                    Flexible(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 20.w,
                          vertical: 10.h,
                        ),
                        child: GlassContainer(
                          radius: 24.r,
                          backgroundColor: RidenColors.containerGray.withValues(
                            alpha: 0.4,
                          ),
                          child: _loading
                              ? Padding(
                                  padding: EdgeInsets.all(40.r),
                                  child: const Center(
                                    child: CircularProgressIndicator(),
                                  ),
                                )
                              : SingleChildScrollView(
                                  padding: EdgeInsets.all(20.r),
                                  child: Text(
                                    (_termsBody != null &&
                                            _termsBody!.isNotEmpty)
                                        ? _termsBody!
                                        : "Terms & Conditions haven't been published yet. Please check back later.",
                                    style: AppTypography.bodySmall(
                                      Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? Colors.white70
                                          : Colors.black87,
                                    ).copyWith(height: 1.6),
                                  ),
                                ),
                        ),
                      ),
                    ),

                    // Fixed Bottom Section
                    /* PersistentBottomSection(
                      onHomePressed: onHomePressed,
                      onMenuPressed: onMenuPressed,
                      onActionPressed: onActionPressed,
                      isMenuActive: true,
                    ), */
                  ],
                ),
              ),
            )),
          ),
        ),
      ],
    );
  }
}
