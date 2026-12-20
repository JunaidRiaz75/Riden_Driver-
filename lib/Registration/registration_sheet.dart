import 'dart:ui';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/riden_submit_button.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

const String _legalAgreementsKey = 'legal_agreements';
const String _addCarKey = 'add_car';

class RegistrationSheet extends StatelessWidget {
  final VoidCallback onContinue;
  final Function(String key) onItemTap;
  final Map<String, bool> completedItems;
  final bool isContinueEnabled;
  final bool loading;

  /// Rows past the driver's current onboarding step: shown dimmed with a
  /// lock and not opened (the screen explains why on tap).
  final Set<String> lockedKeys;

  /// Submitted rows: shown dimmed with a lock and disabled.
  final Set<String> readOnlyKeys;

  /// "Step N of M · Step name", under the title.
  final String? progressLabel;

  /// Returns to the previous onboarding step when the grab bar is dragged.
  final VoidCallback? onDismiss;

  /// The driver's market-specific document requirements, e.g.
  /// [{"key": "driving_license", "label": "Driver's Licence"}, ...] — from
  /// GET /drivers/documents/checklist. "Legal Agreements" comes before
  /// these (agree first, then send documents), "Add a Car" after them.
  final List<Map<String, dynamic>> documents;

  const RegistrationSheet({
    super.key,
    required this.onContinue,
    required this.onItemTap,
    required this.completedItems,
    required this.documents,
    this.isContinueEnabled = false,
    this.loading = false,
    this.lockedKeys = const {},
    this.readOnlyKeys = const {},
    this.progressLabel,
    this.onDismiss,
  });

  static bool _isProfilePhoto(Map row) {
    final description =
        '${row['key'] ?? ''} ${row['label'] ?? ''} ${row['group'] ?? ''}'
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]'), '');
    return description.contains('profilephoto') ||
        description.contains('profilepicture');
  }

  @override
  Widget build(BuildContext context) {
    final rows = documents
        .map((document) => Map<String, dynamic>.from(document))
        .toList();
    rows.removeWhere(_isProfilePhoto);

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
                  key: const Key('registration-drag-handle'),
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
                            'Registration',
                            style: AppTypography.h2(
                                Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black),
                          ),
                        ),
                        if (progressLabel != null) ...[
                          SizedBox(height: 6.h),
                          Text(
                            progressLabel!,
                            key: const Key('registration-progress'),
                            style: AppTypography.label(
                                Theme.of(Get.context!).brightness == Brightness.dark
                                    ? Colors.white.withValues(alpha: 0.7)
                                    : Colors.black54),
                          ),
                        ],
                        SizedBox(height: 20.h),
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
                              child: loading
                                  ? Padding(
                                      padding: EdgeInsets.all(24.r),
                                      child: const Center(child: CircularProgressIndicator()),
                                    )
                                  : Column(
                                      children: [
                                        _buildItem(_legalAgreementsKey, 'Legal Agreements',
                                            rows.isNotEmpty),
                                        for (var i = 0; i < rows.length; i++)
                                          _buildItem(
                                            rows[i]['key']?.toString() ?? '',
                                            rows[i]['label']?.toString() ?? '',
                                            i < rows.length - 1,
                                            exempt: rows[i]['exempt'] == true,
                                          ),
                                      ],
                                    ),
                            ),
                          ),
                        ),
                        SizedBox(height: 20.h),
                        _buildAddCarOption(),
                        SizedBox(height: 24.h),
                        RidenSubmitButton(
                          text: 'Continue',
                          onTap: isContinueEnabled
                              ? onContinue
                              : () => RidenSnackbar.warning(
                                  title: 'Registration Incomplete',
                                  message: 'Please upload all required documents to continue'),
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

  /// [exempt]: Riden marked the document as not needed for this driver —
  /// faded, "Not needed for you", no tick, and a tap does nothing.
  Widget _buildItem(String key, String label, bool showDivider, {bool exempt = false}) {
    final bool isCompleted = !exempt && (completedItems[key] ?? false);
    final bool locked = lockedKeys.contains(key);
    final bool readOnly = readOnlyKeys.contains(key);
    return Column(
      children: [
        GestureDetector(
          key: Key('registration-item-$key'),
          onTap: exempt || readOnly ? null : () => onItemTap(key),
          behavior: HitTestBehavior.opaque,
          child: Opacity(
           opacity: locked || readOnly || exempt ? 0.45 : 1,
           child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: AppTypography.label(
                        Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white.withValues(alpha: 0.9) : Colors.black),
                  ),
                ),
                if (exempt) ...[
                  Text(
                    'Not needed for you',
                    key: Key('registration-exempt-$key'),
                    style: AppTypography.label(
                        Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white70 : Colors.black54),
                  ),
                  SizedBox(width: 8.w),
                ],
                if (isCompleted) ...[
                  Container(
                    padding: EdgeInsets.all(2.r),
                    decoration: BoxDecoration(
                        color: Color(0xFF4A54E5), shape: BoxShape.circle),
                    child: Icon(Icons.check, color: Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black, size: 10.sp),
                  ),
                  SizedBox(width: 6.w),
                  Text('Submitted',
                      style: AppTypography.label(const Color(0xFF4A54E5))),
                  SizedBox(width: 8.w),
                ],
                Icon(locked || readOnly ? Icons.lock_outline : Icons.chevron_right,
                    color: const Color(0xFF4A54E5), size: 20.sp),
              ],
            ),
          ),
          ),
        ),
        if (showDivider)
          Divider(
            color: Theme.of(Get.context!).brightness == Brightness.dark
                ? Colors.white.withValues(alpha: 0.1)
                : Colors.black.withValues(alpha: 0.08),
            height: 1,
            indent: 20.w,
            endIndent: 20.w,
          ),
      ],
    );
  }

  Widget _buildAddCarOption() {
    final bool isCompleted = completedItems[_addCarKey] ?? false;
    final bool locked = lockedKeys.contains(_addCarKey);
    final isDark = Theme.of(Get.context!).brightness == Brightness.dark;

    return GestureDetector(
      key: const Key('registration-item-$_addCarKey'),
      onTap: () => onItemTap(_addCarKey),
      child: Opacity(
       opacity: locked ? 0.45 : 1,
       child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1A1642) : Colors.white,
          borderRadius: BorderRadius.circular(16.r),
          border: Border.all(color: const Color(0xFF4A54E5).withValues(alpha: 0.3)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: EdgeInsets.all(10.r),
              decoration: BoxDecoration(
                color: const Color(0xFF4A54E5).withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.directions_car_rounded, color: const Color(0xFF4A54E5), size: 24.sp),
            ),
            SizedBox(width: 16.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Add a Car',
                    style: AppTypography.h3(isDark ? Colors.white : Colors.black),
                  ),
                  SizedBox(height: 4.h),
                  Text(
                    isCompleted ? 'Vehicle and documents saved' : 'Add your vehicle details',
                    style: AppTypography.label(isDark ? Colors.white70 : Colors.black54),
                  ),
                ],
              ),
            ),
            if (isCompleted)
              Container(
                padding: EdgeInsets.all(4.r),
                decoration: const BoxDecoration(color: Color(0xFF4A54E5), shape: BoxShape.circle),
                child: Icon(Icons.check, color: Colors.white, size: 14.sp),
              )
            else
              Icon(locked ? Icons.lock_outline : Icons.chevron_right,
                  color: const Color(0xFF4A54E5), size: 24.sp),
          ],
        ),
      ),
      ),
    );
  }
}



