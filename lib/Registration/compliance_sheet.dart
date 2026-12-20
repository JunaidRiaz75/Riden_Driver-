import 'dart:ui';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/riden_submit_button.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/services/country_service.dart';
import 'package:riden_driver_app/utils/driver_requirements.dart';
import 'package:riden_driver_app/widgets/vehicle_display_card.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

class ComplianceSheet extends StatelessWidget {
  final VoidCallback onContinue;
  final VoidCallback? onDismiss;

  const ComplianceSheet({
    super.key,
    required this.onContinue,
    this.onDismiss,
  });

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
            color: Theme.of(Get.context!).brightness == Brightness.dark ? const Color(0xFF100D30) : const Color(0xFFE7EFFC),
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
                  key: const Key('compliance-drag-handle'),
                  onDismiss: onDismiss,
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 20.h),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Compliance Criteria',
                          style: AppTypography.h2(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black),
                        ),
                        SizedBox(height: 20.h),
                        // Glassy Card
                        Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20.r),
                            border: Border.all(color: Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white.withValues(alpha: 0.1) : Colors.white.withValues(alpha: 0.4)),
                            color: Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white.withValues(alpha: 0.05) : Colors.white.withValues(alpha: 0.85),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(20.r),
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                              child: Padding(
                                padding: EdgeInsets.all(20.r),
                                child: Column(
                                  children: [
                                    // Requirement illustration — the Riden
                                    // front-view sedan silhouette (the old
                                    // stock BMW photo read as "your car").
                                    const VehicleSilhouette(
                                      assetPath: 'assets/vehicles/sedan_base.svg',
                                      colorHex: '#F0F0F0',
                                      height: 120,
                                    ),
                                    SizedBox(height: 20.h),
                                    // Criteria List
                                    _buildCriteriaItem(Icons.person_outline, 'Age : 21 Years'),
                                    SizedBox(height: 16.h),
                                    _buildCriteriaItem(Icons.directions_car_outlined, 'Vehicle : 2016 or Newer ; 4 Doors'),
                                    SizedBox(height: 16.h),
                                    _buildCriteriaItem(Icons.key_outlined, '(Rentals Are Available)'),
                                    SizedBox(height: 16.h),
                                    // Licence wording follows the country
                                    // ("Class 4" is Canadian). detect() is
                                    // cached, so rebuilds don't re-query.
                                    FutureBuilder<Country>(
                                      future: CountryService.detect(),
                                      initialData: CountryService.lastDetected,
                                      builder: (context, snap) => _buildCriteriaItem(
                                        Icons.assignment_ind_outlined,
                                        DriverRequirements.licence(snap.data?.iso),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: 30.h),
                        RidenSubmitButton(
                          text: 'Continue',
                          onTap: onContinue,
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

  Widget _buildCriteriaItem(IconData icon, String text) {
    return Row(
      children: [
        Container(
          padding: EdgeInsets.all(8.r),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white70 : Colors.black87, size: 20.sp),
        ),
        SizedBox(width: 16.w),
        Expanded(
          child: Text(
            text,
            style: AppTypography.bodyMedium(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white.withValues(alpha: 0.9) : Colors.black),
          ),
        ),
      ],
    );
  }




