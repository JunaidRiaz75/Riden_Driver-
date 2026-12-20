import 'package:flutter/material.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/riden_primary_button.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/vehicle_controller.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/Config/vehicle_data.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/models/driver_vehicle.dart';
import 'package:riden_driver_app/models/vehicle_facts.dart';
import 'package:riden_driver_app/widgets/vehicle_facts_fields.dart';
import 'package:riden_driver_app/widgets/car_photo_picker.dart';

class AddNewCarSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;
  final String currentActionText;

  const AddNewCarSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
    required this.currentActionText,
    this.onSuccess,
    this.editing,
  });

  final VoidCallback? onSuccess;

  /// Set to edit this existing car (PUT /driver/vehicle/{id}) instead of
  /// adding a new one; the form opens prefilled with its saved values.
  final DriverVehicle? editing;

  @override
  State<AddNewCarSheet> createState() => _AddNewCarSheetState();
}

class _AddNewCarSheetState extends State<AddNewCarSheet> {
  final TextEditingController _modelController = TextEditingController();
  final FocusNode _modelFocusNode = FocusNode();
  final TextEditingController _plateController = TextEditingController();
  final TextEditingController _colorController = TextEditingController();
  final vehicleController = Get.put(VehicleController());
  String? _selectedCapacity;
  String? _selectedBodyType;
  String? _selectedPowertrain;
  // Null on an edit until the driver touches it: "keep current".
  bool? _wheelchair;
  String? _selectedYear;
  // Required for a new car: a car is approved only with a photo (2026-11-29).
  String? _photoPath;
  bool _isSubmitting = false;

  bool get _isEdit => widget.editing != null;

  @override
  void initState() {
    super.initState();
    // Edit: start from the car's saved values. A field the record doesn't
    // carry (the garage list has no year/seats/body type) stays unset and
    // is left unchanged on save — never filled with a guess.
    final v = widget.editing;
    if (v != null) {
      _modelController.text = v.model;
      _plateController.text = v.plate;
      _colorController.text = v.color;
      _selectedBodyType = bodyTypeFor(v);
      _selectedPowertrain = powertrainFor(v);
      _wheelchair = wheelchairFor(v);
      _selectedCapacity = v.seatingCapacity?.toString();
      _selectedYear = v.manufacturingYear?.toString();
    }
  }

  /// [options] plus the saved value when it falls outside them (an older
  /// car, a bigger van), so the dropdown can show what is on file.
  static List<String> _withSaved(List<String> options, String? saved) =>
      saved == null || options.contains(saved) ? options : [saved, ...options];

  // Flattened "Make Model" list (e.g. "Toyota Camry") built once from the same
  // make→models map the registration form's dropdowns use, so typing "toyota"
  // here suggests every Toyota model instead of leaving this a blind free-text
  // field.
  static final List<String> _modelSuggestions =
      VehicleData.makesAndModels.entries
          .expand((e) => e.value.map((model) => '${e.key} $model'))
          .toList()
        ..sort();

  Iterable<String> _suggestModels(TextEditingValue value) {
    final query = value.text.trim().toLowerCase();
    if (query.isEmpty) return const Iterable<String>.empty();
    final startsWith = <String>[];
    final contains = <String>[];
    for (final s in _modelSuggestions) {
      final lower = s.toLowerCase();
      if (lower.startsWith(query)) {
        startsWith.add(s);
      } else if (lower.contains(query)) {
        contains.add(s);
      }
    }
    return [...startsWith, ...contains].take(20);
  }

  @override
  void dispose() {
    _modelController.dispose();
    _modelFocusNode.dispose();
    _plateController.dispose();
    _colorController.dispose();
    super.dispose();
  }

