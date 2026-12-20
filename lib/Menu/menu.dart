import 'package:get/get.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/driver_avatar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/controllers/vehicle_controller.dart';
import 'package:riden_driver_app/controllers/menu_summary_controller.dart';
import 'package:riden_driver_app/models/vehicle_profile.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/widgets/swipe_down_dismissible.dart';
import 'package:riden_driver_app/screens/scheduled_rides/scheduled_rides_entry.dart';
import 'package:riden_driver_app/screens/scheduled_rides/scheduled_rides_screen.dart';

class DriverMenuSheet extends StatefulWidget {
  final String driverName;
  final String driverImage;
  final double rating;
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onDismiss;
  final String currentActionText;
  final VoidCallback onActionPressed;
  final VoidCallback onAccountPressed;
  final VoidCallback onAboutUsPressed;
  final VoidCallback onSupportPressed;
  final VoidCallback onSettingsPressed;
  final VoidCallback onComplaintPressed;
  final VoidCallback onActivitiesPressed;
  final VoidCallback onVehiclePressed;
  final VoidCallback onPaymentsPressed;
  final VoidCallback onDocumentsPressed;

  const DriverMenuSheet({
    super.key,
    required this.driverName,
    required this.driverImage,
    required this.rating,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onDismiss,
    required this.currentActionText,
    required this.onActionPressed,
    required this.onAccountPressed,
    required this.onAboutUsPressed,
    required this.onSupportPressed,
    required this.onSettingsPressed,
    required this.onComplaintPressed,
    required this.onActivitiesPressed,
    required this.onVehiclePressed,
    required this.onPaymentsPressed,
    required this.onDocumentsPressed,
  });

  @override
  State<DriverMenuSheet> createState() => _DriverMenuSheetState();
}

class _DriverMenuSheetState extends State<DriverMenuSheet> {
  final GlobalKey<SwipeDownDismissibleState> _dismissKey =
      GlobalKey<SwipeDownDismissibleState>();

  @override
  void initState() {
    super.initState();
    // Re-read the vehicle from GET /driver/vehicle each time the menu opens so
    // the card reflects edits and activation changes made elsewhere.
    final summary = Get.isRegistered<MenuSummaryController>()
        ? Get.find<MenuSummaryController>()
        : Get.put(MenuSummaryController(), permanent: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Get.find<VehicleController>().fetchMyVehicle();
      // Live line under each option, from the endpoint behind it.
      summary.refreshAll();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 30.h, // Below RIDEN text (top: 10 + height ~ 50)
          left: 0,
          right: 0,
          child: SafeArea(
            child: RidenTopBar(
              onBack: widget.onBackPressed,
            ),
          ),
        ),

        // Standardized Responsive Sheet Overlay
        SwipeDownDismissible(
          key: _dismissKey,
          handleOnly: true,
          onDismiss: widget.onDismiss,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.8,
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
                painter: ConicBorderPainter(radius: 30, onlyTop: true, lightMode: Theme.of(context).brightness != Brightness.dark),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Drag Handle
                    RidenDragHandle(
                      onDismiss: widget.onDismiss,
                      onDragUpdate: (details) => _dismissKey.currentState
                          ?.handleExternalDragUpdate(details.primaryDelta!),
                      onDragEnd: (details) => _dismissKey.currentState
                          ?.handleExternalDragEnd(
                            details.primaryVelocity ?? 0,
                          ),
                    ),

                    Flexible(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // "Menu" Title
                            Center(
                              child: Text(
                                "Menu",
                                style: AppTypography.h1(context.textPrimary),
                              ),
                            ),
                            
                            SizedBox(height: 18.h),
                            
                            // Driver Profile Card with Overlapping Avatar
                            Stack(
                              clipBehavior: Clip.none,
                              alignment: Alignment.centerRight,
                              children: [
                                // Card Background
                                Container(
                                  width: double.infinity,
                                  constraints: BoxConstraints(minHeight: 20.h),
                                  padding: EdgeInsets.fromLTRB(20.w, 16.h, 90.w, 16.h),
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        RidenColors.primaryBlue.withValues(alpha: 0.6),
                                        RidenColors.primaryBlue.withValues(alpha: 0.3),
                                      ],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                    borderRadius: BorderRadius.circular(24.r),
                                    border: Border.all(color: RidenColors.divider),
                                  ),
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    widget.driverName,
                                    style: AppTypography.h2(context.textPrimary),
                                    overflow: TextOverflow.ellipsis,
                                    maxLines: 2,
                                  ),
                                ),
                                // Overlapping Avatar
                                const DriverAvatar(
                                  radius: 42,
                                  borderColor: RidenColors.accentCyan,
                                  borderWidth: 2,
                                ),
                              ],
                            ),
                            
