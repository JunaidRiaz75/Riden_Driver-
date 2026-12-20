import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/services/legal_service.dart';

class LegalSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;

  const LegalSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
  });

  @override
  State<LegalSheet> createState() => _LegalSheetState();
}

class _LegalSheetState extends State<LegalSheet> {
  static const String _fallbackBody =
      "By accessing or using this application (“App”), you agree to be bound by these Terms of Use. If you do not agree with these terms, you must not use the App.\n\n"
      "1. Service Description\n"
      "The App provides a platform that connects users seeking transportation services with independent drivers. The App does not itself provide transportation services and is not a transportation carrier. All rides are fulfilled by third-party drivers who operate independently.\n\n"
      "2. User Responsibilities\n"
      "Users agree to provide accurate information, behave respectfully toward drivers, and comply with all applicable laws and regulations while using the App. Any misuse of the platform may result in suspension or termination of access.\n\n"
      "3. Driver Responsibility\n"
      "Drivers are solely responsible for the transportation services they provide, including compliance with local laws, vehicle safety, licensing, and insurance requirements.\n\n"
      "4. Limitation of Liability\n"
      "To the maximum extent permitted by law, the App and its owners shall not be liable for any direct, indirect, incidental, or consequential damages arising from:\n"
      "• Use of the App\n"
      "• Delays, cancellations, or service interruptions\n"
      "• Conduct of drivers or other users\n"
      "All services are provided on an “as is” and “as available” basis.\n\n"
      "5. Availability of Service\n"
      "We do not guarantee uninterrupted or error-free operation of the App. Features and services may be modified, suspended, or discontinued at any time without prior notice.\n\n"
      "6. Payments & Pricing\n"
      "Fares are calculated based on distance, time, and other applicable factors. Prices may vary due to demand, traffic conditions, or other external factors. By confirming a ride, you agree to the displayed fare or fare estimate.\n\n"
      "7. Privacy\n"
      "Your use of the App is also governed by our Privacy Policy, which outlines how we collect, use, and protect your personal information.\n\n"
      "8. Changes to Terms\n"
      "We reserve the right to update or modify these Terms at any time. Continued use of the App following any changes constitutes acceptance of those changes.\n\n"
      "9. Contact\n"
      "For any questions regarding these Terms, please contact support through the App.";

  bool _isLoading = true;
  String? _title;
  String? _body;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final doc = await LegalService.getDocument(docType: 'privacy_policy');
    if (!mounted) return;
    setState(() {
      _title = doc?['title'] as String?;
      final body = doc?['body'] as String?;
      _body = (body != null && body.isNotEmpty) ? body : null;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 30,
          left: 0,
          right: 0,
          child: SafeArea(
            child: RidenTopBar(
              onBack: widget.onBackPressed,
            ),
          ),
        ),

        // Bottom Sheet
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.85 ,
            ),
            child: Container(
              decoration: BoxDecoration(
                color: context.sheetBackground,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(30.r),
                  topRight: Radius.circular(30.r),
                ),
              ),
              child: CustomPaint(
                painter: ConicBorderPainter(radius: 30, onlyTop: true, lightMode: !isDark),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RidenDragHandle(onDismiss: widget.onHomePressed),
                    SizedBox(height: 12.h),

                    // Header
                    Text(
                      _title?.isNotEmpty == true ? _title! : "Legal",
                      style: AppTypography.h2(isDark ? Colors.white : Colors.black),
                    ),
                    SizedBox(height: 20.h),

                    // Scrollable Content
                    Flexible(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 10.h),
                        child: GlassContainer(
                          radius: 24.r,
                          backgroundColor: RidenColors.containerGray.withValues(alpha: 0.4),
                          child: _isLoading
                              ? const Padding(
                                  padding: EdgeInsets.all(24),
                                  child: Center(child: CircularProgressIndicator()),
                                )
                              : SingleChildScrollView(
                                  padding: EdgeInsets.all(20.r),
                                  child: Text(
                                    _body ?? _fallbackBody,
                                    style: AppTypography.bodySmall(
                                      isDark ? Colors.white70 : Colors.black87,
                                    ).copyWith(height: 1.6),
                                  ),
                                ),
                        ),
                      ),
                    ),

                    // Fixed Bottom Section
                   /*  PersistentBottomSection(
                      onHomePressed: widget.onHomePressed,
                      onMenuPressed: widget.onMenuPressed,
                      onActionPressed: widget.onActionPressed,
                      isMenuActive: true,
                    ), */
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