  void _finish() {
    if (widget.onSuccess != null) {
      widget.onSuccess!();
    } else {
      widget.onBackPressed();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 30.h,
          left: 0,
          right: 0,
          child: SafeArea(child: RidenTopBar(onBack: widget.onBackPressed)),
        ),

        // Draggable Sheet
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.8,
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
                                  _isEdit ? "Edit Car" : "Add New Car",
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
                              SizedBox(height: 20.h),

                              RawAutocomplete<String>(
                                textEditingController: _modelController,
                                focusNode: _modelFocusNode,
                                optionsBuilder: _suggestModels,
                                fieldViewBuilder:
                                    (
                                      context,
                                      controller,
                                      focusNode,
                                      onFieldSubmitted,
                                    ) {
                                      return CustomTextField(
                                        label: "Vehicle Model*",
                                        hintText:
                                            "Enter Make and Model (e.g. Toyota Camry)",
                                        controller: controller,
                                        focusNode: focusNode,
                                      );
                                    },
                                optionsViewBuilder:
                                    (context, onSelected, options) {
                                      final isDark =
                                          Theme.of(context).brightness ==
                                          Brightness.dark;
                                      return Align(
                                        alignment: Alignment.topLeft,
                                        child: Material(
                                          color: isDark
                                              ? const Color(0xFF1E1A4D)
                                              : AppColors.lightCard,
                                          elevation: 6,
                                          borderRadius: BorderRadius.circular(
                                            16.r,
                                          ),
                                          child: ConstrainedBox(
                                            constraints: BoxConstraints(
                                              maxHeight: 240.h,
                                              maxWidth: 320.w,
                                            ),
                                            child: ListView.builder(
                                              padding: EdgeInsets.symmetric(
                                                vertical: 4.h,
                                              ),
                                              shrinkWrap: true,
                                              itemCount: options.length,
                                              itemBuilder: (context, index) {
                                                final option = options
                                                    .elementAt(index);
                                                return InkWell(
                                                  onTap: () =>
                                                      onSelected(option),
                                                  child: Padding(
                                                    padding:
                                                        EdgeInsets.symmetric(
                                                          horizontal: 16.w,
                                                          vertical: 12.h,
                                                        ),
                                                    child: Text(
                                                      option,
                                                      style:
                                                          AppTypography.bodyMedium(
                                                            isDark
                                                                ? Colors.white
                                                                : Colors.black,
                                                          ),
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                              ),
                              SizedBox(height: 16.h),

                              CustomTextField(
                                label: "Vehicle Plate No*",
                                hintText: "Enter Your Plate No(Zwrt-924)",
                                controller: _plateController,
                              ),
                              SizedBox(height: 16.h),

                              CustomTextField(
                                label: "Vehicle Color*",
                                hintText: "Enter Your Color(Metallic Gold)",
                                controller: _colorController,
                              ),
                              SizedBox(height: 16.h),

                              CustomDropdownField(
                                label:
                                    "Manufacturing Year${_isEdit ? '' : '*'}",
                                hintText: _isEdit
                                    ? 'Keep current year'
                                    : 'Select Year',
                                value: _selectedYear,
                                items:
                                    _withSaved(
                                          VehicleData.years,
                                          widget.editing?.manufacturingYear
                                              ?.toString(),
                                        )
                                        .map(
                                          (y) => DropdownMenuItem(
                                            value: y,
                                            child: Text(y),
                                          ),
                                        )
                                        .toList(),
                                onChanged: (value) => setState(
                                  () => _selectedYear = value as String?,
                                ),
                              ),
                              SizedBox(height: 16.h),

                              // Facts only — Riden assigns the tag.
                              VehicleFactsFields(
                                required: !_isEdit,
                                bodyType: _selectedBodyType,
                                seats: _selectedCapacity,
                                savedSeats: widget.editing?.seatingCapacity
                                    ?.toString(),
                                wheelchairAccessible: _wheelchair ?? false,
                                powertrain: _selectedPowertrain,
                                onBodyType: (v) =>
                                    setState(() => _selectedBodyType = v),
                                onSeats: (v) =>
                                    setState(() => _selectedCapacity = v),
                                onWheelchair: (v) =>
                                    setState(() => _wheelchair = v),
                                onPowertrain: (v) =>
                                    setState(() => _selectedPowertrain = v),
                              ),
                              if (widget.editing != null) ...[
                                SizedBox(height: 12.h),
                                _assignedTagNote(widget.editing!),
                              ],
                              SizedBox(height: 20.h),

                              if (!_isEdit) ...[
                                SizedBox(height: 16.h),
                                CarPhotoPicker(
                                  photoPath: _photoPath,
                                  onPicked: (p) =>
                                      setState(() => _photoPath = p),
                                ),
                              ],
                              SizedBox(height: 30.h),
                            ],
                          ),
                        ),
                      ),

                      // Fixed Bottom Area (Save Button + Navigation)
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: 20.w),
                            child: RidenPrimaryButton(
                              text: "Save",
                              width: double.infinity,
                              // Busy while the photo uploads too: a second tap
                              // would add the same car twice.
                              isLoading: _isSubmitting,
                              onTap: () async {
                                if (_isSubmitting) return;
                                if (_modelController.text.trim().isEmpty ||
                                    normalizePlate(
                                      _plateController.text,
                                    ).isEmpty ||
                                    _colorController.text.isEmpty ||
                                    (!_isEdit &&
                                        (_selectedBodyType == null ||
                                            _selectedCapacity == null ||
                                            _selectedPowertrain == null ||
                                            _selectedYear == null))) {
                                  Get.snackbar(
                                    'Error',
                                    'Please fill all required fields',
                                  );
                                  return;
                                }
                                if (!_isEdit && _photoPath == null) {
                                  RidenSnackbar.error(
                                    title: 'Car photo needed',
                                    message: carPhotoRequiredMessage,
                                  );
                                  return;
                                }

                                setState(() => _isSubmitting = true);
                                try {
                                  final editing = widget.editing;
                                  if (editing != null) {
                                    final changes = vehicleEditChanges(
                                      editing,
                                      model: _modelController.text,
                                      // Same plate in other case/spacing is not
                                      // a change (a plate edit costs approval).
                                      plate:
                                          normalizePlate(
                                                _plateController.text,
                                              ) ==
                                              normalizePlate(editing.plate)
                                          ? editing.plate
                                          : normalizePlate(
                                              _plateController.text,
                                            ),
                                      color: _colorController.text,
                                      bodyType: _selectedBodyType,
                                      wheelchairAccessible: _wheelchair,
                                      powertrain: _selectedPowertrain,
                                      seatingCapacity: int.tryParse(
                                        _selectedCapacity ?? '',
                                      ),
                                      manufacturingYear: int.tryParse(
                                        _selectedYear ?? '',
                                      ),
                                    );
                                    if (await vehicleController.editVehicle(
                                      editing,
                                      changes,
                                    )) {
                                      widget.onBackPressed();
                                    }
                                    return;
                                  }

                                  final success = await vehicleController
                                      .createVehicle(
                                        model: _modelController.text,
                                        plate: normalizePlate(
                                          _plateController.text,
                                        ),
                                        color: _colorController.text,
                                        manufacturingYear: int.parse(
                                          _selectedYear!,
                                        ),
                                        facts: VehicleFacts(
                                          bodyType: _selectedBodyType!,
                                          seats: int.parse(_selectedCapacity!),
                                          wheelchairAccessible:
                                              _wheelchair ?? false,
                                          powertrain: _selectedPowertrain!,
                                        ),
                                      );

                                  if (success) {
                                    // The photo rides on the car just saved
                                    // (reviewed before riders see it). Without
                                    // the new car's id it would land on the
                                    // primary car instead, so it waits.
                                    final newId = vehicleController
                                        .lastCreatedVehicleId
                                        .value;
                                    if (newId.isNotEmpty) {
                                      await vehicleController
                                          .uploadVehiclePhoto(
                                            _photoPath!,
                                            vehicleId: newId,
                                          );
                                    } else {
                                      RidenSnackbar.error(
                                        title: 'Car saved',
                                        message:
                                            'Add its photo from Vehicle settings — it is needed for approval.',
                                      );
                                    }
                                    _finish();
                                  }
                                } finally {
                                  if (mounted) {
                                    setState(() => _isSubmitting = false);
                                  }
                                }
                              },
                            ),
                          ),
                          SizedBox(height: 20.h),
                          /*  PersistentBottomSection(
                          onHomePressed: widget.onHomePressed,
                          onMenuPressed: widget.onMenuPressed,
                          onActionPressed: widget.onActionPressed,
                          actionText: 'You are online now',
                          isMenuActive: true,
                        ), */
                        ],
                      ),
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

  /// The tag Riden assigned this car (never chosen here), its review
  /// state and an Electric chip.
  Widget _assignedTagNote(DriverVehicle v) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final soft = isDark ? Colors.white70 : Colors.black54;
    return Align(
      alignment: Alignment.centerLeft,
      child: Wrap(
        spacing: 8.w,
        runSpacing: 4.h,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            v.tagLabel.isNotEmpty
                ? 'Tag assigned by Riden: ${v.tagLabel}'
                : 'Riden assigns your tag from these details.',
            style: AppTypography.bodySmall(soft),
          ),
          if (v.isElectric) const ElectricVehicleChip(),
          if (v.tagUnderReview)
            Text(
              'Under review by Riden',
              style: AppTypography.bodySmall(const Color(0xFFE67E22)),
            ),
        ],
      ),
    );
  }
}
