import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/riden_primary_button.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/controllers/vehicle_controller.dart';
import 'package:riden_driver_app/models/driver_vehicle.dart';
import 'package:riden_driver_app/widgets/vehicle_facts_fields.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/widgets/vehicle_display_card.dart';
import 'package:image_picker/image_picker.dart';

class VehicleSettingsSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;
  final String currentActionText;
  final VoidCallback onAddNewCarPressed;
  // Opens the add/edit form prefilled with this car.
  final void Function(DriverVehicle vehicle)? onEditCarPressed;

  const VehicleSettingsSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
    required this.currentActionText,
    required this.onAddNewCarPressed,
    this.onEditCarPressed,
  });

  @override
  State<VehicleSettingsSheet> createState() => _VehicleSettingsSheetState();
}

class _VehicleSettingsSheetState extends State<VehicleSettingsSheet> {
  @override
  void initState() {
    super.initState();
    // Always refresh the vehicle when the sheet opens — the startup fetch can
    // run before the auth token is ready, which leaves the card empty.
    final vc = Get.isRegistered<VehicleController>()
        ? Get.find<VehicleController>()
        : Get.put(VehicleController());
    vc.fetchMyVehicle();
    vc.fetchGarage();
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

        // Draggable Sheet
        // Standardized Responsive Sheet Overlay
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.85,
              // Tablets: the same phone-width column as the rest of the app.
              maxWidth: TabletLayout.sheetMaxWidth(context),
            ),
            child: MediaQuery.removePadding(
              context: context,
              removeLeft: true,
              removeRight: true,
              child: CustomPaint(
                painter: ConicBorderPainter(
                  radius: 30,
                  onlyTop: true,
                  lightMode: Theme.of(context).brightness != Brightness.dark,
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: context.sheetBackground,
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(30.r),
                      topRight: Radius.circular(30.r),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Drag Handle
                      RidenDragHandle(onDismiss: widget.onHomePressed),
                      Flexible(
                        child: SingleChildScrollView(
                          padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 0),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Center(
                                child: Text(
                                  "Vehicle Settings",
                                  style: AppTypography.h1(
                                    Theme.of(Get.context!).brightness ==
                                            Brightness.dark
                                        ? Colors.white
                                        : Colors.black,
                                  ),
                                ),
                              ),
                              SizedBox(height: 30.h),

                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  "Vehicle Details",
                                  style: AppTypography.h3(
                                    Theme.of(Get.context!).brightness ==
                                            Brightness.dark
                                        ? Colors.white
                                        : Colors.black,
                                  ),
                                ),
                              ),
                              SizedBox(height: 16.h),

                              // Vehicle Cards
                              _buildVehicleCard(),
                              _buildActiveVehiclePicker(),
                              _buildOtherVehicles(),
                              SizedBox(height: 30.h),

                              RidenPrimaryButton(
                                text: "Add New Car",
                                width: double.infinity,
                                onTap: widget.onAddNewCarPressed,
                              ),
                              SizedBox(height: 30.h),
                            ],
                          ),
                        ),
                      ),

                      // Fixed Bottom Navigation
                      /*  PersistentBottomSection(
                       onHomePressed: onHomePressed,
                       onMenuPressed: onMenuPressed,
                       onActionPressed: onActionPressed,
                       actionText: 'You are online now',
                       isMenuActive: true,
                     ), */
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildVehicleCard() {
    final vehicleController = Get.find<VehicleController>();

    return Obx(() {
      if (vehicleController.isLoading.value &&
          vehicleController.vehicleModel.value.isEmpty) {
        return const Center(
          child: CircularProgressIndicator(color: RidenColors.primaryBlue),
        );
      }

      if (vehicleController.vehicleModel.value.isEmpty) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return GlassContainer(
          radius: 24,
          enableBlur: false,
          backgroundColor: isDark
              ? const Color(0xFF252536)
              : const Color(0xFFF0F0F0),
          child: Padding(
            padding: EdgeInsets.all(20.r),
            child: Center(
              child: Text(
                "No Vehicle Registered",
                style: AppTypography.bodyLarge(
                  Theme.of(Get.context!).brightness == Brightness.dark
                      ? Colors.white54
                      : Colors.black54,
                ),
              ),
            ),
          ),
        );
      }

      final isDark = Theme.of(Get.context!).brightness == Brightness.dark;
      final cv = vehicleController.currentVehicle.value;
      return Container(
        decoration: (cv != null && cv.isPreferred)
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(25.r),
                border: Border.all(
                  color: const Color(0xFFC2A233).withValues(alpha: 0.55),
                  width: 1.4,
                ),
              )
            : null,
        padding: (cv != null && cv.isPreferred)
            ? EdgeInsets.all(1.r)
            : EdgeInsets.zero,
        child: GlassContainer(
          radius: 24,
          enableBlur: false,
          backgroundColor: isDark
              ? const Color(0xFF252536)
              : const Color(0xFFF0F0F0),
          child: Padding(
            padding: EdgeInsets.all(20.r),
            child: Column(
              children: [
                if (cv != null)
                  Align(
                    alignment: Alignment.topRight,
                    child: _primaryCarIndicator(vehicleController, cv, isDark),
                  ),
                if (cv != null) SizedBox(height: 10.h),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // What riders see: the car's photo once approved, else a
                    // catalogue render, else the colour-tinted front silhouette.
                    VehicleImage(
                      vehicle: vehicleController.displayProfile,
                      height: 84,
                      width: 128,
                    ),
                    SizedBox(width: 16.w),
                    // Car Name & Plate
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            vehicleController.vehicleModel.value.isNotEmpty
                                ? vehicleController.vehicleModel.value
                                : "Unknown Model",
                            style: AppTypography.bodyLarge(
                              Theme.of(Get.context!).brightness ==
                                      Brightness.dark
                                  ? Colors.white
                                  : Colors.black,
                            ),
                            textAlign: TextAlign.right,
                          ),
                          Text(
                            vehicleController.licensePlate.value.isNotEmpty
                                ? vehicleController.licensePlate.value
                                : "Unknown Plate",
                            style: AppTypography.bodySmall(
                              Theme.of(Get.context!).brightness ==
                                      Brightness.dark
                                  ? Colors.white54
                                  : Colors.black54,
                            ),
                            textAlign: TextAlign.right,
                          ),
                          // Review state from the server — e.g. after a plate
                          // or category edit sent the car back for approval.
                          if ((vehicleController
                                      .currentVehicle
                                      .value
                                      ?.verificationLabel ??
                                  '')
                              .isNotEmpty)
                            Text(
                              vehicleController
                                  .currentVehicle
                                  .value!
                                  .verificationLabel,
                              style: AppTypography.bodySmall(
                                const Color(0xFFE67E22),
                              ),
                              textAlign: TextAlign.right,
                            ),
                          if (vehicleController.currentVehicle.value != null)
                            ..._tagStateLines(
                              vehicleController.currentVehicle.value!,
                              alignEnd: true,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 24.h),
                // Details Grid
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _detailItem(
                      "Vehicle Color",
                      _cap(vehicleController.color.value, "N/A"),
                    ),
                    _verticalDivider(),
                    // Body tag (the class rides are matched on); older
                    // servers without tags show the category as before.
                    _detailItem(
                      "Vehicle Tag",
                      _tagOrCategory(vehicleController),
                    ),
                    _verticalDivider(),
                    _detailItem(
                      "Body Type",
                      _cap(
                        vehicleController.currentVehicle.value?.bodyType ??
                            vehicleController.vehicleType.value,
                        "N/A",
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 20.h),
                _photoRow(vehicleController),
                SizedBox(height: 20.h),
                // Action Buttons
                Row(
                  children: [
                    Expanded(
                      child: _miniButton(
                        text: "Delete",
                        color: const Color(0xFFCE8B8B).withValues(alpha: 0.8),
                        onTap: _confirmDelete,
                      ),
                    ),
                    SizedBox(width: 16.w),
                    Expanded(
                      child: _miniButton(
                        text: "Edit",
                        color: const Color(0xFF8B9BCE).withValues(alpha: 0.8),
                        onTap: () {
                          final v = vehicleController.currentVehicle.value;
                          if (v != null) widget.onEditCarPressed?.call(v);
                        },
                      ),
                    ),
                  ],
                ),
                // A switched-off car can be put back in service from here.
                if (!vehicleController.isActive.value &&
                    vehicleController.currentVehicle.value != null) ...[
                  SizedBox(height: 12.h),
                  _miniButton(
                    text: "Activate",
                    color: const Color(0xFF8BCEB4).withValues(alpha: 0.8),
                    onTap: () => vehicleController.activateVehicle(
                      vehicleId: vehicleController.currentVehicle.value!.id,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    });
  }

  /// "Active vehicle": one radio-like choice over the whole garage. Rides
  /// are dispatched to (and filtered by the body tag of) the chosen car.
  /// Only a car the server says can be primary (approved) is selectable;
  /// the others are greyed out with the server's reason. Choosing one calls
  /// make-primary; a 409 (not approved / go offline first / ride in
  /// progress) is shown in the server's words.
  Widget _buildActiveVehiclePicker() {
    final vc = Get.find<VehicleController>();
    return Obx(() {
      final cars = vc.garage.toList();
      if (cars.isEmpty) return const SizedBox.shrink();
      final isDark = Theme.of(Get.context!).brightness == Brightness.dark;
      final switching = vc.switchingToId.value;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 24.h),
          Text(
            "Active Vehicle",
            style: AppTypography.h3(isDark ? Colors.white : Colors.black),
          ),
          SizedBox(height: 4.h),
          Text(
            "You get ride requests for this car's class.",
            style: AppTypography.bodySmall(
              isDark ? Colors.white54 : Colors.black54,
            ),
          ),
          SizedBox(height: 12.h),
          GlassContainer(
            radius: 24,
            enableBlur: false,
            backgroundColor: isDark
                ? const Color(0xFF252536)
                : const Color(0xFFF0F0F0),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 6.h),
              child: Column(
                children: [
                  for (var i = 0; i < cars.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: 16.w,
                        endIndent: 16.w,
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.1)
                            : Colors.black.withValues(alpha: 0.1),
                      ),
                    _activeVehicleOption(
                      vc,
                      cars[i],
                      isDark,
                      switching,
                      noPrimary: !cars.any((c) => c.isPrimary),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      );
    });
  }

  Widget _activeVehicleOption(
    VehicleController vc,
    DriverVehicle v,
    bool isDark,
    String switching, {
    bool noPrimary = false,
  }) {
    final soft = isDark ? Colors.white54 : Colors.black54;
    // First car: the backend may mark it active but not primary yet.
    final selected = v.isPrimary || (noPrimary && v.isActive);
    final enabled = selected || v.selectableAsActive;
    final busy = switching == v.id;
    final reason = selected ? '' : v.notSelectableReason;
    final subtitle = [
      if (v.tagLabel.isNotEmpty) v.tagLabel,
      v.plate.isNotEmpty ? v.plate : "Unknown Plate",
    ].join(' · ');
    return Semantics(
      key: ValueKey('active-vehicle-${v.id}'),
      button: true,
      selected: selected,
      enabled: enabled,
      child: InkWell(
        onTap: (selected || !enabled || switching.isNotEmpty)
            ? null
            : () => vc.makePrimary(v.id),
        child: Opacity(
          opacity: enabled ? 1 : 0.5,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 10.h),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        v.model.isNotEmpty ? v.model : "Unknown Model",
                        style: AppTypography.bodyLarge(
                          isDark ? Colors.white : Colors.black,
                        ),
                      ),
                      Text(subtitle, style: AppTypography.bodySmall(soft)),
                      if (v.verificationLabel.isNotEmpty)
                        Text(
                          v.verificationLabel,
                          style: AppTypography.bodySmall(
                            const Color(0xFFE67E22),
                          ),
                        ),
                      if (reason.isNotEmpty && reason != v.verificationLabel)
                        Text(reason, style: AppTypography.bodySmall(soft)),
                      ..._tagStateLines(v),
                    ],
                  ),
                ),
                // Primary Car is a separate setting from this Active Vehicle
                // radio; shown read-only here (its own tap targets are the
                // vehicle card above and the Other Vehicles rows below).
                IgnorePointer(child: _primaryCarIndicator(vc, v, isDark)),
                SizedBox(width: 10.w),
                SizedBox(
                  width: 24,
                  height: 24,
                  child: busy
                      ? const CircularProgressIndicator(
                          strokeWidth: 2,
                          color: RidenColors.primaryBlue,
                        )
                      : Icon(
                          selected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          color: selected ? RidenColors.primaryBlue : soft,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The rest of the garage (GET /driver/vehicle/all minus the car on the
  /// card above): each with its body tag, review state and Edit. Which car
  /// is active is chosen in "Active Vehicle" above.
  Widget _buildOtherVehicles() {
    final vc = Get.find<VehicleController>();
    return Obx(() {
      final shownId = vc.currentVehicle.value?.id ?? '';
      final others = vc.garage.where((v) => v.id != shownId).toList();
      if (shownId.isEmpty || others.isEmpty) {
        return const SizedBox.shrink();
      }
      final isDark = Theme.of(Get.context!).brightness == Brightness.dark;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 24.h),
          Text(
            "Other Vehicles",
            style: AppTypography.h3(isDark ? Colors.white : Colors.black),
          ),
          SizedBox(height: 12.h),
          for (final v in others) ...[
            _otherVehicleRow(vc, v, isDark),
            SizedBox(height: 12.h),
          ],
        ],
      );
    });
  }

  Widget _otherVehicleRow(VehicleController vc, DriverVehicle v, bool isDark) {
    final soft = isDark ? Colors.white54 : Colors.black54;
    final status = v.verificationLabel;
    return Container(
      decoration: v.isPreferred
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(25.r),
              border: Border.all(
                color: const Color(0xFFC2A233).withValues(alpha: 0.55),
                width: 1.4,
              ),
            )
          : null,
      padding: v.isPreferred ? EdgeInsets.all(1.r) : EdgeInsets.zero,
      child: GlassContainer(
        radius: 24,
        enableBlur: false,
        backgroundColor: isDark
            ? const Color(0xFF252536)
            : const Color(0xFFF0F0F0),
        child: Padding(
          padding: EdgeInsets.all(16.r),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      v.model.isNotEmpty ? v.model : "Unknown Model",
                      style: AppTypography.bodyLarge(
                        isDark ? Colors.white : Colors.black,
                      ),
                    ),
                  ),
                  SizedBox(width: 8.w),
                  _primaryCarIndicator(vc, v, isDark),
                ],
              ),
              Text(
                [
                  v.plate.isNotEmpty ? v.plate : "Unknown Plate",
                  if (v.color.isNotEmpty) _cap(v.color, ''),
                ].join(' · '),
                style: AppTypography.bodySmall(soft),
              ),
              if (v.tagLabel.isNotEmpty)
                Text(v.tagLabel, style: AppTypography.bodySmall(soft)),
              if (status.isNotEmpty)
                Text(
                  status,
                  style: AppTypography.bodySmall(const Color(0xFFE67E22)),
                ),
              ..._tagStateLines(v),
              SizedBox(height: 12.h),
              Row(
                children: [
                  // Switching cars is the "Active vehicle" choice above.
                  Expanded(
                    child: _miniButton(
                      text: "Edit",
                      color: const Color(0xFF8B9BCE).withValues(alpha: 0.8),
                      onTap: () => widget.onEditCarPressed?.call(v),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Delete asks first — it removes the car from the driver's account.
  Future<void> _confirmDelete() async {
    final vc = Get.find<VehicleController>();
    final ok = await Get.dialog<bool>(
      AlertDialog(
        title: const Text('Delete this vehicle?'),
        content: Text(
          vc.isActive.value
              ? "This is your active vehicle. It will be removed from your account and you won't be able to go online with it."
              : "It will be removed from your account and you won't be able to go online with it.",
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('Keep vehicle'),
          ),
          TextButton(
            onPressed: () => Get.back(result: true),
            child: const Text('Delete vehicle'),
          ),
        ],
      ),
    );
    if (ok == true) await vc.deleteVehicle();
  }

  /// Car photo status + the button to add / retake it. Riders only see the
  /// photo after the Riden team approves it, so the driver is told where
  /// it stands (pending / approved / needs a retake) right here.
  Widget _photoRow(VehicleController vc) {
    final isDark = Theme.of(Get.context!).brightness == Brightness.dark;
    final Color soft = isDark ? Colors.white54 : Colors.black54;
    final hasPhoto = vc.photoUrl.value.isNotEmpty;
    String status;
    Color statusColor = soft;
    switch (vc.photoStatus.value) {
      case 'approved':
        status = 'Photo approved — riders see it';
        statusColor = const Color(0xFF27AE60);
        break;
      case 'pending':
        status = 'Photo under review';
        statusColor = const Color(0xFFE67E22);
        break;
      case 'rejected':
        status = vc.photoRejectionReason.value.isNotEmpty
            ? 'Retake needed: ${vc.photoRejectionReason.value}'
            : 'Retake needed — photo not approved';
        statusColor = const Color(0xFFC0392B);
        break;
      default:
        status = hasPhoto
            ? 'Photo on file'
            : 'No photo yet — needed before your car can be approved';
    }
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Car photo (front)', style: AppTypography.label(soft)),
              SizedBox(height: 4.h),
              Text(
                status,
                style: AppTypography.bodySmall(statusColor),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        SizedBox(width: 12.w),
        SizedBox(
          width: 120.w,
          child: vc.isUploadingPhoto.value
              ? const Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: RidenColors.primaryBlue,
                    ),
                  ),
                )
              : _miniButton(
                  text: hasPhoto ? 'Retake photo' : 'Add photo',
                  color: const Color(0xFF8BCEB4).withValues(alpha: 0.8),
                  onTap: () => _pickAndUploadPhoto(vc),
                ),
        ),
      ],
    );
  }

  Future<void> _pickAndUploadPhoto(VehicleController vc) async {
    final ctx = Get.context!;
    final source = await showModalBottomSheet<ImageSource>(
      context: ctx,
      backgroundColor: ctx.sheetBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: 8.h),
            Text(
              'Photo of the front of your car',
              style: AppTypography.h3(
                Theme.of(ctx).brightness == Brightness.dark
                    ? Colors.white
                    : Colors.black,
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(24.w, 6.h, 24.w, 4.h),
              child: Text(
                'Stand a few metres in front of the car in daylight so the '
                'plate, colour and shape are clear. Reviewed by the Riden '
                'team before riders see it.',
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall(
                  Theme.of(ctx).brightness == Brightness.dark
                      ? Colors.white54
                      : Colors.black54,
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
            SizedBox(height: 8.h),
          ],
        ),
      ),
    );
    if (source == null) return;
    final picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (picked == null) return;
    await vc.uploadVehiclePhoto(
      picked.path,
      vehicleId: vc.currentVehicle.value?.id,
    );
  }

  /// "Primary Car" indicator + action, independent of the "Active Vehicle"
  /// radio button: a compact star+"Primary" badge on the driver's preferred
  /// car, a subtle outlined star elsewhere that taps to make it preferred.
  Widget _primaryCarIndicator(
    VehicleController vc,
    DriverVehicle v,
    bool isDark,
  ) {
    const gold = Color(0xFFC2A233);
    return Obx(() {
      final selected = v.isPreferred;
      final busy = vc.preferredSwitchingId.value == v.id;
      final idle = isDark ? Colors.white38 : Colors.black38;

      if (busy) {
        return SizedBox(
          width: 20.w,
          height: 20.w,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: selected ? gold : idle,
          ),
        );
      }

      if (selected) {
        return Container(
          padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
          decoration: BoxDecoration(
            color: gold.withValues(alpha: isDark ? 0.18 : 0.12),
            borderRadius: BorderRadius.circular(999.r),
            border: Border.all(color: gold.withValues(alpha: 0.5)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.star_rounded, size: 13.sp, color: gold),
              SizedBox(width: 3.w),
              Text(
                'Primary',
                style: AppTypography.caption(
                  gold,
                ).copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        );
      }

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => vc.makePreferred(v.id),
        child: Container(
          padding: EdgeInsets.all(4.r),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: idle, width: 1.2),
          ),
          child: Icon(Icons.star_outline_rounded, size: 14.sp, color: idle),
        ),
      );
    });
  }

  /// What Riden decided about the car beyond its tag: an Electric chip,
  /// "Under review by Riden" while the assigned tag is reviewed, and the
  /// server's own words when the car is too old for the market.
  List<Widget> _tagStateLines(DriverVehicle v, {bool alignEnd = false}) {
    final align = alignEnd ? TextAlign.right : TextAlign.left;
    return [
      if (v.isElectric)
        Padding(
          padding: EdgeInsets.only(top: 4.h),
          child: const ElectricVehicleChip(),
        ),
      if (v.tagUnderReview)
        Text(
          'Under review by Riden',
          style: AppTypography.bodySmall(const Color(0xFFE67E22)),
          textAlign: align,
        ),
      if (v.ageBlockMessage.isNotEmpty)
        Text(
          v.ageBlockMessage,
          style: AppTypography.bodySmall(const Color(0xFFE74C3C)),
          textAlign: align,
        ),
    ];
  }

  /// The card's class: the car's body tag, else (older server) its
  /// category as before.
  String _tagOrCategory(VehicleController vc) {
    final label = vc.currentVehicle.value?.tagLabel ?? '';
    return label.isNotEmpty ? label : _cap(vc.category.value, "Standard");
  }

  // Capitalizes a backend value (e.g. "economy" → "Economy"); falls back when
  // the value is empty.
  String _cap(String value, String fallback) {
    final v = value.trim();
    if (v.isEmpty) return fallback;
    return v[0].toUpperCase() + v.substring(1);
  }

  Widget _detailItem(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.label(
            Theme.of(Get.context!).brightness == Brightness.dark
                ? Colors.white54
                : Colors.black54,
          ),
        ),
        SizedBox(height: 4.h),
        Text(
          value,
          style: AppTypography.bodySmall(
            Theme.of(Get.context!).brightness == Brightness.dark
                ? Colors.white
                : Colors.black,
          ),
        ),
      ],
    );
  }

  Widget _verticalDivider() {
    return Container(
      width: 1,
      height: 24,
      color: Theme.of(Get.context!).brightness == Brightness.dark
          ? Colors.white.withValues(alpha: 0.1)
          : Colors.black.withValues(alpha: 0.1),
    );
  }

  Widget _miniButton({
    required String text,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 44,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(12.r),
        ),
        child: Center(
          child: Text(
            text,
            style: AppTypography.button(
              Theme.of(Get.context!).brightness == Brightness.dark
                  ? Colors.white
                  : Colors.black,
            ),
          ),
        ),
      ),
    );
  }
}