                            SizedBox(height: 22.h),
                            
                            // Rating Section
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  widget.rating.toString(),
                                  style: AppTypography.priceMedium(context.textPrimary),
                                ),
                                SizedBox(width: 8.w),
                                Row(
                                  children: List.generate(5, (index) {
                                    return Icon(
                                      index < widget.rating.floor()
                                          ? Icons.star_rounded
                                          : (index < widget.rating ? Icons.star_half_rounded : Icons.star_outline_rounded),
                                      color: index < widget.rating ? const Color(0xFFF0B429) : context.textSecondary.withValues(alpha: 0.3),
                                      size: 20.sp,
                                    );
                                  }),
                                ),
                              ],
                            ),
                            
                            SizedBox(height: 24.h),

                            // Quick actions
                            GridView(
                              shrinkWrap: true,
                              padding: EdgeInsets.zero,
                              physics: const NeverScrollableScrollPhysics(),
                              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                mainAxisSpacing: 10.h,
                                crossAxisSpacing: 10.w,
                                // Fixed height that grows with the text scale, so
                                // large accessibility fonts don't overflow the tile.
                                mainAxisExtent: 97.h * _textScale(context),
                              ),
                              children: [
                                _buildQuickAction('history', "Activities", widget.onActivitiesPressed, () => _summary.activities.value),
                                _buildQuickAction('wallet', "Payments", widget.onPaymentsPressed, () => _summary.payments.value),
                                // Caption from the already-loaded vehicle (no extra request).
                                _buildQuickAction('car', "Vehicles", widget.onVehiclePressed, () {
                                  final plate = Get.find<VehicleController>().licensePlate.value.trim();
                                  return plate.isEmpty ? null : MenuLine(plate.toUpperCase());
                                }),
                                _buildQuickAction('file-text', "Documents", widget.onDocumentsPressed, () => _summary.documents.value),
                              ],
                            ),

                            // Active vehicle (hidden until the driver has one)
                            Obx(() {
                              final v = Get.find<VehicleController>();
                              if (v.vehicleModel.value.isEmpty) return const SizedBox.shrink();
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _buildSectionLabel("Vehicle"),
                                  _buildVehicleRow(v),
                                ],
                              );
                            }),

                            // Rides booked ahead (only while the server's
                            // scheduled_reservations_enabled flag is on).
                            ScheduledRidesGate(
                              builder: (_) => Column(
                                key: const ValueKey('menu-scheduled-rides'),
                                children: [
                                  _buildSectionLabel("Rides"),
                                  _buildRow('calendar-event', "Scheduled rides",
                                      ScheduledRidesScreen.open, last: true),
                                ],
                              ),
                            ),

                            _buildSectionLabel("Account"),
                            _buildRow('user', "Account", widget.onAccountPressed, line: _summary.account),
                            _buildRow('settings', "Settings", widget.onSettingsPressed),

                            _buildSectionLabel("Help"),
                            _buildRow('headset', "Support", widget.onSupportPressed),
                            _buildRow('message-report', "Complaint", widget.onComplaintPressed, line: _summary.complaints),
                            _buildRow('info-circle', "About us", widget.onAboutUsPressed, last: true),

                            SizedBox(height: 15.h),
                          ],
                        ),
                      ),
                    ),

                    // Fixed Bottom Section
                    /* PersistentBottomSection(
                      onHomePressed: widget.onHomePressed,
                      onMenuPressed: widget.onMenuPressed,
                      onActionPressed: widget.onActionPressed,
                      actionText: 'You are online now',
                      isMenuActive: true,
                    ), */
                  ],
                ),
              ),
            )),
          ),
        ),
        ),
      ],
    );
  }

  MenuSummaryController get _summary => Get.find<MenuSummaryController>();

  static double _textScale(BuildContext context) {
    final s = MediaQuery.textScalerOf(context).scale(1);
    return s < 1 ? 1 : s;
  }

  Color _lineColor(MenuLine l) => l.attention
      ? (_dark ? const Color(0xFFF0B429) : const Color(0xFF9A6700))
      : context.textSecondary;

  bool get _dark => Theme.of(context).brightness == Brightness.dark;

  Color get _accent => _dark ? const Color(0xFF9CA8FF) : const Color(0xFF3A2DB5);

  // Tile / card surface: a step above the sheet in both themes.
  Color get _surface =>
      _dark ? Colors.white.withValues(alpha: 0.07) : Colors.white.withValues(alpha: 0.75);

  Color get _hairline =>
      _dark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.07);

  /// Tabler outline icon (assets/icons/menu/<name>.svg), tinted to [color].
  Widget _ti(String name, Color color, double size) => SvgPicture.asset(
        'assets/icons/menu/$name.svg',
        width: size,
        height: size,
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      );

  /// [line] is read inside the Obx, so it may read any Rx values it needs.
  Widget _buildQuickAction(
      String icon, String label, VoidCallback onTap, MenuLine? Function() line) {
    return Material(
      color: _surface,
      borderRadius: BorderRadius.circular(14.r),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14.r),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _ti(icon, _accent, 26.sp),
            SizedBox(height: 6.h),
            Text(label, style: AppTypography.label(context.textPrimary)),
            Obx(() {
              final l = line();
              // Keep the caption's height while it loads so the tiles don't jump.
              if (l == null) return SizedBox(height: 20.h);
              return Padding(
                padding: EdgeInsets.only(top: 2.h, left: 6.w, right: 6.w),
                child: Text(
                  l.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption(_lineColor(l)),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  /// "Blac6" → "Black" via the fleet colour registry; text that matches no
  /// registry colour is shown as the driver typed it.
  String _colourLabel(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return '';
    final name = (tryResolveVehicleColourName(text) ?? text).replaceAll('_', ' ');
    return name[0].toUpperCase() + name.substring(1).toLowerCase();
  }

  Widget _buildSectionLabel(String text) {
    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: EdgeInsets.only(top: 24.h, bottom: 4.h, left: 4.w),
        child: Text(text, style: AppTypography.bodySmall(context.textSecondary)),
      ),
    );
  }

  Widget _buildVehicleRow(VehicleController v) {
    final year = v.manufacturingYear.value;
    final title = year > 0 ? '$year ${v.vehicleModel.value}' : v.vehicleModel.value;
    final details = [
      // The body tag rides are matched on (category text on older servers).
      v.activeTagLabel,
      _colourLabel(v.color.value),
      if (v.licensePlate.value.isNotEmpty) v.licensePlate.value.toUpperCase(),
    ].where((e) => e.isNotEmpty).join(' · ');
    final active = v.isActive.value;
    return Material(
      color: _surface,
      borderRadius: BorderRadius.circular(14.r),
      child: InkWell(
        onTap: widget.onVehiclePressed,
        borderRadius: BorderRadius.circular(14.r),
        child: Padding(
          padding: EdgeInsets.all(14.w),
          child: Row(
            children: [
              Container(
                width: 52.w,
                height: 52.w,
                decoration: BoxDecoration(
                  color: _dark ? Colors.white.withValues(alpha: 0.06) : Colors.white,
                  borderRadius: BorderRadius.circular(12.r),
                  border: Border.all(color: _hairline),
                ),
                child: Center(child: _ti('car', context.textSecondary, 26.sp)),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: AppTypography.bodyLarge(context.textPrimary),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    if (details.isNotEmpty)
                      Padding(
                        padding: EdgeInsets.only(top: 2.h),
                        child: Text(details,
                            style: AppTypography.bodySmall(context.textSecondary),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ),
                  ],
                ),
              ),
              SizedBox(width: 8.w),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 9.w, vertical: 3.h),
                decoration: BoxDecoration(
                  color: active
                      ? (_dark ? const Color(0xFF173A26) : const Color(0xFFDFF1E5))
                      : (_dark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06)),
                  borderRadius: BorderRadius.circular(10.r),
                ),
                child: Text(active ? 'Active' : 'Inactive',
                    style: AppTypography.caption(active
                        ? (_dark ? const Color(0xFF9FD9B3) : const Color(0xFF1F6B3A))
                        : context.textSecondary)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRow(String icon, String label, VoidCallback onTap,
      {bool last = false, Rxn<MenuLine>? line}) {
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 15.h),
            child: Row(
              children: [
                _ti(icon, context.textSecondary, 22.sp),
                SizedBox(width: 16.w),
                Expanded(
                  child: Text(label, style: AppTypography.bodyLarge(context.textPrimary)),
                ),
                if (line != null)
                  Obx(() {
                    final l = line.value;
                    if (l == null) return const SizedBox.shrink();
                    return Padding(
                      padding: EdgeInsets.only(right: 6.w),
                      child: Text(l.text, style: AppTypography.bodySmall(_lineColor(l))),
                    );
                  }),
                _ti('chevron-right', context.textSecondary.withValues(alpha: 0.5), 20.sp),
              ],
            ),
          ),
        ),
        if (!last) Divider(height: 1, thickness: 1, color: _hairline),
      ],
    );
  }
}
